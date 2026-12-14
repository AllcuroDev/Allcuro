import { useEffect } from 'react'
import { memoryStore } from '../../lib/store'
import { supabase } from '../../lib/supabase'
import { toast } from '../../lib/toast'
import { usePartnerSession, usesNurseShell } from '../session'
import { EMPTY_READING, emptyReport, type VisitReport, type VitalReading } from './visitReport'

// Home visits the admin assigned to this partner — public.orders rows with
// partner_id = this partner (see supabase/BOOKING_FLOW.md). Loaded once per
// partner id, kept live with Supabase realtime, and moved along only through
// the partner RPCs (partner_trip_update, start_visit, save_visit_report,
// complete_visit). Nothing here is cached in localStorage.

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

export interface PatientInfo {
  name: string
  age: string
  gender: string
  notes: string
}

export interface PartnerOrder {
  id: string
  code: string
  type: string
  visit_kind: string | null
  title: string
  slot: string
  is_instant: boolean
  duration_minutes: number | null
  patient: Partial<Record<keyof PatientInfo, unknown>> | null
  contact_name: string
  address: string
  locality: string
  city: string
  lat: number | null
  lng: number | null
  status: OrderStatus
  partner_id: string | null
  assigned_at: string | null
  en_route_at: string | null
  arrived_at: string | null
  started_at: string | null
  ends_at: string | null
  completed_at: string | null
  early_finish_reason: string | null
  report: unknown
  report_updated_at: string | null
  created_at: string
}

const COLUMNS =
  'id, code, type, visit_kind, title, slot, is_instant, duration_minutes, patient, contact_name, address, locality, city, lat, lng, status, partner_id, assigned_at, en_route_at, arrived_at, started_at, ends_at, completed_at, early_finish_reason, report, report_updated_at, created_at'

export interface VisitsState {
  /** offline = built without Supabase keys (or no partner row yet). */
  phase: 'idle' | 'loading' | 'ready' | 'error' | 'offline'
  partnerId: string | null
  orders: PartnerOrder[]
  error: string | null
}

export const visitsStore = memoryStore<VisitsState>({ phase: 'idle', partnerId: null, orders: [], error: null })
export const useVisits = () => visitsStore.use()

// ---------------------------------------------------------------- helpers

export const ACTIVE_STATUSES: OrderStatus[] = ['en_route', 'arrived', 'in_progress']
/** Statuses during which the server accepts GPS fixes. */
export const TRACKED_STATUSES: OrderStatus[] = ['assigned', 'en_route', 'arrived', 'in_progress']

export const isActive = (o: PartnerOrder) => ACTIVE_STATUSES.includes(o.status)
export const isOpen = (o: PartnerOrder) => o.status === 'assigned' || isActive(o)

export const STATUS_LABEL: Record<OrderStatus, string> = {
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
}

export const statusTone = (s: OrderStatus) =>
  s === 'completed' ? 'is-ok' : s === 'in_progress' ? 'is-coral' : s === 'cancelled' ? 'is-muted' : 'is-warn'

const rank: Partial<Record<OrderStatus, number>> = { in_progress: 0, arrived: 1, en_route: 2, assigned: 3 }
const time = (iso: string | null) => (iso ? new Date(iso).getTime() : 0)

/** Open visits first (in progress → arrived → on the way → assigned, oldest assignment first), then the rest newest first. */
export function sortVisits(list: PartnerOrder[]): PartnerOrder[] {
  return [...list].sort((a, b) => {
    const ra = rank[a.status] ?? 9
    const rb = rank[b.status] ?? 9
    if (ra !== rb) return ra - rb
    if (ra < 9) return time(a.assigned_at) - time(b.assigned_at)
    return time(b.completed_at ?? b.assigned_at ?? b.created_at) - time(a.completed_at ?? a.assigned_at ?? a.created_at)
  })
}

/** The visit to work on now: one under way, else the next assigned one. */
export const currentVisit = (orders: PartnerOrder[]): PartnerOrder | null => sortVisits(orders).find(isOpen) ?? null

const str = (v: unknown) => (typeof v === 'string' ? v : typeof v === 'number' ? String(v) : '')

