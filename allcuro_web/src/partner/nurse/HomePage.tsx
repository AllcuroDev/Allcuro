import { RequirementTag } from '../RequirementTag'
import { useEffect, useId, useState } from 'react'
import { Link } from '../../components/Link'
import { Modal } from '../../components/ui'
import { toast } from '../../lib/toast'
import { PR } from '../routes'
import { practitionerIdentity, practitionerStatus, setPractitionerStatus, usePartnerSession } from '../session'
import { PBody, PCard, PIcon, PSectionTitle, Toggle, ToolTile, type PIconName } from '../ui'
import { directionsUrl } from '../../lib/googleMaps'
import { currentVisit, destinationOf, durationLabel, fullAddress, isActive, isOpen, patientLine, useVisits, type PartnerOrder } from './orders'
import { AssignedCard, VisitsEmpty } from './RequestsPages'
import { ProgressBar, SosButton } from './parts'
import {
  availabilityStore,
  effectiveSkills,
  givePoliceConsent,
  greeting,
  hasPoliceConsent,
  isOnDuty,
  nurseDocs,
  setDutyStatus,
  setupProgress,
} from './state'
import { isFullTime, istDate, loadSchedule, nextAvailable, scheduleStore, windowLabel, windowsOn } from './freelanceSchedule'
import { site } from '../../data/site'

// Partner home for nurses and clinicians — features/nurse/presentation/home/nurse_home_screen.dart.
// Three stages driven by verification status: setup hub (onboarding),
// under-review audit card, and the live dashboard (verified).

export function NurseHomePage() {
  const session = usePartnerSession()
  const status = practitionerStatus(session)
  const identity = practitionerIdentity(session)
  const name = session.name || identity?.fullName || 'Partner'
  const isVerified = status === 'verified'
  const isUnderReview = status === 'underReview'
  const isClinician = session.role === 'clinician'
  const fullTime = isFullTime(session)
  // An SOS from home is tied to the visit under way, if any.
  const active = currentVisit(useVisits().orders)
  const activeVisitId = active && isActive(active) ? active.id : null

  return (
    <PBody>
      <div className="pn-greet">
        <div className="pn-greet-text">
          <span>{greeting()}</span>
          <h1>{name}</h1>
          <Link to={PR.profile} className="pn-link">
            View profile <PIcon name="chevron" size={14} />
          </Link>
        </div>
        <SosButton
          text="Sends an emergency alert to ALLCURO HQ with your location, and lets you call 112 or the 24x7 clinical desk."
          orderId={activeVisitId}
        />
      </div>

      {isVerified && !fullTime && <DutyStatusBar />}

      <div className="pn-home-grid">
        <div className="pn-col">
          {!isVerified && !isUnderReview && <SetupHub />}
          {isUnderReview && <UnderReviewCard />}
          {isVerified && <LiveDashboard />}
        </div>

        <aside className="pn-col" aria-label={isVerified ? 'Tools' : 'Setup modules'}>
          <PSectionTitle>{isVerified ? (isClinician ? 'Clinical Tools & Practice' : 'Nursing Tools & Practice') : 'Setup Modules'}</PSectionTitle>
          <div className="p-tools pn-tools">
            <ToolTile to={PR.nurseAvailability} icon={fullTime ? 'star' : 'calendar'} label={fullTime ? 'Skills & Roster' : 'My Availability'} />
            <ToolTile to={PR.nurseRatings} icon="chart" label="Performance" />
            <ToolTile to={PR.bankAccount} icon="bank" label="Bank Payout" />
            <ToolTile to={PR.nurseEarnings} icon="wallet" label="Earnings" />
            <ToolTile to={PR.nurseDocuments} icon="file" label="Documents" />
            <ToolTile to={PR.nurseTraining} icon="book" label="Training" />
            <ToolTile to={PR.nurseReferral} icon="gift" label="Referral" />
            <ToolTile to={PR.nurseSupport} icon="help" label="24x7 SOS" />
            <ToolTile to={PR.profile} icon="user" label="Profile" />
          </div>
        </aside>
      </div>
    </PBody>
  )
}

// ---------------------------------------------------------------- duty bar

