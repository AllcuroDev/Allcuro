import { useEffect, useState } from 'react'
import type { BillLine } from '../data/booking'
import { site } from '../data/site'
import { memoryStore } from '../lib/store'
import { supabase } from '../lib/supabase'
import type { VisitReport } from '../partner/nurse/visitReport'
import { useAuth } from './auth'
import { addressCity, fullAddress, type UserAddress } from './location'

// The signed-in customer's bookings: public.orders (supabase/orders.sql),
// created and marked paid by the `payments` Edge Function, then moved along by
// the admin and the assigned partner. Kept live with Supabase Realtime.

export type OrderType = 'visit' | 'centre' | 'equipment' | 'medicine'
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
  | 'cancelled'

export interface Order {
  id: string
  code: string
  customer_id: string
  type: OrderType
  visit_kind: 'nurse' | 'doctor' | 'physiotherapist' | null
  title: string
  /* eslint-disable-next-line @typescript-eslint/no-explicit-any */
  item: Record<string, any>
  slot: string
  is_instant: boolean
  duration_minutes: number | null
  patient: { name?: string; age?: number | null; gender?: string; notes?: string }
  contact_name: string
  contact_phone: string
  address: string
  locality: string
  city: string
  lat: number | null
  lng: number | null
  lines: BillLine[]
  subtotal: number
  discount: number
  amount: number
  payment_status: 'pending' | 'paid' | 'failed' | 'refunded'
  payment_method: string
  paid_at: string | null
  /** Cashfree order id and payment id — shown on the receipt. */
  cf_order_id?: string | null
  cf_payment_id?: string | null
  status: OrderStatus
  partner_id: string | null
  assigned_at: string | null
  en_route_at: string | null
  arrived_at: string | null
  started_at: string | null
  ends_at: string | null
  completed_at: string | null
  report: Partial<VisitReport> | null
  rating: number | null
  review: string
  cancel_reason: string
  /** Centre admissions: the centre's answer (supabase/centre_admissions.sql). */
  centre_response?: 'accepted' | 'declined' | 'waitlisted' | null
  centre_response_note?: string
  centre_response_at?: string | null
  created_at: string
  updated_at: string
}

export interface OrderEvent {
  id: number
  status: string
  actor: string
  note: string
  created_at: string
}

/** Public profile of the assigned partner (public.partners_public). */
export interface PartnerInfo {
  id: string
  kind: string
  display_name: string
  photo_url: string | null
  headline: string
  qualification: string
  experience_years: number | null
  rating: number | null
  review_count: number
}

export interface PartnerFix {
  lat: number
  lng: number
  heading: number | null
  updated_at: string
}

export const bookingsAvailable = !!supabase
export const NO_BACKEND = 'Online booking isn’t available in this build.'

// ---------------------------------------------------------------- labels

const ACTIVE: OrderStatus[] = ['paid', 'assigned', 'confirmed', 'en_route', 'arrived', 'in_progress']
export const isActive = (o: Pick<Order, 'status'>) => ACTIVE.includes(o.status)
/** Payment receipts exist once money was taken: paid, or paid and later refunded. */
export const hasReceipt = (o: Pick<Order, 'payment_status' | 'paid_at'>) =>
  (o.payment_status === 'paid' || o.payment_status === 'refunded') && !!o.paid_at
export const receiptPath = (id: string) => `/bookings/${id}/receipt`
/** Statuses the start OTP is shown in (my_order_otp returns it only then). */
export const OTP_STATUSES: OrderStatus[] = ['paid', 'assigned', 'en_route', 'arrived']
export const TRACKING_STATUSES: OrderStatus[] = ['assigned', 'en_route', 'arrived']

export const professionalLabel = (o: Pick<Order, 'visit_kind'>) =>
  o.visit_kind === 'doctor' ? 'doctor' : o.visit_kind === 'physiotherapist' ? 'physiotherapist' : 'nurse'

