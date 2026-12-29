// Supabase Edge Function: send a notification on WhatsApp (Meta Cloud API).
//
// Deploy:   cd allcuro_backend && supabase functions deploy whatsapp --no-verify-jwt
//           (the database sends x-whatsapp-secret, Meta signs its webhooks, the
//           admin panel sends the admin's bearer token — each checked below)
// Secrets:  WHATSAPP_TOKEN            permanent System User access token
//           WHATSAPP_PHONE_NUMBER_ID  the sending number's id (not the number)
//           WHATSAPP_WABA_ID          WhatsApp Business Account id
//           WHATSAPP_APP_SECRET       Meta app → Settings → Basic → App secret
//           WHATSAPP_VERIFY_TOKEN     any word you choose; typed into Meta's webhook form
//           WHATSAPP_SECRET           long random string, same as private.whatsapp_config.secret
//           WHATSAPP_API_VERSION      optional, default below
// SQL:      supabase/whatsapp.sql. Setup: WHATSAPP_SETUP.md at the repo root.
//
// POST { notification_id }                 x-whatsapp-secret   database → send
// GET  ?hub.mode=subscribe&…               Meta webhook check
// POST (x-hub-signature-256)               Meta webhook: delivery status, STOP / START, template review
// POST { action, … }                       Authorization: Bearer <admin JWT>
//   status                                 which secrets are set
//   submit { events: [] }                  send these events' texts to Meta for approval
//   sync                                   read approval status from Meta
//   test   { to, event? }                  send one template with sample values

import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const env = (k: string) => (Deno.env.get(k) ?? '').trim();
const TOKEN = env('WHATSAPP_TOKEN');
const PHONE_ID = env('WHATSAPP_PHONE_NUMBER_ID');
const WABA_ID = env('WHATSAPP_WABA_ID');
const APP_SECRET = env('WHATSAPP_APP_SECRET');
const VERIFY_TOKEN = env('WHATSAPP_VERIFY_TOKEN');
const SECRET = env('WHATSAPP_SECRET');
const GRAPH = `https://graph.facebook.com/${env('WHATSAPP_API_VERSION') || 'v24.0'}`;

const db = createClient(env('SUPABASE_URL'), env('SUPABASE_SERVICE_ROLE_KEY'), { auth: { persistSession: false } });

const UUID_RE = /^[0-9a-f-]{36}$/i;
const LANGUAGE = 'en';
const FOOTER = 'Reply STOP to stop WhatsApp updates.';

interface Version {
  name: string;
  language: string;
  body: string;
  button_url: string;
}

interface WaEvent {
  event: string;
  audience: string;
  enabled: boolean;
  category: string;
  body: string;
  button_label: string;
  button_path: string;
  submitted: Version | null;
  live: Version | null;
  meta_status: string;
}

const EVENT_COLS = 'event, audience, enabled, category, body, button_label, button_path, submitted, live, meta_status';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, GET, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, x-supabase-api-version, content-type',
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...CORS } });
}

const fail = (status: number, message: string) => Object.assign(new Error(message), { status });