/** Freelancers only: taking visits or paused, and today's / the next times they've added. */
function DutyStatusBar() {
  const session = usePartnerSession()
  const a = { isOnDuty: isOnDuty(availabilityStore.use(), session) }
  const sched = scheduleStore.use()
  useEffect(() => {
    void loadSchedule()
  }, [])
  const today = windowsOn(sched.windows, istDate(new Date()))
  const next = nextAvailable(sched.windows)
  return (
    <div className={`pn-duty ${a.isOnDuty ? 'is-on' : ''}`}>
      <span className="pn-duty-dot" aria-hidden="true" />
      <div className="pn-duty-text">
        <strong>{a.isOnDuty ? 'TAKING VISITS' : 'PAUSED'}</strong>
        <Link to={PR.nurseAvailability} className="pn-duty-timing" aria-label="Set the times you're available">
          {today.length
            ? `Today: ${today.map(windowLabel).join(', ')}`
            : next
              ? `Next: ${next}`
              : 'Add your available times — families can’t book you until you do'}{' '}
          <PIcon name="edit" size={13} />
        </Link>
      </div>
      <Toggle
        checked={a.isOnDuty}
        onChange={(v) => void setDutyStatus(v).catch((e: unknown) => toast(e instanceof Error ? e.message : 'Could not update your status.', 'danger'))}
        label="Taking visits"
      />
    </div>
  )
}

// ---------------------------------------------------------------- verified dashboard

function LiveDashboard() {
  const visits = useVisits()
  const current = currentVisit(visits.orders)
  const open = visits.orders.filter(isOpen)
  const completed = visits.orders.filter((o) => o.status === 'completed').length
  const others = open.filter((o) => o.id !== current?.id)

  return (
    <>
      {current && <ActiveVisitCard order={current} />}

      <div className="pn-stat-row">
        <div className="pn-stat is-coral">
          <div className="pn-stat-top">
            <strong>{open.length}</strong>
            <span>Open</span>
          </div>
          <span className="pn-stat-label">Assigned visits</span>
        </div>
        <div className="pn-stat is-primary">
          <div className="pn-stat-top">
            <strong>{completed}</strong>
            <span>Done</span>
          </div>
          <span className="pn-stat-label">Completed visits</span>
        </div>
      </div>

      <section className="pn-stack" aria-labelledby="pn-assigned">
        <PSectionTitle action={<Link to={PR.nurseSchedule}>View schedule</Link>}>
          <span id="pn-assigned">Assigned to you</span>
        </PSectionTitle>
        {others.length > 0 ? (
          <ul className="p-list">
            {others.slice(0, 3).map((o) => (
              <li key={o.id}>
                <AssignedCard order={o} />
              </li>
            ))}
          </ul>
        ) : current ? (
          <p className="p-muted pn-pad">No other visits assigned right now.</p>
        ) : (
          <PCard>
            <VisitsEmpty visits={visits} />
          </PCard>
        )}
      </section>
    </>
  )
}

function ActiveVisitCard({ order }: { order: PartnerOrder }) {
  const address = fullAddress(order)
  const destination = destinationOf(order)
  const pill =
    order.status === 'in_progress'
      ? 'VISIT IN PROGRESS'
      : order.status === 'arrived'
        ? 'ARRIVED AT LOCATION'
        : order.status === 'en_route'
          ? 'ON THE WAY'
          : 'NEXT ASSIGNED VISIT'
  return (
    <section className="pn-active" aria-label="Current visit">
      <div className="pn-active-top">
        <span className="pn-live-pill">
          <span aria-hidden="true" />
          {pill}
        </span>
        <span className="pn-ref">{order.code}</span>
      </div>
      <div className="pn-active-body">
        <span className="pn-circle">
          <PIcon name="pin" size={22} />
        </span>
        <div className="p-row-grow pn-ellipsis-col">
          <strong className="pn-title pn-lg">{patientLine(order)}</strong>
          <span className="pn-coral pn-small">{order.title}</span>
          <span className="p-muted pn-small">
            {order.is_instant ? 'Instant' : order.slot || 'Slot not set'} · {durationLabel(order.duration_minutes)}
          </span>
          <span className="p-muted pn-small">{order.locality || address}</span>
        </div>
      </div>
      <div className="pn-active-actions">
        <a className="p-btn p-btn-outline pn-btn-primary-text" href={directionsUrl(destination ?? address)} target="_blank" rel="noreferrer">
          <PIcon name="navigate" size={16} /> Maps
        </a>
        <a className="p-btn p-btn-outline" href={site.phoneHref} title="Families' numbers aren't shared — the ALLCURO care desk connects you">
          <PIcon name="phone" size={16} /> Care desk
        </a>
        <Link to={PR.nurseVisit(order.id)} className="p-btn p-btn-primary pn-grow2">
          <PIcon name="play" size={16} /> {order.status === 'in_progress' ? 'Visit report' : order.status === 'assigned' ? 'Open visit' : 'Continue'}
        </Link>
      </div>
    </section>
  )
}

