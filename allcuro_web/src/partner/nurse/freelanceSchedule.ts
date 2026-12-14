import { memoryStore } from '../../lib/store'
import { supabase } from '../../lib/supabase'
import { activeEngagement, partnerSession, type PartnerSession } from '../session'

// Freelance partners (nurses, doctors, physiotherapists) say when they can take
// visits as time windows, e.g. "today 12:00 – 21:00". Saved as rows of
// public.partner_availability (starts_at / ends_at, India time). Families only
// see — and can only book — a freelancer during these windows. Full-time
// partners don't get this: ALLCURO sets their roster.
// Same rules as the partner app (availability/freelance_schedule.dart).

/** How far ahead dates can be opened. */
export const DAYS_AHEAD = 30

/** All times are India time, whatever the browser's zone. */
const TZ = 'Asia/Kolkata'
const IST_OFFSET = '+05:30'

export interface AvailabilityWindow {
  id: string
  startsAt: string
  endsAt: string
}

/** Freelancers (and partners from before the choice existed) manage windows; full-time partners don't. */
export const isFullTime = (s: PartnerSession) => activeEngagement(s) === 'fullTime'

export const isoDate = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

/** yyyy-mm-dd of an instant, in India time. */
export const istDate = (iso: string | Date) =>
  new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(iso))

/** "12:00 PM" in India time. */
export const istTime = (iso: string) => new Date(iso).toLocaleTimeString('en-IN', { timeZone: TZ, hour: 'numeric', minute: '2-digit' })

/** "HH:MM" (24 h) in India time, for <input type="time">. */
export const istClock = (iso: string) =>
  new Intl.DateTimeFormat('en-GB', { timeZone: TZ, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date(iso))

/** The next DAYS_AHEAD dates (India time), starting today. */
export function upcomingDates(from = new Date()): string[] {
  const today = istDate(from)
  const [y, m, d] = today.split('-').map(Number)
  return Array.from({ length: DAYS_AHEAD }, (_, i) => isoDate(new Date(y, m - 1, d + i)))
}

export const dayLabel = (iso: string) => {
  const d = new Date(`${iso}T00:00:00`)
  return {
    weekday: d.toLocaleDateString('en-IN', { weekday: 'short' }),
    day: d.getDate(),
    month: d.toLocaleDateString('en-IN', { month: 'short' }),
    long: d.toLocaleDateString('en-IN', { weekday: 'long', day: 'numeric', month: 'long' }),
  }
}

/** "12:00 PM – 9:00 PM" (adds "next day" when it runs past midnight). */
export const windowLabel = (w: AvailabilityWindow) =>
  `${istTime(w.startsAt)} – ${istTime(w.endsAt)}${istDate(w.endsAt) !== istDate(w.startsAt) ? ' (next day)' : ''}`

/**
 * Date + "HH:MM" start / end in India time → ISO instants. An end at or before
 * the start runs into the next day (e.g. 20:00 – 08:00). Throws a readable
 * message when the window is invalid.
 */
export function toInstants(date: string, start: string, end: string): { startsAt: string; endsAt: string } {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !/^\d{2}:\d{2}$/.test(start) || !/^\d{2}:\d{2}$/.test(end)) {
    throw new Error('Pick a date, a start time and an end time.')
  }
  const s = new Date(`${date}T${start}:00${IST_OFFSET}`)
  let e = new Date(`${date}T${end}:00${IST_OFFSET}`)
  if (e <= s) e = new Date(e.getTime() + 24 * 3600_000)
  if (e.getTime() <= Date.now()) throw new Error('That time has already passed.')
  if (e.getTime() - s.getTime() > 24 * 3600_000) throw new Error('One window can be at most 24 hours.')
  return { startsAt: s.toISOString(), endsAt: e.toISOString() }
}

// ---------------------------------------------------------------- store

interface ScheduleState {
  partnerId: string | null
  windows: AvailabilityWindow[]
  loading: boolean
  error: string | null
}