export function patientOf(o: PartnerOrder): PatientInfo {
  const p = o.patient ?? {}
  return { name: str(p.name).trim() || o.contact_name || 'Patient', age: str(p.age).trim(), gender: str(p.gender).trim(), notes: str(p.notes).trim() }
}

/** "Asha Rao (64y, Female)" */
export function patientLine(o: PartnerOrder) {
  const p = patientOf(o)
  const bits = [p.age ? `${p.age}y` : '', p.gender].filter(Boolean)
  return bits.length ? `${p.name} (${bits.join(', ')})` : p.name
}

export const fullAddress = (o: PartnerOrder) => [o.address, o.locality, o.city].map((x) => x.trim()).filter(Boolean).join(', ')

export const destinationOf = (o: PartnerOrder) => (o.lat != null && o.lng != null ? { lat: o.lat, lng: o.lng } : null)

export const durationLabel = (mins: number | null) => {
  const m = mins ?? 60
  const h = Math.floor(m / 60)
  return h && m % 60 ? `${h} hr ${m % 60} min` : h ? `${h} hr${h > 1 ? 's' : ''}` : `${m} min`
}

export const KIND_LABEL: Record<string, string> = { nurse: 'Nurse visit', doctor: 'Doctor visit', physiotherapist: 'Physiotherapy visit' }

/** The saved report merged over an empty one, so older / partial rows never crash the form. */
export function reportFrom(raw: unknown): VisitReport {
  const base = emptyReport()
  if (!raw || typeof raw !== 'object') return base
  const r = raw as Partial<VisitReport> & { vitals?: Partial<Record<string, Partial<VitalReading>>> }
  const reading = (k: 'arrival' | 'mid' | 'departure'): VitalReading => ({ ...EMPTY_READING, ...(r.vitals?.[k] ?? {}) })
  const list = (v: unknown) => (Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : [])
  const at = (v: unknown) => (typeof v === 'number' ? v : null)
  return {
    vitals: { arrival: reading('arrival'), mid: reading('mid'), departure: reading('departure') },
    services: list(r.services),
    conditions: list(r.conditions),
    notes: str(r.notes),
    partnerSignature: str(r.partnerSignature),
    partnerSignedAt: at(r.partnerSignedAt),
    patientSignature: str(r.patientSignature),
    patientSignedAt: at(r.patientSignedAt),
    updatedAt: at(r.updatedAt),
  }
}

// ---------------------------------------------------------------- sync

const upsert = (row: PartnerOrder) =>
  visitsStore.set((s) => {
    const i = s.orders.findIndex((o) => o.id === row.id)
    const orders = i < 0 ? [...s.orders, row] : s.orders.map((o) => (o.id === row.id ? { ...o, ...row } : o))
    return { ...s, orders: sortVisits(orders) }
  })

async function load(partnerId: string) {
  if (!supabase) return
  const { data, error } = await supabase
    .from('orders')
    .select(COLUMNS)
    .eq('partner_id', partnerId)
    .eq('type', 'visit')
    .order('assigned_at', { ascending: false, nullsFirst: false })
    .limit(200)
  if (visitsStore.get().partnerId !== partnerId) return
  if (error) {
    visitsStore.set((s) => ({ ...s, phase: s.phase === 'ready' ? 'ready' : 'error', error: error.message }))
    return
  }
  visitsStore.set((s) => ({ ...s, phase: 'ready', error: null, orders: sortVisits((data ?? []) as PartnerOrder[]) }))
}