// ---------------------------------------------------------------- setup hub

function SetupHub() {
  const session = usePartnerSession()
  const avail = availabilityStore.use()
  const identity = practitionerIdentity(session)
  const p = setupProgress(avail, session)
  const pct = Math.round((p.completed / p.total) * 100)
  const skills = effectiveSkills(avail, session)
  const [consentOpen, setConsentOpen] = useState(false)
  const [busy, setBusy] = useState(false)
  const consentId = useId()

  const submit = async () => {
    setBusy(true)
    try {
      await setPractitionerStatus('underReview')
      toast('Profile submitted. ALLCURO will review it and let you know.')
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Could not submit your profile. Please try again.', 'danger')
    }
    setBusy(false)
  }

  return (
    <PCard as="section" className="pn-hub">
      <div className="pn-hub-head">
        <PIcon name="clipboard" size={20} />
        <h2>Profile &amp; KYC Activation</h2>
        <span className="p-pill is-ok">
          {p.completed} of {p.total} Done ({pct}%)
        </span>
      </div>
      <ProgressBar value={pct} label="Profile setup progress" />
      <p className="p-muted pn-small">Add your bank details, then submit your profile for ALLCURO to review. Everything else is optional.</p>

      <ol className="pn-checks">
        <CheckTile
          n={1}
          to={PR.profile}
          title="Identity & Basic Profile"
          subtitle={
            identity
              ? `Aadhaar & ${identity.registrationLabel} ${identity.registrationNumber} added at sign-up`
              : 'Aadhaar & registration added at sign-up'
          }
          done={p.profileDone}
          status="Added"
        />
        <CheckTile
          n={2}
          to={PR.bankAccount}
          title="Bank Account & Payout Setup"
          subtitle="Payouts straight to your bank account"
          done={p.bankDone}
          status={p.bankDone ? 'Configured' : 'Add Bank Info'}
        />
        <CheckTile
          n={3}
          to={PR.nurseDocuments}
          title="Documents & Certificates"
          subtitle="Registration, degree & medical fitness / TB report"
          optional
          done={p.docsDone}
          status={p.docsDone ? 'Uploaded' : 'Add'}
        />
        <CheckTile
          n={4}
          to={PR.nurseAvailability}
          title={isFullTime(session) ? 'Skills & Specialisations' : 'Skills & Availability'}
          subtitle={skills.length ? `${skills.length} skills selected` : 'Your skills and free times'}
          optional
          done={p.skillsDone}
          status={p.skillsDone ? 'Configured' : 'Add'}
        />
        <CheckTile
          n={5}
          onClick={p.policeDone ? undefined : () => setConsentOpen(true)}
          title="Police Verification"
          subtitle="Background check using your verified Aadhaar"
          optional
          done={p.policeDone}
          status={p.policeDone ? 'Consented' : 'Add'}
        />
      </ol>

      <button type="button" className="p-btn p-btn-primary p-btn-block pn-accent-btn" disabled={!p.canSubmit || busy} onClick={submit}>
        {busy ? 'Submitting…' : 'Submit Profile for Admin Verification'}
      </button>
      {!p.canSubmit && <p className="p-muted pn-small pn-center">Add your bank account to submit.</p>}

      {consentOpen && (
        <Modal onClose={() => setConsentOpen(false)} labelledBy={consentId} className="pn-modal">
          <div className="pn-sos-head">
            <span className="pn-circle">
              <PIcon name="shield" size={20} />
            </span>
            <h2 id={consentId}>Police background check</h2>
          </div>
          <p className="pn-modal-text">
            I authorise ALLCURO to run an automated police background verification using my verified Aadhaar. The result is shared only with
            ALLCURO operations and is required before patient matching.
          </p>
          <div className="pn-modal-actions">
            <button type="button" className="p-btn p-btn-ghost pn-muted-btn" onClick={() => setConsentOpen(false)}>
              Cancel
            </button>
            <button
              type="button"
              className="p-btn p-btn-primary"
              onClick={() => {
                givePoliceConsent()
                setConsentOpen(false)
                toast('Consent recorded. Background check initiated.')
              }}
            >
              I consent
            </button>
          </div>
        </Modal>
      )}
    </PCard>
  )
}

