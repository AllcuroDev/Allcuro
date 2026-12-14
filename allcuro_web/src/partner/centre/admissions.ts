import { useEffect } from 'react'
import { memoryStore } from '../../lib/store'
import { supabase } from '../../lib/supabase'
import type { PlacementRequest } from './data'

// The centre's admissions — the web twin of the app's CentreService
// (allcuro_partner/lib/features/centre/data/centre_service.dart). An admission
// is a paid `orders` row with type = 'centre' and item->>'partnerId' = this
// centre's partners.id (readable under RLS, supabase/centre_admissions.sql).
// Answers go through rpc('centre_respond_admission'): accept → status
// 'confirmed'; decline (reason required) / waitlist (optional note) keep the
// status for the admin to follow up.

export type AdmissionResponse = 'accepted' | 'declined' | 'waitlisted'

export interface AdmissionsData {
  phase: 'loading' | 'ready' | 'error' | 'offline' | 'none'
  /** Paid admissions waiting for an answer (waitlisted ones included). */
  pending: PlacementRequest[]
  /** Admissions this centre accepted since the 1st of the month. */
  admittedThisMonth: number
  error: string | null
}

type OrderRow = {
  id: string
  code: string | null
  title: string | null
  item: Record<string, unknown> | null
  slot: string | null
  patient: Record<string, unknown> | null
  contact_name: string | null
  centre_response: string | null
}

const text = (v: unknown) => (v == null ? '' : String(v)).trim()
const join = (parts: string[], sep: string) => parts.filter(Boolean).join(sep)

/** Same wording as PlacementRequestSummary.fromOrder in the app. */
export function requestFromOrder(o: OrderRow): PlacementRequest {
  const item = o.item ?? {}
  const patient = o.patient ?? {}
  const room = text(item.roomType)
  const days = typeof item.days === 'number' ? item.days : Number(item.days) || null
  const patientBits = join([text(patient.name), text(patient.age) && `${text(patient.age)} yrs`, text(patient.gender)], ' · ')
  // Phone numbers are never shared: the ALLCURO care desk connects the centre and the family.
  const contact = text(o.contact_name)
  return {
    id: o.id,
    careType: join([text(o.code), room || text(o.title)], ' · '),
    familyContact: contact ? `${contact} · via ALLCURO care desk` : 'Family — via ALLCURO care desk',
    preference: join([patientBits, text(patient.notes)], ' — ') || 'No patient notes',
    duration: join([days ? `${days} days` : '', text(o.slot)], ' · '),
    waitlisted: o.centre_response === 'waitlisted',
  }
}

const COLS = 'id, code, title, item, slot, patient, contact_name, centre_response'

const admissionsStore = memoryStore<AdmissionsData & { partnerId: string | null }>({
  partnerId: null,
  phase: 'loading',
  pending: [],
  admittedThisMonth: 0,
  error: null,
})

async function load(partnerId: string) {
  if (!supabase) return
  const monthStart = new Date()
  monthStart.setDate(1)
  monthStart.setHours(0, 0, 0, 0)
  const [p, a] = await Promise.all([
    supabase
      .from('orders')
      .select(COLS)
      .eq('type', 'centre')
      .eq('item->>partnerId', partnerId)
      .eq('payment_status', 'paid')
      .eq('status', 'paid')
      .order('created_at', { ascending: false }),
    supabase
      .from('orders')
      .select('id', { count: 'exact', head: true })
      .eq('type', 'centre')
      .eq('item->>partnerId', partnerId)
      .eq('centre_response', 'accepted')
      .gte('centre_response_at', monthStart.toISOString()),
  ])
  if (admissionsStore.get().partnerId !== partnerId) return
  const error = p.error ?? a.error
  if (error) {
    admissionsStore.set((d) => ({ ...d, phase: d.phase === 'ready' ? 'ready' : 'error', error: error.message }))
    return
  }
  admissionsStore.set({
    partnerId,
    phase: 'ready',
    pending: ((p.data ?? []) as OrderRow[]).filter((r) => r.centre_response !== 'declined').map(requestFromOrder),
    admittedThisMonth: a.count ?? 0,
    error: null,
  })
}

function startSync(partnerId: string | null): () => void {
  if (!supabase || !partnerId) {
    admissionsStore.set({ partnerId, phase: !supabase ? 'offline' : 'none', pending: [], admittedThisMonth: 0, error: null })
    return () => {}
  }
  const db = supabase
  if (admissionsStore.get().partnerId !== partnerId)
    admissionsStore.set({ partnerId, phase: 'loading', pending: [], admittedThisMonth: 0, error: null })
  void load(partnerId)

  // A new paid admission (or an admin change) → reload. RLS limits the feed to
  // the orders this centre can read.
  let timer = 0
  const reload = () => {
    window.clearTimeout(timer)
    timer = window.setTimeout(() => void load(partnerId), 250)
  }
  const channel = db
    .channel(`centre-admissions-${partnerId}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'orders', filter: 'type=eq.centre' }, reload)
    .subscribe()
  const onVisible = () => document.visibilityState === 'visible' && reload()
  document.addEventListener('visibilitychange', onVisible)
  return () => {
    window.clearTimeout(timer)
    document.removeEventListener('visibilitychange', onVisible)
    void db.removeChannel(channel)
  }
}

/** The centre's open admissions and this month's admitted count, kept live while mounted. */
export function useAdmissions(partnerId: string | null | undefined): AdmissionsData {
  const id = partnerId ?? null
  useEffect(() => startSync(id), [id])
  const data = admissionsStore.use()
  return data.partnerId === id ? data : { phase: !supabase ? 'offline' : id ? 'loading' : 'none', pending: [], admittedThisMonth: 0, error: null }
}

/** rpc('centre_respond_admission'). Throws the database's message on failure; reloads either way. */
export async function respondAdmission(id: string, response: AdmissionResponse, note = '') {
  if (!supabase) throw new Error('Admissions need a connection to ALLCURO.')
  try {
    const { error } = await supabase.rpc('centre_respond_admission', { p_order: id, p_response: response, p_note: note.trim() })
    if (error) throw new Error(error.message)
  } finally {
    const partnerId = admissionsStore.get().partnerId
    if (partnerId) void load(partnerId)
  }
}

export const acceptAdmission = (id: string) => respondAdmission(id, 'accepted')
export const declineAdmission = (id: string, reason: string) => respondAdmission(id, 'declined', reason)
export const waitlistAdmission = (id: string, note: string) => respondAdmission(id, 'waitlisted', note)
