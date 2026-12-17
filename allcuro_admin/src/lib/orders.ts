import { supabase } from './supabase';

// Bookings — public.orders, order_events and partner_locations. See
// supabase/orders.sql and supabase/BOOKING_FLOW.md. Orders are created and
// marked paid only by the payments Edge Function; the admin assigns partners
// (admin_assign_partner), moves non-visit orders along / cancels
// (admin_set_order_status) and edits admin_note directly.

export type OrderType = 'visit' | 'centre' | 'equipment' | 'medicine';
export type VisitKind = 'nurse' | 'doctor' | 'physiotherapist';
export type OrderStatus =
  | 'awaiting_payment'
  | 'payment_failed'
  | 'paid'
  | 'assigned'
  | 'confirmed'
  | 'en_route'
  | 'arrived'
  | 'in_progress'
  | 'completed'
  | 'cancelled';
export type PaymentStatus = 'pending' | 'paid' | 'failed' | 'refunded';

export interface OrderPatient {
  name?: string;
  age?: number | string;
  gender?: string;
  notes?: string;
}

export interface OrderLine {
  label: string;
  amount: number;
}

/** The partner embedded through orders.partner_id → partners.id. */
export interface OrderPartner {
  id: string;
  display_name: string;
  phone: string;
  kind: string;
  city: string;
  locality: string;
  photo_url: string | null;
}

/** A row of public.orders (+ the embedded assigned partner). */
export interface OrderRecord {
  id: string;
  code: string;
  customer_id: string;
  type: OrderType;
  visit_kind: VisitKind | null;
  title: string;
  item: Record<string, unknown>;
  slot: string;
  is_instant: boolean;
  duration_minutes: number | null;
  patient: OrderPatient;
  contact_name: string;
  contact_phone: string;
  address: string;
  locality: string;
  city: string;
  lat: number | null;
  lng: number | null;
  lines: OrderLine[];
  subtotal: number;
  discount: number;
  amount: number;
  coupon_id: string | null;
  payment_status: PaymentStatus;
  cf_order_id: string | null;
  cf_payment_id: string | null;
  payment_method: string;
  paid_at: string | null;
  status: OrderStatus;
  partner_id: string | null;
  assigned_at: string | null;
  en_route_at: string | null;
  arrived_at: string | null;
  started_at: string | null;
  ends_at: string | null;
  completed_at: string | null;
  early_finish_reason: string | null;
  report: Record<string, unknown> | null;
  report_updated_at: string | null;
  rating: number | null;
  review: string;
  admin_note: string;
  cancel_reason: string;
  /** A tester's booking (supabase/customers.sql): ₹1, test partners only, no payout. */
  is_test?: boolean;
  /** Centre admissions: the centre's answer (supabase/centre_admissions.sql). */
  centre_response?: CentreResponse | null;
  centre_response_note?: string;
  centre_response_at?: string | null;
  created_at: string;
  updated_at: string;
  partner?: OrderPartner | null;
}

export type CentreResponse = 'accepted' | 'declined' | 'waitlisted';

export const CENTRE_RESPONSE_LABEL: Record<CentreResponse, string> = {
  accepted: 'Centre accepted',
  declined: 'Centre declined',
  waitlisted: 'Centre waitlisted',
};

export const centreResponseTone = (r: CentreResponse): Tone => (r === 'accepted' ? 'green' : r === 'declined' ? 'red' : 'amber');

export interface OrderEvent {
  id: number;
  order_id: string;
  status: string;
  actor: 'customer' | 'partner' | 'admin' | 'system';
  note: string;
  created_at: string;
}

export interface PartnerLocation {
  order_id: string;
  partner_id: string;
  lat: number;
  lng: number;
  heading: number | null;
  accuracy: number | null;
  updated_at: string;
}

/**
 * orders.contact_phone is no longer stored (partners must never see the
 * customer's number). Admins read it from the customer's profile instead: this
 * fills contact_phone from profiles.phone for display, search and calls.
 */
export async function withCustomerPhones<T extends { customer_id: string | null; contact_phone: string }>(rows: T[]): Promise<T[]> {
  const ids = [...new Set(rows.map((r) => r.customer_id).filter((x): x is string => !!x))];
  if (!ids.length) return rows;
  const { data } = await supabase.from('profiles').select('id, phone').in('id', ids);
  const phone = new Map(((data as { id: string; phone: string | null }[]) ?? []).map((p) => [p.id, p.phone ?? '']));
  return rows.map((r) => ({ ...r, contact_phone: r.contact_phone || (r.customer_id ? (phone.get(r.customer_id) ?? '') : '') }));
}

/** select() string for orders with the assigned partner embedded. */
export const ORDER_SELECT = '*, partner:partners(id, display_name, phone, kind, city, locality, photo_url)';

export const TYPE_LABEL: Record<OrderType, string> = {
  visit: 'Home visit',
  centre: 'Care centre',
  equipment: 'Equipment',
  medicine: 'Medicine',
};

export const VISIT_KIND_LABEL: Record<VisitKind, string> = {
  nurse: 'Nurse',
  doctor: 'Doctor',
  physiotherapist: 'Physio',
};

/** Visits a partner is on (or heading to). */
export const ACTIVE_VISIT_STATUSES: OrderStatus[] = ['assigned', 'en_route', 'arrived', 'in_progress'];
/** Visits that can be (re)assigned. */
export const ASSIGNABLE_STATUSES: OrderStatus[] = ['paid', 'assigned', 'en_route', 'arrived'];