/** Loads this partner's visits and keeps them live. Returns the cleanup. */
function startSync(partnerId: string | null): () => void {
  if (!supabase || !partnerId) {
    // No partner row for this role yet → nothing can be assigned.
    visitsStore.set({ phase: supabase ? 'ready' : 'offline', partnerId, orders: [], error: null })
    return () => {}
  }
  const sb = supabase
  visitsStore.set({ phase: 'loading', partnerId, orders: [], error: null })
  void load(partnerId)

  const channel = sb
    .channel(`partner-visits-${partnerId}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'orders', filter: `partner_id=eq.${partnerId}` }, (payload) => {
      const row = payload.new as PartnerOrder | undefined
      if (!row?.id || row.type !== 'visit') return
      const before = visitsStore.get().orders.find((o) => o.id === row.id)
      const newlyAssigned =
        row.status === 'assigned' && (!before || before.status !== 'assigned' || before.assigned_at !== row.assigned_at)
      upsert(row)
      if (newlyAssigned && visitsStore.get().phase === 'ready') {
        toast(`New visit assigned — ${row.title}${row.slot ? ` · ${row.slot}` : ''}`, 'info')
      }
    })
    .subscribe()

  // Reassignment to someone else isn't delivered to us (RLS hides the new
  // row), so refresh when the tab comes back and once a minute.
  const onVisible = () => document.visibilityState === 'visible' && void load(partnerId)
  document.addEventListener('visibilitychange', onVisible)
  const poll = window.setInterval(() => document.visibilityState === 'visible' && void load(partnerId), 60_000)

  return () => {
    document.removeEventListener('visibilitychange', onVisible)
    window.clearInterval(poll)
    void sb.removeChannel(channel)
  }
}

/** Mounted once by PartnerApp for nurses and clinicians. */
export function VisitsSync() {
  const s = usePartnerSession()
  const partnerId = s.isLoggedIn && s.role && usesNurseShell(s.role) ? (s.partnerIds?.[s.role] ?? null) : null
  useEffect(() => startSync(partnerId), [partnerId])
  return null
}

/** A visit not in the loaded list (older than the newest 200) — fetched once and merged. */
export async function fetchVisit(id: string): Promise<PartnerOrder | null> {
  if (!supabase || !/^[0-9a-f-]{36}$/i.test(id)) return null
  const { data } = await supabase.from('orders').select(COLUMNS).eq('id', id).eq('type', 'visit').maybeSingle()
  if (data) upsert(data as PartnerOrder)
  return (data as PartnerOrder | null) ?? null
}

// ---------------------------------------------------------------- partner RPCs

async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  if (!supabase) throw new Error('Bookings aren’t available in this build.')
  const { data, error } = await supabase.rpc(name, args)
  if (error) throw new Error(error.message || 'Something went wrong. Please try again.')
  return data as T
}

const rowOf = (data: unknown): PartnerOrder | null => {
  const row = Array.isArray(data) ? data[0] : data
  return row && typeof row === 'object' && 'id' in row ? (row as PartnerOrder) : null
}

export async function tripUpdate(orderId: string, status: 'en_route' | 'arrived') {
  const row = rowOf(await rpc('partner_trip_update', { p_order: orderId, p_status: status }))
  if (row) upsert(row)
  return row
}

export const sendLocation = (orderId: string, lat: number, lng: number, heading: number | null, accuracy: number | null) =>
  rpc<null>('update_partner_location', { p_order: orderId, p_lat: lat, p_lng: lng, p_heading: heading, p_accuracy: accuracy })

export const WRONG_OTP = 'Wrong OTP — ask the patient/family for the 4-digit code in their ALLCURO app. After 5 wrong tries the visit locks.'

/**
 * Starts the visit with the patient's OTP. A wrong OTP comes back as the
 * unchanged row (not an error); after 5 wrong tries the server raises
 * "Too many wrong OTPs…". Throws with the message to show.
 */
export async function startVisit(orderId: string, otp: string) {
  const row = rowOf(await rpc('start_visit', { p_order: orderId, p_otp: otp }))
  if (row) upsert(row)
  if (!row || row.status !== 'in_progress') throw new Error(WRONG_OTP)
  return row
}

export const saveReport = (orderId: string, report: VisitReport) => rpc<null>('save_visit_report', { p_order: orderId, p_report: report })

export const WRONG_END_OTP =
  'Wrong end OTP — ask the patient/family for the 4-digit END code shown in their ALLCURO app now that the visit has started. After 5 wrong tries the visit locks.'

/**
 * Finishes the visit with the patient's END OTP (shown in their app once the
 * visit starts). A wrong OTP comes back as the unchanged row, still
 * in_progress (not an error); after 5 wrong tries the server raises.
 */
export async function completeVisit(orderId: string, report: VisitReport, earlyReason: string | null, endOtp: string) {
  const row = rowOf(
    await rpc('complete_visit', { p_order: orderId, p_report: report, p_early_reason: earlyReason, p_end_otp: endOtp.trim() }),
  )
  if (row) upsert(row)
  if (!row || row.status !== 'completed') throw new Error(WRONG_END_OTP)
  return row
}
