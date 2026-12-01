import { useState } from 'react'
import { Link } from '../../components/Link'
import { PR } from '../routes'
import { PBody, PCard, PIcon } from '../ui'
import { PageIntro } from './parts'
import { STATUS_LABEL, durationLabel, isActive, patientLine, useVisits, type PartnerOrder } from './orders'
import { VisitsEmpty } from './RequestsPages'

// Assigned and past visits by date — schedule/nurse_schedule_screen.dart,
// backed by public.orders.

type Filter = 'upcoming' | 'ongoing' | 'past'

const FILTERS: { value: Filter; label: string }[] = [
  { value: 'upcoming', label: 'Assigned' },
  { value: 'ongoing', label: 'Ongoing' },
  { value: 'past', label: 'Completed' },
]

const bucket = (o: PartnerOrder): Filter | null =>
  o.status === 'assigned' ? 'upcoming' : isActive(o) ? 'ongoing' : o.status === 'completed' || o.status === 'cancelled' ? 'past' : null

/** The date a visit is filed under: when it finished, started, or was assigned. */
const dayOf = (o: PartnerOrder) => new Date(o.completed_at ?? o.started_at ?? o.assigned_at ?? o.created_at)

const dayKey = (d: Date) => `${d.getFullYear()}-${d.getMonth()}-${d.getDate()}`

function dayLabel(d: Date) {
  const today = new Date()
  const yesterday = new Date(Date.now() - 864e5)
  if (dayKey(d) === dayKey(today)) return 'Today'
  if (dayKey(d) === dayKey(yesterday)) return 'Yesterday'
  return d.toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })
}

export function NurseSchedulePage() {
  const visits = useVisits()
  const [filter, setFilter] = useState<Filter>('upcoming')
  const filtered = visits.orders.filter((o) => bucket(o) === filter)

  const groups: { key: string; label: string; items: PartnerOrder[] }[] = []
  for (const o of filtered) {
    const d = dayOf(o)
    const key = dayKey(d)
    const g = groups.find((x) => x.key === key)
    if (g) g.items.push(o)
    else groups.push({ key, label: dayLabel(d), items: [o] })
  }

  return (
    <PBody>
      <PageIntro title="Schedule" subtitle="Your assigned and past visits" />
      <div className="pn-filters" role="tablist" aria-label="Filter visits">
        {FILTERS.map((f) => {
          const count = visits.orders.filter((o) => bucket(o) === f.value).length
          return (
            <button
              key={f.value}
              type="button"
              role="tab"
              aria-selected={filter === f.value}
              className={`pn-filter ${filter === f.value ? 'is-on' : ''}`}
              onClick={() => setFilter(f.value)}
            >
              {f.label} <span className="pn-filter-count">{count}</span>
            </button>
          )
        })}
      </div>

      {filtered.length === 0 ? (
        <PCard>
          <VisitsEmpty
            visits={visits}
            emptyTitle={visits.orders.length === 0 ? 'No visits yet' : 'Nothing here yet'}
            emptyText={visits.orders.length === 0 ? 'Visits ALLCURO assigns to you will be added to your schedule.' : ''}
          />
        </PCard>
      ) : (
        <div className="pn-stack" role="tabpanel">
          {groups.map((g) => (
            <section key={g.key} className="pn-stack pn-gap8" aria-label={g.label}>
              <h2 className="pn-overline">{g.label}</h2>
              <ul className="p-list pn-grid2">
                {g.items.map((o) => (
                  <li key={o.id}>
                    <ScheduleCard order={o} />
                  </li>
                ))}
              </ul>
            </section>
          ))}
        </div>
      )}
    </PBody>
  )
}

function ScheduleCard({ order: o }: { order: PartnerOrder }) {
  const live = isActive(o)
  return (
    <Link to={PR.nurseVisit(o.id)} className="p-card pn-rowcard pn-shift pn-tap">
      <span className={`pn-circle ${live ? '' : 'is-muted'}`}>
        <PIcon name={o.status === 'completed' ? 'check' : o.status === 'cancelled' ? 'close' : 'calendar'} size={20} />
      </span>
      <span className="p-row-grow pn-ellipsis-col">
        <strong className="pn-title pn-ellipsis">
          {o.title} · {patientLine(o)}
        </strong>
        <span className="p-muted pn-small pn-ellipsis">
          {o.is_instant ? 'Instant' : o.slot || 'Slot not set'} · {durationLabel(o.duration_minutes)}
        </span>
        <span className="p-muted pn-small pn-ellipsis">
          {o.code}
          {o.locality ? ` · ${o.locality}` : ''}
          {o.status === 'cancelled' || o.status === 'completed' ? ` · ${STATUS_LABEL[o.status]}` : ''}
        </span>
      </span>
      {live ? <span className="pn-live">LIVE</span> : <PIcon name="chevron" size={18} />}
    </Link>
  )
}