/** Constant-time string comparison. */
function same(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

/** Digits with country code ("919876543210"); a bare 10-digit number is Indian. '' when invalid. */
export function waNumber(v: unknown): string {
  const d = String(v ?? '').replace(/\D/g, '');
  const n = d.length === 10 ? `91${d}` : d;
  return n.length >= 11 && n.length <= 15 ? n : '';
}

/** The variables of a text, in order. A repeated one is a new number each time. */
export const variables = (body: string): string[] => [...body.matchAll(/\{\{([a-z_]+)\}\}/g)].map((m) => m[1]);

/** "Hi {{first_name}}" → "Hi {{1}}", the form Meta stores. */
export function numbered(body: string): string {
  let i = 0;
  return body.replace(/\{\{[a-z_]+\}\}/g, () => `{{${++i}}}`);
}

const SAMPLE: Record<string, string> = {
  first_name: 'Priya',
  service: 'Nurse Home Visit',
  booking_code: 'ALC-NUR-48213',
  professional: 'Asha',
  slot: 'Tomorrow, 10:00 AM',
  amount: '799',
  title: 'Update on your account',
  details: 'Please open ALLCURO to see more.',
};

// Meta refuses empty values, line breaks, tabs and runs of spaces in a variable.
const FALLBACK: Record<string, string> = {
  first_name: 'there',
  service: 'your booking',
  booking_code: 'your booking',
  professional: 'your professional',
  slot: 'as booked',
  amount: 'as billed',
  title: 'Update from ALLCURO',
  details: 'Open ALLCURO for details.',
};
export function value(name: string, v: unknown): string {
  const t = String(v ?? '').replace(/\s+/g, ' ').trim();
  return (t || FALLBACK[name] || '-').slice(0, 600);
}

const hasUrlVariable = (url: string) => url.includes('{{order_id}}');

export function sendPayload(to: string, v: Version, values: Record<string, unknown>, orderId: string | null) {
  const components: Record<string, unknown>[] = [];
  const names = variables(v.body);
  if (names.length) {
    components.push({ type: 'body', parameters: names.map((n) => ({ type: 'text', text: value(n, values[n]) })) });
  }
  if (hasUrlVariable(v.button_url)) {
    components.push({ type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: orderId ?? '' }] });
  }
  return {
    messaging_product: 'whatsapp',
    recipient_type: 'individual',
    to,
    type: 'template',
    template: { name: v.name, language: { code: v.language }, ...(components.length ? { components } : {}) },
  };
}

export function templatePayload(ev: Pick<WaEvent, 'category' | 'button_label'>, v: Version) {
  const names = variables(v.body);
  const components: Record<string, unknown>[] = [
    {
      type: 'BODY',
      text: numbered(v.body),
      ...(names.length ? { example: { body_text: [names.map((n) => SAMPLE[n] ?? 'Sample')] } } : {}),
    },
    { type: 'FOOTER', text: FOOTER },
  ];
  if (v.button_url) {
    const dynamic = hasUrlVariable(v.button_url);
    components.push({
      type: 'BUTTONS',
      buttons: [
        {
          type: 'URL',
          text: ev.button_label.slice(0, 25),
          url: v.button_url.replace('{{order_id}}', '{{1}}'),
          ...(dynamic ? { example: [v.button_url.replace('{{order_id}}', '3f2a7c1e-0000-4000-8000-000000000000')] } : {}),
        },
      ],
    });
  }
  return { name: v.name, language: v.language, category: ev.category, components };
}

type GraphResult = { ok: true; data: Record<string, unknown> } | { ok: false; error: string; code: number };