const NON_VISIT_LABELS: Record<Exclude<OrderType, 'visit'>, Partial<Record<OrderStatus, string>>> = {
  centre: { paid: 'Booking received', confirmed: 'Admission confirmed', in_progress: 'Admitted', completed: 'Discharged' },
  equipment: { paid: 'Order received', confirmed: 'Confirmed', in_progress: 'Delivered · Active rental', completed: 'Returned' },
  medicine: { paid: 'Order placed', confirmed: 'Pharmacist verified', in_progress: 'Out for delivery', completed: 'Delivered' },
}

/** What the customer sees for an order's status. */
export function statusLabel(o: Pick<Order, 'type' | 'status' | 'visit_kind'>, partnerName?: string | null) {
  switch (o.status) {
    case 'awaiting_payment':
      return 'Payment pending'
    case 'payment_failed':
      return 'Payment failed'
    case 'cancelled':
      return 'Cancelled'
  }
  if (o.type !== 'visit') return NON_VISIT_LABELS[o.type][o.status] ?? 'Confirmed'
  const first = partnerName?.split(' ')[0]
  switch (o.status) {
    case 'paid':
      return `Finding your ${professionalLabel(o)}`
    case 'assigned':
      return first ? `${partnerName} assigned` : 'Professional assigned'
    case 'en_route':
      return 'On the way'
    case 'arrived':
      return 'Arrived'
    case 'in_progress':
      return 'Visit in progress'
    case 'completed':
      return 'Completed'
    default:
      return 'Confirmed'
  }
}

// ---------------------------------------------------------------- list (live)

interface ListState {
  uid: string | null
  status: 'idle' | 'loading' | 'ready' | 'error'
  orders: Order[]
  error: string
}

const list = memoryStore<ListState>({ uid: null, status: 'idle', orders: [], error: '' })

const byNewest = (a: Order, b: Order) => b.created_at.localeCompare(a.created_at)

function upsert(row: Order) {
  list.set((s) => {
    if (s.uid && row.customer_id !== s.uid) return s
    const rest = s.orders.filter((o) => o.id !== row.id)
    return { ...s, orders: [row, ...rest].sort(byNewest) }
  })
}

/* eslint-disable-next-line @typescript-eslint/no-explicit-any */
let channel: any = null
let users = 0
let starting: Promise<void> | null = null

