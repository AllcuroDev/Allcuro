// Supabase Edge Function: checkout through Cashfree Payments.
//
// Deploy:   cd allcuro_backend && supabase functions deploy payments --no-verify-jwt
//           (the webhook has no Supabase JWT; /create and /verify check the
//            caller's JWT themselves)
// Secrets:  supabase secrets set CASHFREE_CLIENT_ID=… CASHFREE_CLIENT_SECRET=… \
//             CASHFREE_ENV=sandbox ALLOWED_ORIGINS=https://allcuro.com,http://localhost:5173
// Webhook:  Cashfree dashboard → Developers → Webhooks →
//           https://<project-ref>.supabase.co/functions/v1/payments/webhook
//
// Routes (relative to https://<project-ref>.supabase.co/functions/v1):
//   POST /payments/create   { type, …booking }      → { orderId, code, amount, lines, paymentSessionId, environment }
//   POST /payments/verify   { orderId }             → { order }   (after the Cashfree checkout closes)
//   POST /payments/webhook  Cashfree server-to-server notification (signature checked)
//   POST /payments/test-info | test-create { amount } | test-status { cfOrderId }
//                           full admin only: a ₹1–100 Cashfree order with no booking (admin Payment test page)
//
// Prices are worked out HERE from the catalog (services, partner offerings,
// centres, equipment, medicines, coupons) with the same rules the apps show —
// whatever amount a client displays, it can't change what is charged.

import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;
const CF_ID = Deno.env.get('CASHFREE_CLIENT_ID') ?? '';
const CF_SECRET = Deno.env.get('CASHFREE_CLIENT_SECRET') ?? '';
const CF_ENV = (Deno.env.get('CASHFREE_ENV') ?? 'sandbox') === 'production' ? 'production' : 'sandbox';
const CF_BASE = CF_ENV === 'production' ? 'https://api.cashfree.com/pg' : 'https://sandbox.cashfree.com/pg';
const CF_VERSION = '2023-08-01';
const ALLOWED_ORIGINS = (Deno.env.get('ALLOWED_ORIGINS') ?? '').split(',').map((o) => o.trim()).filter(Boolean);

// Same constants as allcuro_web/src/data/booking.ts and data/medicines.ts.
const PLATFORM_FEE = 99;
const GST_RATE = 0.18;
const CENTRE_DEPOSIT = 5000;
const FREE_DELIVERY_MIN = 499;
const DELIVERY_FEE = 39;
const STAY_DAYS = [7, 15, 30];
const EQUIPMENT_PLANS: Record<string, { label: string; days: number }> = {
  week: { label: '1 week', days: 7 },
  month: { label: '1 month', days: 30 },
  quarter: { label: '3 months', days: 90 },
};

const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

// deno-lint-ignore no-explicit-any
type Json = Record<string, any>;
interface Line {
  label: string;
  amount: number;
}

// ---------------------------------------------------------------- http

/** `anyOrigin`: the admin-only test routes, guarded by the admin's JWT rather than the site list. */
function cors(req: Request, anyOrigin = false): Record<string, string> {
  const origin = req.headers.get('origin');
  if (!origin) return {};
  const allow = anyOrigin || ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS.includes('*') ? '*' : '';
  if (!allow) return {};
  return {
    'Access-Control-Allow-Origin': allow,
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
    ...(allow === '*' ? {} : { Vary: 'Origin' }),
  };
}

const json = (req: Request, status: number, body: unknown, anyOrigin = false) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...cors(req, anyOrigin) } });

