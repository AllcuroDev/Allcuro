import { useEffect, useState } from 'react'
import { BoltIcon } from '../components/Icons'
import { Spinner } from '../components/ui'
import { availableAt } from '../state/nearby'
import type { Pro } from '../state/visitTime'
import { ASAP_LABEL, dayLabel, dayRange, deliveryWindows, LEAD_MINUTES, slotDays, slotGroup, visitSlots, type SlotPick } from './draft'
import { freeAt, openSlots } from './visit'

const isoDay = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

/**
 * Pick a day, then a time: "As soon as possible" or a slot. With a chosen
 * professional only their free slots can be picked (public.partner_open_slots:
 * duty, a freelancer's windows, no other visit then). `mode="delivery"`
 * offers delivery windows instead (equipment).
 */
export function SlotPicker({
  mode = 'visit',
  partnerId,
  pro,
  minutes = 60,
  asap = true,
  value,
  onChange,
}: {
  mode?: 'visit' | 'delivery'
  partnerId?: string
  /** The professional's availability, when the server can't be asked. */
  pro?: Pro
  minutes?: number
  asap?: boolean
  value: SlotPick | null
  onChange: (p: SlotPick) => void
}) {
  const days = slotDays()
  const [now] = useState(() => new Date())
  const lead = now.getTime() + (mode === 'delivery' ? 120 : LEAD_MINUTES) * 60_000
  // Late in the evening today has nothing left: start on tomorrow.
  const todayLeft = mode === 'delivery' ? deliveryWindows(days[0].value).some((w) => w.at.getTime() >= lead) : visitSlots(days[0].value).some((s) => s.at.getTime() >= lead)
  const [day, setDay] = useState(() => (value?.at ? isoDay(new Date(value.at)) : todayLeft || (asap && mode === 'visit') ? days[0].value : days[1].value))

  // Free start times per day for the chosen professional (null = couldn't check).
  const [open, setOpen] = useState<Record<string, Set<number> | null>>({})
  const key = partnerId ? `${partnerId}|${day}|${minutes}` : ''
  useEffect(() => {
    if (!key || mode !== 'visit' || key in open) return
    let live = true
    const { from, to } = dayRange(day)
    void openSlots(partnerId!, from, to, minutes).then((set) => {
      if (live) setOpen((o) => ({ ...o, [key]: set }))
    })
    return () => {
      live = false
    }
  }, [key, mode, day, partnerId, minutes, open])

  // Can they come right now?
  const [freeNow, setFreeNow] = useState<boolean | null>(partnerId ? null : true)
  useEffect(() => {
    if (!partnerId || mode !== 'visit' || !asap) return
    let live = true
    void freeAt([partnerId], new Date(), minutes).then((set) => {
      if (live) setFreeNow(set ? set.has(partnerId) : pro ? availableAt(pro, new Date()) : true)
    })
    return () => {
      live = false
    }
  }, [partnerId, mode, asap, minutes, pro])

  const isToday = day === days[0].value
  const pick = (at: Date | null, label: string) => onChange({ at: at ? at.toISOString() : null, label: at ? `${dayLabel(day)} · ${label}` : ASAP_LABEL })
  const chosen = (at: Date | null) => (at ? value?.at === at.toISOString() : value?.at === null)

  const loading = !!key && mode === 'visit' && !(key in open)
  const free = key ? open[key] : undefined
  const canStart = (at: Date) => {
    if (at.getTime() < lead) return false
    if (!partnerId) return true
    if (free) return free.has(at.getTime())
    return pro ? availableAt(pro, at) : true
  }

  const slots = mode === 'delivery' ? deliveryWindows(day) : visitSlots(day)
  const upcoming = slots.filter((s) => s.at.getTime() >= lead)
  const groups = ['Morning', 'Afternoon', 'Evening']
    .map((g) => ({ g, list: upcoming.filter((s) => slotGroup(s.at) === g) }))
    .filter((x) => x.list.length)
  const anyFree = upcoming.some((s) => canStart(s.at))

  return (
    <div className="slots">
      <div className="slot-days" role="radiogroup" aria-label="Day">
        {days.map((d, i) => {
          const date = new Date(`${d.value}T00:00:00`)
          return (
            <button key={d.value} type="button" role="radio" aria-checked={day === d.value} className={`slot-day ${day === d.value ? 'is-on' : ''}`} onClick={() => setDay(d.value)}>
              <small>{i === 0 ? 'Today' : i === 1 ? 'Tmrw' : date.toLocaleDateString('en-IN', { weekday: 'short' })}</small>
              <strong>{date.getDate()}</strong>
              <small>{date.toLocaleDateString('en-IN', { month: 'short' })}</small>
            </button>
          )
        })}
      </div>

      {mode === 'visit' && asap && isToday && freeNow !== false && (
        <button type="button" className={`slot-asap ${chosen(null) ? 'is-on' : ''}`} aria-pressed={chosen(null)} disabled={freeNow === null} onClick={() => pick(null, ASAP_LABEL)}>
          <BoltIcon size={18} />
          <span>
            <strong>{ASAP_LABEL}</strong>
            <small>{freeNow === null ? 'Checking…' : 'Usually within 60 minutes'}</small>
          </span>
        </button>
      )}

      {loading ? (
        <p className="slot-note">
          <Spinner /> Checking free times…
        </p>
      ) : (
        <>
          {groups.map(({ g, list }) => (
            <div key={g} className="slot-group">
              <h4>{g}</h4>
              <div className={`slot-grid ${mode === 'delivery' ? 'is-wide' : ''}`} role="radiogroup" aria-label={`${g} times`}>
                {list.map((s) => {
                  const ok = canStart(s.at)
                  const on = chosen(s.at)
                  return (
                    <button
                      key={s.at.toISOString()}
                      type="button"
                      role="radio"
                      aria-checked={on}
                      className={`slot ${on ? 'is-on' : ''}`}
                      disabled={!ok}
                      title={ok ? undefined : 'Not free then'}
                      onClick={() => pick(s.at, s.label)}
                    >
                      {s.label}
                    </button>
                  )
                })}
              </div>
            </div>
          ))}
          {!anyFree && <p className="slot-note">{upcoming.length ? 'No free times on this day. Try another day.' : 'Nothing left today. Pick another day.'}</p>}
        </>
      )}
    </div>
  )
}