async function graph(method: 'GET' | 'POST', path: string, body?: unknown): Promise<GraphResult> {
  const res = await fetch(`${GRAPH}/${path}`, {
    method,
    headers: { Authorization: `Bearer ${TOKEN}`, 'Content-Type': 'application/json' },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
  const data = await res.json().catch(() => ({}));
  if (res.ok && !data.error) return { ok: true, data };
  const e = data.error ?? {};
  const text = e.error_user_msg || e.error_data?.details || e.message || `HTTP ${res.status}`;
  return { ok: false, error: `Meta: ${text}${e.code ? ` (code ${e.code})` : ''}`.slice(0, 500), code: Number(e.code ?? 0) };
}

function requireConfig(...keys: ('token' | 'phone' | 'waba')[]) {
  const missing = [
    !TOKEN && keys.includes('token') && 'WHATSAPP_TOKEN',
    !PHONE_ID && keys.includes('phone') && 'WHATSAPP_PHONE_NUMBER_ID',
    !WABA_ID && keys.includes('waba') && 'WHATSAPP_WABA_ID',
  ].filter(Boolean);
  if (missing.length) throw fail(503, `Not connected to Meta yet: ${missing.join(', ')} not set (see WHATSAPP_SETUP.md).`);
}

// --- sending -------------------------------------------------------------------

/** Claims the log row first, so a repeated call can't send twice. */
async function sendOne(
  to: string,
  v: Version,
  values: Record<string, unknown>,
  orderId: string | null,
  row: { notification_id?: string; user_id?: string | null; event: string },
): Promise<{ sent?: true; skipped?: string; error?: string }> {
  const { data: claim, error } = await db
    .from('whatsapp_log')
    .insert({ ...row, to_phone: to, status: 'sending' })
    .select('id')
    .single();
  if (error) {
    if (error.code === '23505') return { skipped: 'already sent' };
    throw error;
  }
  let result: GraphResult;
  try {
    result = await graph('POST', `${PHONE_ID}/messages`, sendPayload(to, v, values, orderId));
  } catch (e) {
    result = { ok: false, error: `Could not reach Meta: ${(e as Error).message}`, code: 0 };
  }
  const messages = result.ok ? (result.data.messages as { id?: string }[] | undefined) : undefined;
  const { error: upErr } = await db
    .from('whatsapp_log')
    .update(
      result.ok
        ? { status: 'sent', provider_message_id: messages?.[0]?.id ?? null, updated_at: new Date().toISOString() }
        : { status: 'failed', error: result.error, updated_at: new Date().toISOString() },
    )
    .eq('id', claim.id);
  if (upErr) console.error('whatsapp_log update failed:', upErr.message);
  return result.ok ? { sent: true } : { error: result.error };
}

const firstName = (name: string) => name.trim().split(/\s+/)[0] ?? '';

async function sendForNotification(id: string): Promise<Response> {
  requireConfig('token', 'phone');
  const { data: n, error } = await db
    .from('notifications')
    .select('id, user_id, audience, title, body, order_id, event')
    .eq('id', id)
    .maybeSingle();
  if (error) throw error;
  if (!n) return json(404, { error: 'Notification not found' });

  const [{ data: settings }, { data: ev }, { data: profile }] = await Promise.all([
    db.from('whatsapp_settings').select('enabled, team_numbers').eq('id', true).maybeSingle(),
    db.from('whatsapp_events').select(EVENT_COLS).eq('event', n.event ?? '').maybeSingle<WaEvent>(),
    db.from('profiles').select('full_name, phone, whatsapp_opt_in').eq('id', n.user_id).maybeSingle(),
  ]);
  if (!settings?.enabled) return json(200, { skipped: 'whatsapp off' });
  if (!ev?.enabled) return json(200, { skipped: 'event off' });
  if (!ev.live) return json(200, { skipped: 'template not approved' });

  const team = n.audience === 'admin';
  if (!team && !profile?.whatsapp_opt_in) return json(200, { skipped: 'no opt-in' });
  const numbers = [...new Set((team ? (settings.team_numbers ?? []) : [profile?.phone]).map(waNumber).filter(Boolean))] as string[];
  if (!numbers.length) return json(200, { skipped: 'no number' });

  let name = profile?.full_name === 'Member' ? '' : (profile?.full_name ?? '');
  const values: Record<string, unknown> = { title: n.title, details: n.body };
  if (n.order_id) {
    const { data: o } = await db
      .from('orders')
      .select('code, title, slot, amount, visit_kind, partner:partners(display_name)')
      .eq('id', n.order_id)
      .maybeSingle();
    if (o) {
      const partner = (Array.isArray(o.partner) ? o.partner[0] : o.partner) as { display_name?: string } | null;
      Object.assign(values, {
        booking_code: o.code,
        service: o.title,
        slot: o.slot === 'Instant' ? 'As soon as possible' : o.slot,
        amount: Number(o.amount).toLocaleString('en-IN', { maximumFractionDigits: 2 }),
        professional: partner?.display_name || (o.visit_kind ? `your ${o.visit_kind}` : ''),
      });
    }
  }
  if (n.audience === 'partner') {
    const { data: p } = await db
      .from('partners')
      .select('display_name')
      .eq('user_id', n.user_id)
      .order('updated_at', { ascending: false })
      .limit(1)
      .maybeSingle();
    name = p?.display_name || name;
  }
  values.first_name = firstName(name);

  // A booking button needs the booking's id.
  if (hasUrlVariable(ev.live.button_url) && !n.order_id) return json(200, { skipped: 'no booking for the button' });

  const results = [];
  for (const to of numbers) {
    results.push(await sendOne(to, ev.live, values, n.order_id, { notification_id: n.id, user_id: n.user_id, event: n.event }));
  }
  const failed = results.find((r) => r.error);
  if (failed) console.error(`whatsapp for notification ${n.id} failed: ${failed.error}`);
  return json(failed ? 502 : 200, { results });
}

// --- templates -----------------------------------------------------------------

async function loadEvents(): Promise<WaEvent[]> {
  const { data, error } = await db.from('whatsapp_events').select(EVENT_COLS).order('sort_order');
  if (error) throw error;
  return (data ?? []) as WaEvent[];
}

/** allcuro_booking_paid_v1, _v2 … Meta keeps a rejected or replaced name reserved. */
export function nextName(event: string, previous: string | undefined): string {
  const n = Number(previous?.match(/_v(\d+)$/)?.[1] ?? 0) + 1;
  return `allcuro_${event}_v${n}`;
}

async function submitTemplates(events: string[]): Promise<Response> {
  requireConfig('token', 'waba');
  const { data: site } = await db.from('email_settings').select('site_url').eq('id', true).maybeSingle();
  const base = (site?.site_url ?? 'https://www.allcuro.com').replace(/\/$/, '');
  const results: { event: string; ok: boolean; error?: string }[] = [];
  for (const ev of (await loadEvents()).filter((e) => events.includes(e.event))) {
    const button_url = ev.button_path ? base + ev.button_path : '';
    const unchanged = ev.submitted && ev.submitted.body === ev.body && ev.submitted.button_url === button_url;
    if (unchanged && ['PENDING', 'APPROVED', 'IN_APPEAL'].includes(ev.meta_status)) {
      results.push({ event: ev.event, ok: true });
      continue;
    }
    let version: Version = { name: nextName(ev.event, ev.submitted?.name), language: LANGUAGE, body: ev.body, button_url };
    let res = await graph('POST', `${WABA_ID}/message_templates`, templatePayload(ev, version));
    // The name is taken on this account (e.g. a fresh database): try the next numbers.
    for (let i = 0; i < 4 && !res.ok && /already exists|being deleted|content in this language/i.test(res.error); i++) {
      version = { ...version, name: nextName(ev.event, version.name) };
      res = await graph('POST', `${WABA_ID}/message_templates`, templatePayload(ev, version));
    }
    if (!res.ok) {
      results.push({ event: ev.event, ok: false, error: res.error });
      continue;
    }
    const status = String(res.data.status ?? 'PENDING');
    const { error } = await db
      .from('whatsapp_events')
      .update({
        submitted: version,
        meta_status: status,
        meta_reason: '',
        meta_category: String(res.data.category ?? ev.category),
        meta_synced_at: new Date().toISOString(),
        ...(status === 'APPROVED' ? { live: version } : {}),
      })
      .eq('event', ev.event);
    results.push({ event: ev.event, ok: !error, error: error?.message });
  }
  return json(200, { results });
}

interface MetaTemplate {
  name: string;
  language: string;
  status: string;
  category?: string;
  rejected_reason?: string;
}

async function syncTemplates(): Promise<number> {
  requireConfig('token', 'waba');
  const all = new Map<string, MetaTemplate>();
  let after = '';
  for (let page = 0; page < 20; page++) {
    const res = await graph(
      'GET',
      `${WABA_ID}/message_templates?fields=name,language,status,category,rejected_reason&limit=200${after ? `&after=${encodeURIComponent(after)}` : ''}`,
    );
    if (!res.ok) throw fail(502, res.error);
    for (const t of (res.data.data ?? []) as MetaTemplate[]) all.set(`${t.name}/${t.language}`, t);
    const paging = res.data.paging as { next?: string; cursors?: { after?: string } } | undefined;
    if (!paging?.next || !paging.cursors?.after) break;
    after = paging.cursors.after;
  }
  let changed = 0;
  for (const ev of await loadEvents()) {
    if (!ev.submitted) continue;
    const t = all.get(`${ev.submitted.name}/${ev.submitted.language}`);
    const status = t?.status ?? 'DELETED';
    let live = ev.live;
    if (status === 'APPROVED') live = ev.submitted;
    else if (live && all.get(`${live.name}/${live.language}`)?.status !== 'APPROVED') live = null;
    if (status !== ev.meta_status || live?.name !== ev.live?.name) changed++;
    const reason = t?.rejected_reason && t.rejected_reason !== 'NONE' ? t.rejected_reason.replace(/_/g, ' ').toLowerCase() : '';
    const { error } = await db
      .from('whatsapp_events')
      .update({
        live,
        meta_status: status,
        meta_reason: reason,
        meta_category: t?.category ?? '',
        meta_synced_at: new Date().toISOString(),
      })
      .eq('event', ev.event);
    if (error) throw error;
  }
  return changed;
}

// --- Meta webhook --------------------------------------------------------------

async function signed(raw: string, header: string): Promise<boolean> {
  if (!APP_SECRET) return false;
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(APP_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(raw)));
  return same(header, 'sha256=' + [...mac].map((b) => b.toString(16).padStart(2, '0')).join(''));
}

/** Statuses can arrive out of order; only move forward. */
const BEFORE: Record<string, string[]> = {
  sent: ['sending'],
  delivered: ['sending', 'sent'],
  read: ['sending', 'sent', 'delivered'],
  failed: ['sending', 'sent'],
};

// deno-lint-ignore no-explicit-any
async function handleWebhook(payload: any): Promise<void> {
  let templates = false;
  for (const change of (payload?.entry ?? []).flatMap((e: { changes?: unknown[] }) => e.changes ?? [])) {
    if (change.field === 'message_template_status_update') templates = true;
    if (change.field !== 'messages') continue;
    const v = change.value ?? {};
    if (PHONE_ID && v.metadata?.phone_number_id && String(v.metadata.phone_number_id) !== PHONE_ID) continue;
    for (const st of v.statuses ?? []) {
      const from = BEFORE[st.status];
      if (!from || !st.id) continue;
      const err = st.errors?.[0];
      const { error } = await db
        .from('whatsapp_log')
        .update({
          status: st.status,
          updated_at: new Date().toISOString(),
          ...(err ? { error: `Meta: ${err.error_data?.details || err.message || err.title} (code ${err.code})`.slice(0, 500) } : {}),
        })
        .eq('provider_message_id', st.id)
        .in('status', from);
      if (error) throw error;
    }
    for (const m of v.messages ?? []) {
      const said = String(m.text?.body ?? m.button?.text ?? '').trim().toLowerCase().replace(/[.!]+$/, '');
      const optIn = ['stop', 'unsubscribe', 'stop whatsapp updates', 'stop promotions'].includes(said)
        ? false
        : ['start', 'subscribe'].includes(said)
          ? true
          : null;
      const from = waNumber(m.from);
      if (optIn === null || !from) continue;
      const { error } = await db.from('profiles').update({ whatsapp_opt_in: optIn }).eq('phone', `+${from}`);
      if (error) throw error;
      // They wrote first, so a plain reply is allowed.
      const reply = optIn
        ? 'You will get ALLCURO updates on WhatsApp again. Reply STOP any time to stop them.'
        : 'You will no longer get ALLCURO updates on WhatsApp. Reply START to turn them on again.';
      const res = await graph('POST', `${PHONE_ID}/messages`, { messaging_product: 'whatsapp', to: from, type: 'text', text: { body: reply } });
      if (!res.ok) console.error('STOP/START reply failed:', res.error);
    }
  }
  if (templates) await syncTemplates();
}

// --- admin ---------------------------------------------------------------------

async function requireAdmin(req: Request): Promise<string> {
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) throw fail(401, 'Please sign in first.');
  const { data, error } = await db.auth.getUser(token);
  if (error || !data.user) throw fail(401, 'Your session has expired. Please sign in again.');
  const uid = data.user.id;
  const { data: profile } = await db.from('profiles').select('role').eq('id', uid).maybeSingle();
  if (profile?.role === 'admin') return uid;
  const { data: staff } = await db.from('admin_staff').select('sections, is_active').eq('user_id', uid).maybeSingle();
  if (staff?.is_active && Array.isArray(staff.sections) && staff.sections.includes('notifications')) return uid;
  throw fail(403, 'Only admins with Send Notifications access can do this.');
}

