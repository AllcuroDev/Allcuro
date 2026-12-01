import { activeEngagement, saveSignup, type PartnerSession } from '../session'

// Freelance partners pick the dates and times they can take visits. Saved on
// their partners row (details.availability) so the admin sees it when
// assigning. Full-time partners don't get this — ALLCURO sets their roster.
// Same keys as the partner app (availability/freelance_schedule.dart).

export const TIME_SLOTS = [
  { key: 'morning', label: 'Morning', time: '8 AM – 12 PM' },
  { key: 'afternoon', label: 'Afternoon', time: '12 – 4 PM' },
  { key: 'evening', label: 'Evening', time: '4 – 8 PM' },
  { key: 'night', label: 'Night', time: '8 PM – 8 AM' },
] as const

export type TimeSlot = (typeof TIME_SLOTS)[number]['key']

/** yyyy-mm-dd → the slots the partner is free. */
export type FreelanceAvailability = Record<string, TimeSlot[]>

/** How far ahead dates can be opened. */
export const DAYS_AHEAD = 30

/** Freelancers (and partners from before the choice existed) manage dates; full-time partners don't. */
export const isFullTime = (s: PartnerSession) => activeEngagement(s) === 'fullTime'

const SLOT_KEYS = new Set<string>(TIME_SLOTS.map((t) => t.key))

export const isoDate = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

/** The next DAYS_AHEAD dates, starting today. */
export function upcomingDates(from = new Date()): string[] {
  const start = new Date(from.getFullYear(), from.getMonth(), from.getDate())
  return Array.from({ length: DAYS_AHEAD }, (_, i) => isoDate(new Date(start.getFullYear(), start.getMonth(), start.getDate() + i)))
}

/** Saved availability, without past dates or unknown slots. */
export function readAvailability(s: PartnerSession, today = isoDate(new Date())): FreelanceAvailability {
  const raw = s.signup.availability
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {}
  const out: FreelanceAvailability = {}
  for (const [date, slots] of Object.entries(raw as Record<string, unknown>)) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || date < today || !Array.isArray(slots)) continue
    const valid = slots.filter((x): x is TimeSlot => typeof x === 'string' && SLOT_KEYS.has(x))
    if (valid.length) out[date] = TIME_SLOTS.map((t) => t.key).filter((k) => valid.includes(k))
  }
  return out
}

/** Writes the whole map (past dates dropped) to the partner row. */
export function saveAvailability(next: FreelanceAvailability) {
  const today = isoDate(new Date())
  const clean = Object.fromEntries(Object.entries(next).filter(([d, slots]) => d >= today && slots.length > 0))
  saveSignup({ availability: clean, availabilityUpdatedAt: new Date().toISOString() })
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

export const slotLabel = (k: TimeSlot) => TIME_SLOTS.find((t) => t.key === k)?.label ?? k

/** "Today · Morning, Evening" / "Fri 5 Dec · Whole day" for the next open date, or null. */
export function nextAvailable(a: FreelanceAvailability): string | null {
  const first = Object.keys(a).sort()[0]
  if (!first) return null
  const today = isoDate(new Date())
  const { weekday, day, month } = dayLabel(first)
  const slots = a[first]
  return `${first === today ? 'Today' : `${weekday} ${day} ${month}`} · ${slots.length === TIME_SLOTS.length ? 'Whole day' : slots.map(slotLabel).join(', ')}`
}