function CheckTile({
  n,
  title,
  subtitle,
  done,
  status,
  to,
  onClick,
  optional = false,
}: {
  n: number
  title: string
  subtitle: string
  done: boolean
  status: string
  to?: string
  onClick?: () => void
  /** Not needed to submit: shown without the "to do" highlight. */
  optional?: boolean
}) {
  const inner = (
    <>
      <span className={`pn-check-num ${done ? 'is-done' : optional ? 'is-optional' : ''}`} aria-hidden="true">
        {done ? <PIcon name="check" size={14} /> : n}
      </span>
      <span className="p-row-grow pn-ellipsis-col">
        <strong className="pn-ellipsis">{title}</strong>
        <span className="pn-ellipsis">
          <RequirementTag required={!optional} />
          {subtitle}
        </span>
      </span>
      <span className={`p-pill ${done ? 'is-ok' : 'pn-pill-primary'}`}>{status}</span>
      {(to || onClick) && <PIcon name="chevron" size={16} />}
    </>
  )
  const cls = `pn-check ${done ? 'is-done' : ''}`
  const label = `Step ${n}: ${title} — ${done ? 'done' : 'pending'}`
  return (
    <li>
      {to ? (
        <Link to={to} className={cls} aria-label={label}>
          {inner}
        </Link>
      ) : onClick ? (
        <button type="button" className={cls} onClick={onClick} aria-label={label}>
          {inner}
        </button>
      ) : (
        <div className={cls} aria-label={label}>
          {inner}
        </div>
      )}
    </li>
  )
}

// ---------------------------------------------------------------- under review

function UnderReviewCard() {
  const session = usePartnerSession()
  const docs = nurseDocs(session)
  const isClinician = session.role === 'clinician'
  const docsUploaded = docs.filter((d) => d.isUploaded).length
  const consented = hasPoliceConsent(session)
  // Honest progress: only "submitted" is done. Everything else is ALLCURO's
  // review, which happens in the admin panel and isn't tracked step by step.
  const steps: { title: string; done: boolean; time: string }[] = [
    { title: 'Profile submitted for review', done: true, time: 'Submitted' },
    { title: 'Aadhaar & registration check', done: false, time: 'Awaiting ALLCURO review' },
    {
      title: 'Registration & documents review',
      done: false,
      time: docsUploaded ? `${docsUploaded} of ${docs.length} documents uploaded · awaiting review` : 'Documents still to upload',
    },
    { title: 'Police background verification', done: false, time: consented ? 'Consent given · awaiting check' : 'Consent not given yet' },
    { title: `Approval & ${isClinician ? 'visit' : 'shift'} matching`, done: false, time: 'Pending' },
  ]
  return (
    <PCard as="section" className="pn-hub">
      <div className="pn-hub-head">
        <PIcon name="shield" size={20} />
        <h2>Profile Under Verification</h2>
        <span className="p-pill is-warn">Under Review</span>
      </div>
      <p className="p-muted pn-small">
        ALLCURO is reviewing your details and documents. Once approved, families can find and book you, and requests will show up here.
      </p>
      <ul className="pn-audit">
        {steps.map((s) => {
          const icon: PIconName = s.done ? 'check' : 'clock'
          return (
            <li key={s.title} className={s.done ? 'is-done' : ''}>
              <span className="pn-audit-icon" aria-hidden="true">
                <PIcon name={icon} size={13} />
              </span>
              <span>
                <strong>{s.title}</strong>
                <small>{s.time}</small>
              </span>
            </li>
          )
        })}
      </ul>
      <div className="pn-simulate">
        <span className="p-muted pn-small">
          The ALLCURO team approves your profile from the admin panel. Families can find and book you as soon as it’s approved.
        </span>
        <Link to={PR.publicProfile} className="p-btn p-btn-outline p-btn-sm">
          Edit public profile
        </Link>
      </div>
    </PCard>
  )
}