export const scheduleStore = memoryStore<ScheduleState>({ partnerId: null, windows: [], loading: false, error: null })

const activePartnerId = () => {
  const s = partnerSession.get()
  return (s.role ? s.partnerIds[s.role] : undefined) ?? null
}

const sortWindows = (w: AvailabilityWindow[]) => [...w].sort((a, b) => a.startsAt.localeCompare(b.startsAt))

/** Loads the partner's upcoming windows (past ones are hidden). */
export async function loadSchedule(force = false) {
  const partnerId = activePartnerId()
  const cur = scheduleStore.get()
  if (!supabase || !partnerId) {
    scheduleStore.set({ partnerId, windows: [], loading: false, error: null })
    return
  }
  if (!force && cur.partnerId === partnerId && (cur.loading || cur.windows.length)) return
  scheduleStore.set({ ...cur, partnerId, loading: true, error: null })
  const { data, error } = await supabase
    .from('partner_availability')
    .select('id, starts_at, ends_at')
    .eq('partner_id', partnerId)
    .gt('ends_at', new Date().toISOString())
    .order('starts_at')
  if (error) {
    scheduleStore.set((s) => ({ ...s, loading: false, error: `Could not load your availability: ${error.message}` }))
    return
  }
  scheduleStore.set({
    partnerId,
    loading: false,
    error: null,
    windows: (data ?? []).map((r) => ({ id: r.id as string, startsAt: r.starts_at as string, endsAt: r.ends_at as string })),
  })
}

const overlaps = (a: { startsAt: string; endsAt: string }, b: AvailabilityWindow) => a.startsAt < b.endsAt && b.startsAt < a.endsAt

/** Adds a window, or replaces `editId`. Rejects with a readable message. */
export async function saveWindow(date: string, start: string, end: string, editId?: string) {
  const partnerId = activePartnerId()
  if (!supabase || !partnerId) throw new Error('Finish signing up first.')
  const next = toInstants(date, start, end)
  if (scheduleStore.get().windows.some((w) => w.id !== editId && overlaps(next, w))) {
    throw new Error('This overlaps a time you already added. Edit that one instead.')
  }
  const row = { partner_id: partnerId, starts_at: next.startsAt, ends_at: next.endsAt }
  const { data, error } = editId
    ? await supabase.from('partner_availability').update(row).eq('id', editId).select('id, starts_at, ends_at').single()
    : await supabase.from('partner_availability').insert(row).select('id, starts_at, ends_at').single()
  if (error) throw new Error(`Could not save: ${error.message}`)
  const saved: AvailabilityWindow = { id: data.id as string, startsAt: data.starts_at as string, endsAt: data.ends_at as string }
  scheduleStore.set((s) => ({ ...s, windows: sortWindows([...s.windows.filter((w) => w.id !== saved.id), saved]) }))
}

export async function deleteWindow(id: string) {
  if (!supabase) return
  const { error } = await supabase.from('partner_availability').delete().eq('id', id)
  if (error) throw new Error(`Could not delete: ${error.message}`)
  scheduleStore.set((s) => ({ ...s, windows: s.windows.filter((w) => w.id !== id) }))
}

/** Windows that start on this India-time date. */
export const windowsOn = (windows: AvailabilityWindow[], date: string) => windows.filter((w) => istDate(w.startsAt) === date)

/** "Today · 12:00 PM – 9:00 PM" / "Fri 5 Dec · 9:00 AM – 1:00 PM" for the next window, or null. */
export function nextAvailable(windows: AvailabilityWindow[]): string | null {
  const now = new Date().toISOString()
  const first = sortWindows(windows).find((w) => w.endsAt > now)
  if (!first) return null
  const date = istDate(first.startsAt)
  const { weekday, day, month } = dayLabel(date)
  const live = first.startsAt <= now
  return `${live ? 'Now' : date === istDate(new Date()) ? 'Today' : `${weekday} ${day} ${month}`} · ${windowLabel(first)}`
}
