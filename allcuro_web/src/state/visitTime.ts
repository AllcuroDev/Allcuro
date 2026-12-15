import type { Nurse } from '../data/providers'
import { availableAt } from './nearby'

// When the visit should happen, the way home-service apps ask it: "As soon as
// possible" or "Schedule a time" (a date in the next week + an exact time).
// A freelancer can only be booked inside the windows they've set. Same wording
// as the customer app.

export type VisitTimeChoice = { mode: 'asap' } | { mode: 'schedule'; date: string; time: string }

export const SCHEDULE_DAYS = 7
/** A scheduled visit must be at least this far ahead. */
const LEAD_MINUTES = 60

const iso = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

export function scheduleDays(now = new Date()) {
  return Array.from({ length: SCHEDULE_DAYS + 1 }, (_, i) => {
    const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i)
    const label = i === 0 ? 'Today' : i === 1 ? 'Tomorrow' : d.toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short' })
    return { value: iso(d), label }
  })
}

export const timeText = (d: Date) => d.toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' })

export interface ResolvedVisitTime {
  /** null = as soon as possible. */
  at: Date | null
  label: string
}

export type Pro = Pick<Nurse, 'name' | 'available' | 'isFreelance' | 'windows'> | null | undefined

/** The chosen time, or an error telling the customer what to fix ('' error = ok). */
export function resolveVisitTime(choice: VisitTimeChoice | null, pro: Pro, now = new Date()): { value: ResolvedVisitTime | null; error: string } {
  if (!choice) return { value: null, error: 'Choose a time for the visit.' }
  if (choice.mode === 'asap') {
    if (pro && !availableAt(pro, now)) return { value: null, error: `${pro.name} isn’t free right now. Schedule a time instead.` }
    return { value: { at: null, label: 'As soon as possible' }, error: '' }
  }
  if (!choice.date) return { value: null, error: 'Choose a date for the visit.' }
  if (!/^\d{2}:\d{2}$/.test(choice.time)) return { value: null, error: 'Choose a time for the visit.' }
  const [y, m, d] = choice.date.split('-').map(Number)
  const [h, min] = choice.time.split(':').map(Number)
  const at = new Date(y, m - 1, d, h, min, 0, 0)
  if (at.getTime() < now.getTime() + LEAD_MINUTES * 60_000)
    return { value: null, error: 'Pick a time at least 1 hour from now, or choose “As soon as possible”.' }
  if (pro && !availableAt(pro, at)) return { value: null, error: `${pro.name} isn’t available at ${timeText(at)} on that day. Pick a time in their free hours.` }
  const day = scheduleDays(now).find((x) => x.value === choice.date)?.label ?? choice.date
  return { value: { at, label: `${day} · ${timeText(at)}` }, error: '' }
}
