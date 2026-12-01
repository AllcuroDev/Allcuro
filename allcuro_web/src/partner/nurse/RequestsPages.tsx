import { Link } from '../../components/Link'
import { PR } from '../routes'
import { EmptyState, PBody, PCard, PIcon } from '../ui'
import { PageIntro } from './parts'
import { STATUS_LABEL, durationLabel, isOpen, patientLine, statusTone, useVisits, type PartnerOrder, type VisitsState } from './orders'

// "Assigned to you" — visits the ALLCURO team assigned from the admin panel
// (public.orders). There is no accept / decline: the admin matches partners.

export function NurseRequestsPage() {
  const visits = useVisits()
  const open = visits.orders.filter(isOpen)
  return (
    <PBody>
      <PageIntro title="Assigned to you" subtitle="Home visits ALLCURO has assigned to you" />
      {open.length === 0 ? (
        <PCard>
          <VisitsEmpty visits={visits} />
        </PCard>
      ) : (
        <ul className="p-list pn-grid2">
          {open.map((o) => (
            <li key={o.id}>
              <AssignedCard order={o} />
            </li>
          ))}
        </ul>
      )}
    </PBody>
  )
}

/** Empty / loading / offline state shared by the visit lists. */
export function VisitsEmpty({ visits, emptyTitle = 'No visits assigned yet', emptyText }: { visits: VisitsState; emptyTitle?: string; emptyText?: string }) {
  if (visits.phase === 'offline')
    return <EmptyState icon="clipboard" title="Visits aren’t connected" text="This build isn’t connected to ALLCURO bookings." />
  if (visits.phase === 'loading' || visits.phase === 'idle') return <EmptyState icon="clock" title="Loading your visits…" />
  if (visits.phase === 'error') return <EmptyState icon="clipboard" title="Couldn’t load your visits" text={visits.error ?? 'Check your connection and try again.'} />
  return (
    <EmptyState
      icon="clipboard"
      title={emptyTitle}
      text={emptyText !== undefined ? emptyText || undefined : 'When ALLCURO assigns you a home visit it appears here instantly. Keep your availability and skills up to date so the right visits reach you.'}
    />
  )
}

export function AssignedCard({ order: o }: { order: PartnerOrder }) {
  return (
    <Link to={PR.nurseVisit(o.id)} className="p-card pn-req pn-tap" aria-label={`Open visit ${o.code}: ${o.title}, ${patientLine(o)}`}>
      <span className="pn-req-main">
        <span className="p-row-grow pn-ellipsis-col">
          <strong className="pn-title pn-ellipsis">{o.title}</strong>
          <span className="p-muted pn-small pn-ellipsis">
            {patientLine(o)}
            {o.locality ? ` · ${o.locality}` : ''}
          </span>
        </span>
        <span className={`pn-status ${statusTone(o.status)}`}>{STATUS_LABEL[o.status].toUpperCase()}</span>
      </span>
      <span className="pn-timing">
        <PIcon name="clock" size={14} />
        <span className="pn-ellipsis">
          {o.is_instant ? 'Instant' : o.slot || 'Slot not set'} · {durationLabel(o.duration_minutes)}
        </span>
      </span>
      <span className="pn-link">
        {o.status === 'assigned' ? 'Open visit' : 'Continue visit'} <PIcon name="chevron" size={14} />
      </span>
    </Link>
  )
}