async function sendTest(uid: string, payload: Record<string, unknown>): Promise<Response> {
  requireConfig('token', 'phone');
  const to = waNumber(payload.to);
  if (!to) return json(400, { error: 'Enter a valid WhatsApp number, e.g. 98765 43210.' });
  // Meta gives every new account a ready-approved "hello_world" template.
  let version: Version = { name: 'hello_world', language: 'en_US', body: '', button_url: '' };
  if (typeof payload.event === 'string' && payload.event) {
    const { data: ev } = await db.from('whatsapp_events').select(EVENT_COLS).eq('event', payload.event).maybeSingle<WaEvent>();
    if (!ev?.live) return json(400, { error: 'Meta hasn’t approved this message yet.' });
    version = ev.live;
  }
  const r = await sendOne(to, version, SAMPLE, '00000000-0000-0000-0000-000000000000', { user_id: uid, event: 'test' });
  return r.error ? json(502, { error: r.error }) : json(200, { sent: true });
}

async function handle(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  const url = new URL(req.url);
  if (req.method === 'GET') {
    const ok = url.searchParams.get('hub.mode') === 'subscribe' && VERIFY_TOKEN && same(url.searchParams.get('hub.verify_token') ?? '', VERIFY_TOKEN);
    return ok ? new Response(url.searchParams.get('hub.challenge') ?? '', { status: 200 }) : json(403, { error: 'Wrong verify token' });
  }
  if (req.method !== 'POST') return json(405, { error: 'Method not allowed' });

  const raw = await req.text();
  try {
    const signature = req.headers.get('x-hub-signature-256');
    if (signature !== null) {
      if (!(await signed(raw, signature))) return json(401, { error: 'Bad signature' });
      await handleWebhook(JSON.parse(raw));
      return json(200, { ok: true });
    }

    let payload: Record<string, unknown>;
    try {
      payload = JSON.parse(raw || '{}') ?? {};
    } catch {
      return json(400, { error: 'Invalid JSON' });
    }
    if (typeof payload.action === 'string') {
      const uid = await requireAdmin(req);
      switch (payload.action) {
        case 'status':
          return json(200, {
            token: !!TOKEN,
            phone_number_id: !!PHONE_ID,
            waba_id: !!WABA_ID,
            app_secret: !!APP_SECRET,
            verify_token: !!VERIFY_TOKEN,
            webhook_url: `${env('SUPABASE_URL')}/functions/v1/whatsapp`,
          });
        case 'submit':
          return await submitTemplates(Array.isArray(payload.events) ? payload.events.map(String) : []);
        case 'sync':
          return json(200, { changed: await syncTemplates() });
        case 'test':
          return await sendTest(uid, payload);
        default:
          return json(400, { error: 'Unknown action' });
      }
    }

    if (!SECRET) return json(503, { error: 'WHATSAPP_SECRET is not set' });
    if (!same(req.headers.get('x-whatsapp-secret') ?? '', SECRET)) return json(401, { error: 'Unauthorized' });
    const id = typeof payload.notification_id === 'string' ? payload.notification_id : '';
    if (!UUID_RE.test(id)) return json(400, { error: 'notification_id required' });
    return await sendForNotification(id);
  } catch (e) {
    const status = (e as { status?: number }).status ?? 500;
    if (status === 500) console.error('whatsapp function failed:', e);
    return json(status, { error: (e as Error).message });
  }
}

Deno.serve(handle);