async function start() {
  if (!supabase) return
  const db = supabase
  const { data } = await db.auth.getSession()
  const uid = data.session?.user.id ?? null
  if (!uid) {
    list.set({ uid: null, status: 'error', orders: [], error: 'Your session has expired. Please sign in again.' })
    return
  }
  if (list.get().uid === uid && channel) return
  stop()
  list.set({ uid, status: 'loading', orders: [], error: '' })
  channel = db
    .channel(`customer-orders:${uid}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'orders', filter: `customer_id=eq.${uid}` }, (p) => {
      if (p.eventType === 'DELETE') {
        const id = (p.old as { id?: string }).id
        list.set((s) => ({ ...s, orders: s.orders.filter((o) => o.id !== id) }))
      } else upsert(p.new as Order)
    })
    .subscribe()
  const { data: rows, error } = await db
    .from('orders')
    .select('*')
    .eq('customer_id', uid)
    .order('created_at', { ascending: false })
    .limit(200)
  if (list.get().uid !== uid) return
  if (error) list.set((s) => ({ ...s, status: 'error', error: error.message }))
  else
    list.set((s) => {
      // Keep anything realtime delivered while the query was in flight.
      const fetched = (rows ?? []) as Order[]
      const extra = s.orders.filter((o) => !fetched.some((f) => f.id === o.id))
      return { ...s, status: 'ready', orders: [...extra, ...fetched].sort(byNewest) }
    })
}

function stop() {
  if (channel && supabase) void supabase.removeChannel(channel)
  channel = null
}

function ensure() {
  starting ??= start().finally(() => {
    starting = null
  })
  return starting
}

if (supabase) {
  supabase.auth.onAuthStateChange((event) => {
    if (event === 'SIGNED_OUT') {
      stop()
      list.set({ uid: null, status: 'idle', orders: [], error: '' })
    } else if (event === 'SIGNED_IN' && users > 0) {
      // Defer: auth callbacks must not await other Supabase calls.
      setTimeout(() => void ensure(), 0)
    }
  })
}

/** The signed-in customer's orders, newest first, kept live. */
export function useOrders() {
  const { isLoggedIn } = useAuth()
  const state = list.use()
  useEffect(() => {
    if (!supabase || !isLoggedIn) return
    users++
    void ensure()
    return () => {
      users--
      // Keep the channel a moment so moving between pages doesn't resubscribe.
      setTimeout(() => {
        if (users === 0) {
          stop()
          list.set((s) => ({ ...s, uid: null, status: 'idle' }))
        }
      }, 1500)
    }
  }, [isLoggedIn])
  return state
}

/** One order (from the live list, fetched directly if it isn't there yet). */
export function useOrder(id: string) {
  const state = useOrders()
  const order = state.orders.find((o) => o.id === id) ?? null
  const [missing, setMissing] = useState<string | null>(null)
  const ready = state.status === 'ready'
  useEffect(() => {
    if (!supabase || !ready || order || !/^[0-9a-f-]{36}$/i.test(id)) return
    let live = true
    void supabase
      .from('orders')
      .select('*')
      .eq('id', id)
      .maybeSingle()
      .then(({ data }) => {
        if (!live) return
        if (data) upsert(data as Order)
        else setMissing(id)
      })
    return () => {
      live = false
    }
  }, [id, ready, order])
  const notFound = missing === id || (ready && !/^[0-9a-f-]{36}$/i.test(id))
  return { order, loading: !order && !notFound && state.status !== 'error', notFound, error: state.error }
}

/** Puts a row returned by the payments function / an RPC into the list right away. */
export function rememberOrder(row: Partial<Order> & { id: string }) {
  const current = list.get().orders.find((o) => o.id === row.id)
  if (current) upsert({ ...current, ...row })
  else if (row.customer_id && row.created_at) upsert(row as Order)
}

// ---------------------------------------------------------------- detail helpers

/** The visit start OTP, while the visit hasn't started. Re-read when the status changes. */
export function useOrderOtp(order: Pick<Order, 'id' | 'type' | 'status'> | null) {
  const [otp, setOtp] = useState<{ key: string; value: string | null } | null>(null)
  // Before the visit: the start code. While it runs: the end code.
  const want = !!order && order.type === 'visit' && (OTP_STATUSES.includes(order.status) || order.status === 'in_progress')
  const key = order ? `${order.id}:${order.status}` : ''
  useEffect(() => {
    if (!supabase || !want) return
    let live = true
    void supabase.rpc('my_order_otp', { p_order: key.split(':')[0] }).then(({ data }) => {
      if (live) setOtp({ key, value: typeof data === 'string' ? data : null })
    })
    return () => {
      live = false
    }
  }, [key, want])
  return want && otp?.key === key ? otp.value : null
}

/** Status history (order_events), refreshed whenever the order changes. */
export function useOrderEvents(order: Pick<Order, 'id' | 'updated_at'> | null) {
  const [events, setEvents] = useState<{ id: string; rows: OrderEvent[] } | null>(null)
  const id = order?.id ?? ''
  const stamp = order?.updated_at ?? ''
  useEffect(() => {
    if (!supabase || !id) return
    let live = true
    void supabase
      .from('order_events')
      .select('id, status, actor, note, created_at')
      .eq('order_id', id)
      .order('created_at')
      .then(({ data }) => {
        if (live) setEvents({ id, rows: (data ?? []) as OrderEvent[] })
      })
    return () => {
      live = false
    }
  }, [id, stamp])
  return events?.id === id ? events.rows : []
}

const partners = memoryStore<Record<string, PartnerInfo | null>>({})
const partnerLoads = new Set<string>()

/** Public profile of a partner (cached for the visit). */
export function usePartner(id: string | null | undefined) {
  const all = partners.use()
  useEffect(() => {
    if (!supabase || !id || partnerLoads.has(id)) return
    partnerLoads.add(id)
    void supabase
      .from('partners_public')
      .select('id, kind, display_name, photo_url, headline, qualification, experience_years, rating, review_count')
      .eq('id', id)
      .maybeSingle()
      .then(({ data, error }) => {
        if (error) partnerLoads.delete(id)
        partners.set((p) => ({ ...p, [id]: (data as PartnerInfo | null) ?? null }))
      })
  }, [id])
  return id ? (all[id] ?? null) : null
}

/** The assigned partner's latest GPS fix for a visit, live while `enabled`. */
export function usePartnerLocation(orderId: string, enabled: boolean) {
  const [fix, setFix] = useState<{ id: string; at: PartnerFix | null } | null>(null)
  useEffect(() => {
    if (!supabase || !enabled) return
    const db = supabase
    let live = true
    const set = (row: Partial<PartnerFix> | null) => {
      if (!live) return
      const ok = row && typeof row.lat === 'number' && typeof row.lng === 'number'
      setFix({ id: orderId, at: ok ? (row as PartnerFix) : null })
    }
    const ch = db
      .channel(`partner-location:${orderId}`)
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'partner_locations', filter: `order_id=eq.${orderId}` },
        (p) => set(p.eventType === 'DELETE' ? null : (p.new as PartnerFix)),
      )
      .subscribe()
    void db
      .from('partner_locations')
      .select('lat, lng, heading, updated_at')
      .eq('order_id', orderId)
      .maybeSingle()
      .then(({ data }) => set(data as PartnerFix | null))
    return () => {
      live = false
      void db.removeChannel(ch)
    }
  }, [orderId, enabled])
  return enabled && fix?.id === orderId ? fix.at : null
}

export async function rateOrder(id: string, stars: number, review: string) {
  if (!supabase) throw new Error(NO_BACKEND)
  const { error } = await supabase.rpc('rate_order', { p_order: id, p_stars: stars, p_review: review })
  if (error) throw new Error(error.message)
  rememberOrder({ id, rating: stars, review })
}

// ---------------------------------------------------------------- checkout helpers

/** Address fields for the payments function, from the chosen care address. */
export function checkoutPlace(a: UserAddress, profileCity = '') {
  // The visit's city is the chosen address's city: partners are matched on it.
  const city = addressCity(a) || profileCity || site.cities[0] || ''
  const parts = a.locality.split(',').map((x) => x.trim()).filter(Boolean)
  const locality = a.city ? a.locality : parts.length > 1 ? parts.slice(0, -1).join(', ') : a.locality
  return { address: fullAddress(a), locality, city }
}


/**
 * Coordinates for a visit: saved with a detected address, or asked from the
 * browser once when the address *is* the device's location. Never blocks
 * checkout — the map geocodes the address when this is null.
 */
export async function visitCoords(a: UserAddress): Promise<{ lat: number; lng: number } | null> {
  if (typeof a.lat === 'number' && typeof a.lng === 'number') return { lat: a.lat, lng: a.lng }
  if (a.id !== 'gps' || !('geolocation' in navigator)) return null
  return new Promise((resolve) =>
    navigator.geolocation.getCurrentPosition(
      (p) => resolve({ lat: p.coords.latitude, lng: p.coords.longitude }),
      () => resolve(null),
      { enableHighAccuracy: true, timeout: 8000, maximumAge: 300000 },
    ),
  )
}

// Older builds kept fake bookings in localStorage; they are never read now.
try {
  localStorage.removeItem('allcuro.bookings')
} catch {
  // storage unavailable
}