/** The signed-in customer, from the caller's Supabase JWT. */
async function caller(req: Request) {
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) throw new HttpError(401, 'Please sign in to book.');
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) throw new HttpError(401, 'Your session has expired. Please sign in again.');
  // Same user, RLS-bound — used for the coupon functions, which check auth.uid().
  const asUser = createClient(SUPABASE_URL, ANON_KEY, {
    auth: { persistSession: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  return { user: data.user, asUser };
}

// ---------------------------------------------------------------- input helpers

const str = (v: unknown, max = 200) => (typeof v === 'string' ? v.trim().slice(0, max) : '');
const num = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? v : typeof v === 'string' && v.trim() ? Number(v) : NaN);
const off = (price: number, pct: unknown) => Math.round(price * (1 - (Number(pct) || 0) / 100));
const total = (lines: Line[]) => lines.reduce((s, l) => s + l.amount, 0);
const rand = (n: number) => String(crypto.getRandomValues(new Uint32Array(1))[0] % 10 ** n).padStart(n, '0');

function patientOf(b: Json, required: boolean) {
  const p = (b.patient ?? {}) as Json;
  const name = str(p.name, 80);
  const age = Math.round(num(p.age));
  if (required && name.length < 2) throw new HttpError(400, 'Please enter the patient’s name.');
  if (required && !(age >= 0 && age <= 120)) throw new HttpError(400, 'Please enter the patient’s age.');
  return { name, age: Number.isFinite(age) ? age : null, gender: str(p.gender, 20), notes: str(p.notes, 1000) };
}

function placeOf(b: Json) {
  const address = str(b.address, 400);
  if (address.length < 5) throw new HttpError(400, 'Please add the address.');
  const lat = num(b.lat);
  const lng = num(b.lng);
  const ok = Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180;
  return { address, locality: str(b.locality, 120), city: str(b.city, 80), lat: ok ? lat : null, lng: ok ? lng : null };
}

/** "1 hr", "45 mins", "Day Shift (12 hrs)", "2-3 hours" → minutes (60 when unknown). */
export function durationMinutes(...texts: string[]): number {
  for (const t of texts) {
    const s = (t ?? '').toLowerCase();
    const h = s.match(/(\d+(?:\.\d+)?)\s*(?:-\s*\d+(?:\.\d+)?\s*)?(?:hrs?|hours?|h\b)/);
    if (h) return Math.min(1440, Math.max(15, Math.round(Number(h[1]) * 60)));
    const m = s.match(/(\d+)\s*(?:-\s*\d+\s*)?(?:mins?|minutes?)/);
    if (m) return Math.min(1440, Math.max(15, Number(m[1])));
    if (/24\s*x\s*7|full\s*day|live-?in/.test(s)) return 1440;
  }
  return 60;
}

/** When the visit is for: `slotAt` (ISO time the customer picked), else now for instant bookings. */
function visitTime(b: Json): Date {
  const t = typeof b.slotAt === 'string' ? new Date(b.slotAt) : null;
  if (t && !Number.isNaN(t.getTime()) && t.getTime() > Date.now() - 15 * 60_000) return t;
  return new Date();
}

/** Visit kind from a partner's kind or a service's "professional" text. */
function kindFrom(text: string): 'nurse' | 'doctor' | 'physiotherapist' {
  const s = text.toLowerCase();
  if (s.includes('physio')) return 'physiotherapist';
  if (s.includes('doctor') || s.includes('physician') || s.startsWith('dr')) return 'doctor';
  return 'nurse';
}

// ---------------------------------------------------------------- coupons

async function discountFor(asUser: SupabaseClient, b: Json, base: number, scope: string) {
  const code = str(b.couponCode, 40);
  if (code) {
    const { data, error } = await asUser.rpc('validate_coupon', { p_code: code, p_amount: base, p_applies_to: scope });
    if (error) throw new HttpError(400, error.message);
    const row = Array.isArray(data) ? data[0] : data;
    return row ? { couponId: row.coupon_id as string, title: row.title as string, amount: Number(row.discount) } : null;
  }
  const { data } = await asUser.rpc('best_auto_discount', { p_amount: base, p_applies_to: scope });
  const row = Array.isArray(data) ? data[0] : data;
  return row ? { couponId: row.coupon_id as string, title: row.title as string, amount: Number(row.discount) } : null;
}

// ---------------------------------------------------------------- test accounts
// profiles.is_tester (admin panel → Customers): every booking costs ₹1, the order
// is marked is_test, and only test partners (partners.is_tester) can take it.
// profiles.is_blocked: can't book. See supabase/customers.sql.

const TEST_PRICE = 1;

async function accountFlags(userId: string) {
  const { data } = await admin.from('profiles').select('is_tester, is_blocked').eq('id', userId).maybeSingle();
  return { tester: data?.is_tester === true, blocked: data?.is_blocked === true };
}

/** A partner the customer picked must be on the same side: test with test, real with real. */
async function checkPartnerSide(partnerId: string, name: string, tester: boolean) {
  const { data } = await admin.from('partners').select('is_tester').eq('id', partnerId).maybeSingle();
  if ((data?.is_tester === true) !== tester) throw new HttpError(400, `${name} isn’t available any more.`);
}

/** The real bill, then one line that brings it down to ₹1. Lines still add up to the amount. */
function testLines(lines: Line[]): Line[] {
  const full = total(lines);
  return full > TEST_PRICE ? [...lines, { label: 'Test account price', amount: TEST_PRICE - full }] : lines;
}

// ---------------------------------------------------------------- pricing per type

interface Priced {
  type: 'visit' | 'centre' | 'equipment' | 'medicine';
  prefix: string;
  title: string;
  visitKind?: string;
  item: Json;
  slot: string;
  isInstant: boolean;
  durationMinutes: number | null;
  patient: Json;
  place: ReturnType<typeof placeOf>;
  lines: Line[];
  subtotal: number;
  discount: number;
  couponId: string | null;
}

/** A sub-service of a catalog service ({id, name, detail} in services.sub_services). */
function subServiceOf(subs: unknown, id: string): { id: string; name: string } | null {
  if (!id || !Array.isArray(subs)) return null;
  const hit = (subs as Json[]).find((x) => x && x.id === id);
  return hit ? { id: String(hit.id), name: String(hit.name ?? '') } : null;
}

/**
 * The professional the customer chose: approved, listed, same side (test/real),
 * the right kind, in the visit's city and free at the booked time. The visit is
 * assigned to them as soon as it is paid (mark_order_paid).
 */
async function checkChosenPartner(partnerId: string, b: Json, tester: boolean, kind: string, minutes: number) {
  const { data: p } = await admin.from('partners_public').select('id, display_name, kind, city_key').eq('id', partnerId).maybeSingle();
  if (!p || p.kind === 'centre') throw new HttpError(400, 'That professional isn’t available any more.');
  await checkPartnerSide(p.id, p.display_name, tester);
  if (kindFrom(p.kind) !== kind && !(kind === 'nurse' && p.kind === 'caregiver')) {
    throw new HttpError(400, `${p.display_name} doesn’t offer this service. Pick another professional.`);
  }
  // Same city as the visit address (public.city_key), and free at the booked time.
  const { data: placeKey } = await admin.rpc('city_key', { p_city: str(b.city, 80) });
  if (!p.city_key || !placeKey || p.city_key !== placeKey) {
    throw new HttpError(400, `${p.display_name} doesn’t take visits in ${str(b.city, 80) || 'this city'}. Pick a professional near the visit address.`);
  }
  const at = visitTime(b);
  const { data: free } = await admin.rpc('partner_free_for', { p_partner: p.id, p_at: at.toISOString(), p_minutes: minutes });
  if (free !== true) throw new HttpError(400, `${p.display_name} isn’t available at that time. Pick another time or professional.`);
  return p as { id: string; display_name: string; kind: string };
}

/** A chosen professional must have ticked the sub-service under that service (none ticked = all, older profiles). */
async function checkCoversSub(partnerId: string, name: string, serviceId: string, sub: { id: string; name: string } | null) {
  if (!sub || !serviceId) return;
  const { data } = await admin
    .from('partner_offerings_public')
    .select('sub_service_ids')
    .eq('partner_id', partnerId)
    .eq('service_id', serviceId)
    .maybeSingle();
  const ticked = (data?.sub_service_ids ?? []) as string[];
  if (data && ticked.length && !ticked.includes(sub.id)) {
    throw new HttpError(400, `${name} doesn’t take ${sub.name} visits. Pick another professional.`);
  }
}

async function priceVisit(b: Json, asUser: SupabaseClient, tester: boolean): Promise<Priced> {
  const offeringId = str(b.offeringId, 64);
  const serviceId = str(b.serviceId, 120);
  // A professional chosen while booking a catalog service (no own rate for it).
  const partnerId = str(b.partnerId, 64);
  const subServiceId = str(b.subServiceId, 80);
  let label = '';
  let base = NaN;
  let kind: Priced['visitKind'] = 'nurse';
  let duration = 60;
  const item: Json = {};

  if (offeringId) {
    // A specific partner's own rate (chosen while booking, or on their profile).
    const { data: o } = await admin.from('partner_offerings_public').select('*').eq('id', offeringId).maybeSingle();
    if (!o) throw new HttpError(400, 'That service isn’t available any more.');
    const { data: owner } = await admin.from('partners_public').select('kind').eq('id', o.partner_id).maybeSingle();
    let serviceDuration = '';
    let sub: { id: string; name: string } | null = null;
    if (o.service_id) {
      const { data: s } = await admin.from('services').select('duration, sub_services').eq('id', o.service_id).maybeSingle();
      serviceDuration = s?.duration ?? '';
      sub = subServiceOf(s?.sub_services, subServiceId);
    }
    kind = kindFrom(owner?.kind ?? '');
    duration = durationMinutes(o.label, o.unit, serviceDuration);
    const p = await checkChosenPartner(o.partner_id, b, tester, kind, duration);
    if (sub && Array.isArray(o.sub_service_ids) && o.sub_service_ids.length && !o.sub_service_ids.includes(sub.id)) {
      throw new HttpError(400, `${p.display_name} doesn’t take ${sub.name} visits. Pick another professional.`);
    }
    label = `${p.display_name} · ${o.label}${sub ? ` · ${sub.name}` : ''}`;
    base = Number(o.final_price);
    Object.assign(item, { offeringId: o.id, serviceId: o.service_id, requestedPartnerId: p.id, requestedPartnerName: p.display_name, unit: o.unit });
    if (sub) item.subService = sub;
  } else if (serviceId) {
    const { data: s } = await admin
      .from('services')
      .select('id, name, price_from, discount_percent, duration, professional, category_id, is_active, sub_services')
      .eq('id', serviceId)
      .maybeSingle();
    if (!s || !s.is_active || s.price_from == null) throw new HttpError(400, 'That service can’t be booked online yet.');
    const sub = subServiceOf(s.sub_services, subServiceId);
    label = sub ? `${s.name} · ${sub.name}` : s.name;
    base = off(Number(s.price_from), s.discount_percent);
    kind = kindFrom(`${s.professional} ${s.category_id}`);
    duration = durationMinutes(s.duration, s.name);
    Object.assign(item, { serviceId: s.id, category: s.category_id, professional: s.professional, duration: s.duration });
    if (sub) item.subService = sub;
    if (partnerId) {
      const p = await checkChosenPartner(partnerId, b, tester, kind, duration);
      await checkCoversSub(p.id, p.display_name, s.id, sub);
      label = `${p.display_name} · ${label}`;
      Object.assign(item, { requestedPartnerId: p.id, requestedPartnerName: p.display_name });
    }
  } else {
    throw new HttpError(400, 'Choose a service.');
  }
  if (!(base > 0)) throw new HttpError(400, 'This service has no price yet.');

  // Coupons are scoped per visit kind: 'nurse', 'doctor' or 'physiotherapist'.
  const d = await discountFor(asUser, b, base, kind ?? 'nurse');
  const discount = d?.amount ?? 0;
  const gst = Math.floor((base - discount + PLATFORM_FEE) * GST_RATE);
  const lines: Line[] = [
    { label, amount: base },
    ...(discount ? [{ label: 'Coupon discount', amount: -discount }] : []),
    { label: 'ALLCURO Quality & Safety Fee', amount: PLATFORM_FEE },
    { label: 'GST (18%)', amount: gst },
  ];
  const slot = str(b.slot, 120) || 'Instant';
  return {
    type: 'visit',
    prefix: kind === 'doctor' ? 'ALC-DOC' : kind === 'physiotherapist' ? 'ALC-PHY' : 'ALC-NUR',
    title: label,
    visitKind: kind,
    // slotAt: the visit time as an ISO timestamp (admin's assign picker checks availability at it).
    item: { ...item, couponTitle: d?.title ?? null, slotAt: visitTime(b).toISOString() },
    slot,
    isInstant: b.instant === true || /instant|immediate|⚡/i.test(slot),
    durationMinutes: duration,
    patient: patientOf(b, true),
    place: placeOf(b),
    lines,
    subtotal: base,
    discount,
    couponId: d?.couponId ?? null,
  };
}

async function priceCentre(b: Json, tester: boolean): Promise<Priced> {
  const partnerId = str(b.partnerId, 64);
  const days = Math.round(num(b.days));
  if (!STAY_DAYS.includes(days)) throw new HttpError(400, 'Choose a stay of 7, 15 or 30 days.');
  const { data: c } = await admin
    .from('partners_public')
    .select('id, display_name, kind, price_per_day, discount_percent, room_types, locality, city, is_available')
    .eq('id', partnerId)
    .maybeSingle();
  if (!c || c.kind !== 'centre' || c.price_per_day == null) throw new HttpError(400, 'This centre can’t be booked online yet.');
  await checkPartnerSide(c.id, c.display_name, tester);
  // The centre's "Accepting new placements" switch (partners.is_available), as the apps show it.
  if (c.is_available === false) throw new HttpError(400, 'This centre isn’t taking new admissions right now.');
  const rooms: string[] = c.room_types?.length ? c.room_types : ['Standard bed'];
  const room = str(b.roomType, 80);
  if (!rooms.includes(room)) throw new HttpError(400, 'Choose a room type.');
  const perDay = off(Number(c.price_per_day), c.discount_percent);
  const lines: Line[] = [
    { label: `${room} (${days} days)`, amount: perDay * days },
    { label: 'Refundable security deposit (held in escrow)', amount: CENTRE_DEPOSIT },
  ];
  // The admission is at the centre; the customer's own address is optional.
  const place = b.address
    ? placeOf(b)
    : { address: [c.display_name, c.locality, c.city].filter(Boolean).join(', '), locality: c.locality ?? '', city: c.city ?? '', lat: null, lng: null };
  return {
    type: 'centre',
    prefix: 'ALC-CTR',
    title: `${c.display_name} · ${room}`,
    item: { partnerId: c.id, centreName: c.display_name, roomType: room, days, perDay, deposit: CENTRE_DEPOSIT },
    slot: str(b.slot, 120) || `Check-in: Tomorrow, 10:00 AM · ${days} Days`,
    isInstant: false,
    durationMinutes: null,
    patient: patientOf(b, true),
    place,
    lines,
    subtotal: perDay * days,
    discount: 0,
    couponId: null,
  };
}

async function priceEquipment(b: Json, asUser: SupabaseClient): Promise<Priced> {
  const ref = str(b.equipmentId, 120);
  const plan = EQUIPMENT_PLANS[str(b.plan, 20)];
  if (!plan) throw new HttpError(400, 'Choose a rental plan.');
  const q = admin.from('equipment').select('id, slug, title, daily_rate, monthly_rate, deposit_amount, discount_percent, is_active, stock_quantity');
  const { data: e } = await (/^[0-9a-f-]{36}$/i.test(ref) ? q.eq('id', ref) : q.eq('slug', ref)).maybeSingle();
  if (!e || !e.is_active) throw new HttpError(400, 'This equipment isn’t available.');
  const perDay = off(Number(e.daily_rate), e.discount_percent);
  const perMonth = off(Number(e.monthly_rate), e.discount_percent);
  // Monthly rate beats the daily one beyond a few weeks (EquipmentCheckoutPage,
  // app equipmentRent). A monthly rate of 0 means "not set": daily rate only.
  const rent = !(perMonth > 0)
    ? perDay * plan.days
    : plan.days >= 30 ? perMonth * Math.round(plan.days / 30) : Math.min(perDay * plan.days, perMonth);
  if (!(rent > 0)) throw new HttpError(400, 'This equipment has no rental price yet.');
  const d = await discountFor(asUser, b, rent, 'equipment');
  const discount = d?.amount ?? 0;
  const gst = Math.round((rent - discount + PLATFORM_FEE) * GST_RATE);
  const deposit = Number(e.deposit_amount) || 0;
  const lines: Line[] = [
    { label: `${e.title} · ${plan.label} rent`, amount: rent },
    ...(discount ? [{ label: 'Coupon discount', amount: -discount }] : []),
    { label: 'Delivery, setup & sanitisation', amount: PLATFORM_FEE },
    { label: 'GST (18%)', amount: gst },
    { label: 'Refundable security deposit', amount: deposit },
  ];
  return {
    type: 'equipment',
    prefix: 'ALC-EQP',
    title: e.title,
    item: { equipmentId: e.id, slug: e.slug, plan: str(b.plan, 20), planLabel: plan.label, days: plan.days, rent, deposit, couponTitle: d?.title ?? null },
    slot: str(b.slot, 120),
    isInstant: false,
    durationMinutes: null,
    patient: patientOf(b, false),
    place: placeOf(b),
    lines,
    subtotal: rent,
    discount,
    couponId: d?.couponId ?? null,
  };
}

async function priceMedicine(b: Json, userId: string): Promise<Priced> {
  const wanted = Array.isArray(b.items) ? (b.items as Json[]) : [];
  const qty = new Map<string, number>();
  for (const w of wanted) {
    const id = str(w.id, 120);
    const n = Math.round(num(w.qty));
    if (id && n >= 1 && n <= 10) qty.set(id, n);
  }
  if (!qty.size) throw new HttpError(400, 'Your cart is empty.');
  const { data: meds } = await admin.from('medicines').select('id, name, pack, mrp, price, rx, is_active').in('id', [...qty.keys()]);
  const rows = (meds ?? []).filter((m) => m.is_active);
  if (rows.length !== qty.size) throw new HttpError(400, 'Some items in your cart are no longer available.');
  // Only a file in the customer's own folder of the private `prescriptions` bucket.
  const rawPath = str(b.prescriptionPath, 300);
  const prescriptionPath = rawPath && rawPath.startsWith(`${userId}/`) && !rawPath.includes('..') ? rawPath : null;
  if (rows.some((m) => m.rx) && !prescriptionPath) throw new HttpError(400, 'Upload a prescription for the Rx medicines in your cart.');
  const itemTotal = rows.reduce((s, m) => s + Number(m.price) * qty.get(m.id)!, 0);
  const mrpTotal = rows.reduce((s, m) => s + Number(m.mrp) * qty.get(m.id)!, 0);
  const deliveryFee = itemTotal >= FREE_DELIVERY_MIN ? 0 : DELIVERY_FEE;
  const savings = mrpTotal - itemTotal;
  const lines: Line[] = [
    { label: 'Item total (MRP)', amount: mrpTotal },
    ...(savings ? [{ label: 'Discount on MRP', amount: -savings }] : []),
    { label: deliveryFee ? 'Delivery fee' : 'Delivery fee (free above ₹499)', amount: deliveryFee },
  ];
  const count = [...qty.values()].reduce((s, n) => s + n, 0);
  return {
    type: 'medicine',
    prefix: 'ALC-MED',
    title: `Medicine order · ${count} item${count === 1 ? '' : 's'}`,
    item: {
      items: rows.map((m) => ({ id: m.id, name: m.name, pack: m.pack, qty: qty.get(m.id), price: Number(m.price), mrp: Number(m.mrp), rx: m.rx })),
      prescriptionPath,
      prescriptionName: str(b.prescriptionName, 200) || null,
    },
    slot: str(b.slot, 120),
    isInstant: false,
    durationMinutes: null,
    patient: patientOf(b, false),
    place: placeOf(b),
    lines,
    subtotal: itemTotal,
    discount: 0,
    couponId: null,
  };
}

// ---------------------------------------------------------------- cashfree

async function cf(path: string, init: RequestInit = {}) {
  if (!CF_ID || !CF_SECRET) throw new HttpError(503, 'Online payments aren’t set up yet. Please try again later.');
  const res = await fetch(`${CF_BASE}${path}`, {
    ...init,
    headers: {
      'Content-Type': 'application/json',
      'x-client-id': CF_ID,
      'x-client-secret': CF_SECRET,
      'x-api-version': CF_VERSION,
      ...(init.headers ?? {}),
    },
    signal: AbortSignal.timeout(20000),
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    console.error('cashfree', path, res.status, body);
    throw new HttpError(502, body?.message ? `Payment gateway: ${body.message}` : 'The payment gateway is not responding. Please try again.');
  }
  return body as Json;
}

/** Cashfree's result for our order → mark it paid / failed. Returns the updated row. */
async function settle(orderId: string) {
  const { data: o } = await admin.from('orders').select('*').eq('id', orderId).single();
  if (!o.cf_order_id || o.payment_status === 'paid') return o;
  const cfOrder = await cf(`/orders/${encodeURIComponent(o.cf_order_id)}`);
  if (cfOrder.order_status === 'PAID') {
    const payments = (await cf(`/orders/${encodeURIComponent(o.cf_order_id)}/payments`)) as unknown as Json[];
    const ok = (Array.isArray(payments) ? payments : []).find((p) => p.payment_status === 'SUCCESS');
    const { data, error } = await admin.rpc('mark_order_paid', {
      p_order: o.id,
      p_cf_payment_id: ok?.cf_payment_id ? String(ok.cf_payment_id) : null,
      p_method: ok?.payment_group ?? '',
    });
    if (error) throw new HttpError(500, error.message);
    return data;
  }
  if (['EXPIRED', 'TERMINATED'].includes(cfOrder.order_status)) {
    await admin.rpc('mark_order_payment_failed', { p_order: o.id, p_reason: `Cashfree: ${cfOrder.order_status}` });
  }
  const { data: fresh } = await admin.from('orders').select('*').eq('id', orderId).single();
  return fresh;
}

async function verifySignature(req: Request, raw: string) {
  const ts = req.headers.get('x-webhook-timestamp') ?? '';
  const sig = req.headers.get('x-webhook-signature') ?? '';
  if (!ts || !sig || !CF_SECRET) return false;
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(CF_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(ts + raw)));
  const expected = btoa(String.fromCharCode(...mac));
  if (expected.length !== sig.length) return false;
  let diff = 0;
  for (let i = 0; i < sig.length; i++) diff |= expected.charCodeAt(i) ^ sig.charCodeAt(i);
  return diff === 0;
}

// ---------------------------------------------------------------- routes

async function create(req: Request) {
  const { user, asUser } = await caller(req);
  const b = (await req.json().catch(() => ({}))) as Json;
  const { tester, blocked } = await accountFlags(user.id);
  if (blocked) throw new HttpError(403, 'Your account can’t make bookings right now. Please contact ALLCURO care.');
  const priced =
    b.type === 'visit' ? await priceVisit(b, asUser, tester)
    : b.type === 'centre' ? await priceCentre(b, tester)
    : b.type === 'equipment' ? await priceEquipment(b, asUser)
    : b.type === 'medicine' ? await priceMedicine(b, user.id)
    : null;
  if (!priced) throw new HttpError(400, 'Unknown booking type.');
  if (tester) {
    priced.lines = testLines(priced.lines);
    // A test booking doesn't use up a real coupon.
    priced.couponId = null;
  }
  const amount = total(priced.lines);
  if (amount < 1) throw new HttpError(400, 'Nothing to pay.');

  const phone = (user.phone ?? '').replace(/\D/g, '').slice(-10);
  const contactName = str(b.contactName, 80) || priced.patient.name || 'ALLCURO customer';
  const row = {
    customer_id: user.id,
    type: priced.type,
    visit_kind: priced.visitKind ?? null,
    title: priced.title,
    item: priced.item,
    slot: priced.slot,
    is_instant: priced.isInstant,
    duration_minutes: priced.durationMinutes,
    patient: priced.patient,
    contact_name: contactName,
    // Never stored: partners must not see the customer's number (admins read profiles.phone).
    contact_phone: '',
    ...priced.place,
    lines: priced.lines,
    subtotal: priced.subtotal,
    discount: priced.discount,
    amount,
    coupon_id: priced.couponId,
    is_test: tester,
  };
  // orders.code is unique and only 5 random digits per prefix: retry on a clash.
  // deno-lint-ignore no-explicit-any
  let order: any = null;
  for (let attempt = 0; attempt < 5 && !order; attempt++) {
    const { data, error } = await admin
      .from('orders')
      .insert({ ...row, code: `${priced.prefix}-${rand(5)}` })
      .select('*')
      .single();
    if (!error) order = data;
    else if (error.code !== '23505' || !/code/.test(error.message)) {
      throw new HttpError(500, `Could not create the booking: ${error.message}`);
    }
  }
  if (!order) throw new HttpError(500, 'Could not create the booking. Please try again.');

  const cfOrderId = `AC${order.id.replace(/-/g, '')}`;
  const returnUrl = str(b.returnUrl, 300);
  const notifyUrl = `${SUPABASE_URL}/functions/v1/payments/webhook`;
  try {
    const cfOrder = await cf('/orders', {
      method: 'POST',
      body: JSON.stringify({
        order_id: cfOrderId,
        order_amount: amount,
        order_currency: 'INR',
        order_note: priced.title.slice(0, 200),
        customer_details: {
          customer_id: user.id.replace(/-/g, ''),
          customer_phone: phone || '9999999999',
          customer_name: contactName,
        },
        order_meta: {
          notify_url: notifyUrl,
          ...(returnUrl.startsWith('https://') ? { return_url: `${returnUrl}${returnUrl.includes('?') ? '&' : '?'}order=${order.id}` } : {}),
        },
        order_tags: { code: order.code, type: order.type },
      }),
    });
    await admin.from('orders').update({ cf_order_id: cfOrderId, cf_payment_session_id: cfOrder.payment_session_id }).eq('id', order.id);
    return {
      orderId: order.id,
      code: order.code,
      amount,
      lines: priced.lines,
      paymentSessionId: cfOrder.payment_session_id,
      environment: CF_ENV,
    };
  } catch (e) {
    await admin.rpc('mark_order_payment_failed', { p_order: order.id, p_reason: 'Could not start the payment' });
    throw e;
  }
}

async function verify(req: Request) {
  const { user } = await caller(req);
  const b = (await req.json().catch(() => ({}))) as Json;
  const id = str(b.orderId, 64);
  const { data: o } = await admin.from('orders').select('id, customer_id').eq('id', id).maybeSingle();
  if (!o || o.customer_id !== user.id) throw new HttpError(404, 'Booking not found.');
  return { order: await settle(o.id) };
}

// ---------------------------------------------------------------- admin payment test
// A real Cashfree order for a small amount, with NO booking row: lets the full
// admin check keys, checkout and the payment methods end to end. Order ids
// start with ACTEST; the webhook ignores them (no matching booking).

async function fullAdmin(req: Request) {
  const { user, asUser } = await caller(req);
  const { data } = await asUser.rpc('is_admin');
  if (data !== true) throw new HttpError(403, 'Only the full admin can run payment tests.');
  return user;
}

async function testInfo(req: Request) {
  await fullAdmin(req);
  return { environment: CF_ENV, configured: Boolean(CF_ID && CF_SECRET), apiVersion: CF_VERSION };
}

async function testCreate(req: Request) {
  const user = await fullAdmin(req);
  const b = (await req.json().catch(() => ({}))) as Json;
  const amount = Math.round(num(b.amount));
  if (!(amount >= 1 && amount <= 100)) throw new HttpError(400, 'Test amount must be between ₹1 and ₹100.');
  const cfOrderId = `ACTEST${Date.now()}${rand(4)}`;
  const phone = (user.phone ?? '').replace(/\D/g, '').slice(-10);
  const cfOrder = await cf('/orders', {
    method: 'POST',
    body: JSON.stringify({
      order_id: cfOrderId,
      order_amount: amount,
      order_currency: 'INR',
      order_note: 'ALLCURO admin payment test',
      customer_details: {
        customer_id: `admintest_${user.id.replace(/-/g, '').slice(0, 20)}`,
        customer_phone: phone || '9999999999',
        customer_name: 'ALLCURO admin test',
      },
      order_meta: { notify_url: `${SUPABASE_URL}/functions/v1/payments/webhook` },
      order_tags: { type: 'admin_test' },
    }),
  });
  return { cfOrderId, amount, paymentSessionId: cfOrder.payment_session_id, environment: CF_ENV };
}

async function testStatus(req: Request) {
  await fullAdmin(req);
  const b = (await req.json().catch(() => ({}))) as Json;
  const id = str(b.cfOrderId, 64);
  if (!/^ACTEST\d+$/.test(id)) throw new HttpError(400, 'Not a test order.');
  const o = await cf(`/orders/${encodeURIComponent(id)}`);
  const list = (await cf(`/orders/${encodeURIComponent(id)}/payments`)) as unknown as Json[];
  return {
    cfOrderId: id,
    orderStatus: o.order_status,
    amount: o.order_amount,
    environment: CF_ENV,
    payments: (Array.isArray(list) ? list : []).map((p) => ({
      id: String(p.cf_payment_id ?? ''),
      status: p.payment_status ?? '',
      method: p.payment_group ?? '',
      message: p.payment_message ?? '',
      time: p.payment_time ?? null,
    })),
  };
}

async function webhook(req: Request) {
  const raw = await req.text();
  if (!(await verifySignature(req, raw))) throw new HttpError(401, 'Bad signature');
  const body = JSON.parse(raw) as Json;
  const cfOrderId = body?.data?.order?.order_id as string | undefined;
  if (!cfOrderId) return { ok: true };
  const { data: o } = await admin.from('orders').select('id').eq('cf_order_id', cfOrderId).maybeSingle();
  if (!o) return { ok: true };
  if (body.type === 'PAYMENT_FAILED_WEBHOOK' || body.type === 'PAYMENT_USER_DROPPED_WEBHOOK') {
    // A failed attempt doesn't end the order — the customer may retry in the same checkout.
    return { ok: true };
  }
  await settle(o.id); // re-reads the status from Cashfree, never trusts the body alone
  return { ok: true };
}

Deno.serve(async (req) => {
  const route = new URL(req.url).pathname.replace(/^.*?\/payments\/?/, '');
  const test = route.startsWith('test-');
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req, test) });
  try {
    if (req.method !== 'POST') throw new HttpError(404, 'Not found');
    if (route === 'create') return json(req, 200, await create(req));
    if (route === 'verify') return json(req, 200, await verify(req));
    if (route === 'webhook') return json(req, 200, await webhook(req));
    if (route === 'test-info') return json(req, 200, await testInfo(req), true);
    if (route === 'test-create') return json(req, 200, await testCreate(req), true);
    if (route === 'test-status') return json(req, 200, await testStatus(req), true);
    throw new HttpError(404, 'Not found');
  } catch (e) {
    const status = e instanceof HttpError ? e.status : 500;
    if (status === 500) console.error(e);
    return json(req, status, { error: e instanceof Error ? e.message : 'Something went wrong.' }, test);
  }
});