export const ORDER_STATUS_LABEL: Record<OrderStatus, string> = {
  awaiting_payment: 'Awaiting payment',
  payment_failed: 'Payment failed',
  paid: 'Paid',
  assigned: 'Assigned',
  confirmed: 'Confirmed',
  en_route: 'On the way',
  arrived: 'Arrived',
  in_progress: 'In progress',
  completed: 'Completed',
  cancelled: 'Cancelled',
};

/** What in_progress / completed mean for each non-visit type. */
const TYPE_STEP_LABEL: Partial<Record<OrderType, Partial<Record<OrderStatus, string>>>> = {
  centre: { in_progress: 'Admitted', completed: 'Discharged' },
  equipment: { in_progress: 'Delivered', completed: 'Returned' },
  medicine: { in_progress: 'Out for delivery', completed: 'Delivered' },
};

export const statusLabel = (type: OrderType, status: OrderStatus | string, history = false): string => {
  if (type === 'visit' && status === 'paid' && !history) return 'Needs assignment';
  return TYPE_STEP_LABEL[type]?.[status as OrderStatus] ?? ORDER_STATUS_LABEL[status as OrderStatus] ?? status;
};

export type Tone = 'grey' | 'amber' | 'blue' | 'green' | 'red' | 'purple';

export const statusTone = (type: OrderType, status: OrderStatus): Tone => {
  switch (status) {
    case 'awaiting_payment':
      return 'grey';
    case 'payment_failed':
    case 'cancelled':
      return 'red';
    case 'paid':
      return type === 'visit' ? 'amber' : 'blue';
    case 'assigned':
    case 'confirmed':
      return 'blue';
    case 'en_route':
    case 'arrived':
    case 'in_progress':
      return 'purple';
    case 'completed':
      return 'green';
  }
};

export const PAYMENT_LABEL: Record<PaymentStatus, string> = {
  pending: 'Unpaid',
  paid: 'Paid',
  failed: 'Failed',
  refunded: 'Refunded',
};
export const paymentTone = (p: PaymentStatus): Tone =>
  p === 'paid' ? 'green' : p === 'failed' ? 'red' : p === 'refunded' ? 'purple' : 'grey';

/** Next fulfilment step the admin can take on a centre / equipment / medicine order. */
export function nextFulfilmentStep(o: Pick<OrderRecord, 'type' | 'status' | 'payment_status'>): OrderStatus | null {
  if (o.type === 'visit' || o.payment_status !== 'paid') return null;
  const flow: OrderStatus[] = ['paid', 'confirmed', 'in_progress', 'completed'];
  const i = flow.indexOf(o.status);
  return i >= 0 && i < flow.length - 1 ? flow[i + 1] : null;
}

export const isClosed = (s: OrderStatus) => s === 'completed' || s === 'cancelled';
export const canCancel = (s: OrderStatus) => !isClosed(s);

export const inr = (n: number | null | undefined) =>
  n == null
    ? '—'
    : `${Number(n) < 0 ? '−' : ''}₹${Math.abs(Number(n)).toLocaleString('en-IN', Number.isInteger(Number(n)) ? { maximumFractionDigits: 0 } : { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

export const fmtDateTime = (iso: string | null | undefined) =>
  iso
    ? new Date(iso).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })
    : '—';

export const fmtTime = (iso: string | null | undefined) =>
  iso ? new Date(iso).toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' }) : '—';

/** "3 min ago", "2 h ago"… */
export function ago(iso: string | null | undefined, now = Date.now()) {
  if (!iso) return '—';
  const s = Math.max(0, Math.round((now - Date.parse(iso)) / 1000));
  if (s < 60) return `${s}s ago`;
  if (s < 3600) return `${Math.floor(s / 60)} min ago`;
  if (s < 86400) return `${Math.floor(s / 3600)} h ago`;
  return `${Math.floor(s / 86400)} d ago`;
}

export const minutesLabel = (m: number | null | undefined) => {
  if (m == null) return '—';
  const h = Math.floor(m / 60);
  const r = m % 60;
  return h ? `${h} h${r ? ` ${r} min` : ''}` : `${r} min`;
};

/** Minutes between two timestamps, or null. */
export const minutesBetween = (a: string | null, b: string | null) =>
  a && b ? Math.round((Date.parse(b) - Date.parse(a)) / 60000) : null;

export const kindTitle = (o: Pick<OrderRecord, 'type' | 'visit_kind'>) =>
  o.type === 'visit' && o.visit_kind ? `${VISIT_KIND_LABEL[o.visit_kind]} visit` : TYPE_LABEL[o.type];

/** Visits waiting for a partner (sidebar badge). */
export async function countNeedsAssignment() {
  const { count } = await supabase
    .from('orders')
    .select('id', { count: 'exact', head: true })
    .eq('type', 'visit')
    .eq('status', 'paid');
  return count ?? 0;
}

let channelSeq = 0;
/** A unique realtime channel name (StrictMode mounts effects twice). */
export const channelName = (base: string) => `${base}-${++channelSeq}-${Math.random().toString(36).slice(2, 7)}`;

/** Calls `fn` at most once per `ms` (trailing) — realtime bursts → one reload. */
export function debounce(fn: () => void, ms = 400) {
  let t: ReturnType<typeof setTimeout> | null = null;
  const run = () => {
    if (t) clearTimeout(t);
    t = setTimeout(fn, ms);
  };
  run.cancel = () => t && clearTimeout(t);
  return run;
}

export const copyText = (s: string) => {
  void navigator.clipboard?.writeText(s).catch(() => undefined);
};
