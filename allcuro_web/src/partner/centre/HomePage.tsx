import { Link } from '../../components/Link'
import { toast } from '../../lib/toast'
import { PR } from '../routes'
import { usePartnerSession } from '../session'
import { PBadge, PBody, PCard, PIcon, PSectionTitle, ToolTile, type PIconName } from '../ui'
import { useBusy } from './hooks'
import {
  bedCounts,
  setupProgress,
  submitCentreForReview,
  useCompliance,
  useAdmissions,
  useEquipment,
  useRooms,
  useStaff,
} from './state'
import './centre.css'

// Centre home (features/centre/presentation/home/centre_home_screen.dart).
// Three stages by verification status:
//   incomplete / onboarding → Facility Activation Setup hub
//   pendingReview / siteVisitScheduled → Application under review + site visit
//   verified → live dashboard (occupancy, stats, new placement requests)

const TOOLS: { to: string; icon: PIconName; label: string }[] = [
  { to: PR.centreRooms, icon: 'bed', label: 'Rooms & Beds' },
  { to: PR.centreEquipment, icon: 'box', label: 'Equipment' },
  { to: PR.centreStaff, icon: 'users', label: 'Care Staff' },
  { to: PR.bankAccount, icon: 'bank', label: 'Bank Payout' },
  { to: PR.centreCompliance, icon: 'shield', label: 'Compliance' },
  { to: PR.centreListing, icon: 'store', label: 'Listing' },
  { to: PR.centreRevenue, icon: 'wallet', label: 'Revenue' },
  { to: PR.centreReviews, icon: 'star', label: 'Reviews' },
  { to: PR.centrePromotions, icon: 'megaphone', label: 'Promotions' },
]

function greeting() {
  const h = new Date().getHours()
  return h < 12 ? 'Good morning,' : h < 17 ? 'Good afternoon,' : 'Good evening,'
}

export function CentreHomePage() {
  const s = usePartnerSession()
  const status = s.centreStatus
  const isVerified = status === 'verified'
  const isUnderReview = status === 'pendingReview' || status === 'siteVisitScheduled'

  return (
    <PBody>
      <div className="pc-greet">
        <div className="pc-greet-text">
          <span className="p-muted">{greeting()}</span>
          <h1>{s.name || 'Your centre'}</h1>
        </div>
        <Link to={PR.profile} className="p-btn p-btn-outline p-btn-sm pc-greet-profile">
          <PIcon name="user" size={16} /> Centre profile
        </Link>
      </div>

      <div className="pc-home-grid">
        <div className="pc-home-main">
          {(status === 'rejected' || status === 'suspended') && <AdminNote suspended={status === 'suspended'} note={s.adminNote} />}
          {!isVerified && !isUnderReview && <SetupHub />}
          {isUnderReview && <SiteVisitCard />}
          {isVerified && <LiveDashboard />}
        </div>

        <section className="pc-home-side" aria-labelledby="pc-tools-title">
          <PSectionTitle>
            <span id="pc-tools-title">{isVerified ? 'Facility Management & Tools' : 'Manage Facility Modules'}</span>
          </PSectionTitle>
          <div className="p-tools pc-tools">
            {TOOLS.map((t) => (
              <ToolTile key={t.label} to={t.to} icon={t.icon} label={t.label} />
            ))}
          </div>
        </section>
      </div>
    </PBody>
  )
}

// ---------------------------------------------------------------- rejected / suspended

/** The app's AdminNoteCard: "Changes requested" / "Suspended" with the admin's note. */
function AdminNote({ suspended, note }: { suspended: boolean; note: string }) {
  return (
    <PCard as="section" className="pc-review">
      <div className="pc-card-head">
        <span className="pc-head-icon">
          <PIcon name="shield" size={18} />
        </span>
        <h2>{suspended ? 'Profile suspended' : 'Changes requested'}</h2>
        <PBadge tone={suspended ? 'danger' : 'warn'}>{suspended ? 'Suspended' : 'Changes requested'}</PBadge>
      </div>
      <p className="p-muted pc-small">
        {suspended
          ? 'Your profile is hidden from families. Contact support.'
          : 'ALLCURO reviewed your profile and asked for a few changes. Fix them, then submit again.'}
      </p>
      {note.trim() && (
        <div className="p-note pa-warn-note" role="status">
          <span>
            <strong>Note from ALLCURO:</strong> {note.trim()}
          </span>
        </div>
      )}
      <div className="pc-review-links">
        <Link to={PR.publicProfile} className="p-btn p-btn-outline p-btn-sm">
          <PIcon name="user" size={16} /> Edit public profile
        </Link>
      </div>
    </PCard>
  )
}

// ---------------------------------------------------------------- stage 1: setup hub

function SetupHub() {
  const s = usePartnerSession()
  const rooms = useRooms()
  const staff = useStaff()
  const equipment = useEquipment()
  const docs = useCompliance()
  const p = setupProgress(s, rooms, staff, equipment, docs)
  const pct = Math.round(p.percentage * 100)
  const [busy, run] = useBusy()
  // Centres may resubmit after a rejection; a suspension is ALLCURO's to lift.
  const resubmit = s.centreStatus === 'rejected'
  const canSubmit = p.canSubmit && s.centreStatus !== 'suspended'

  const submit = () =>
    run('submit', async () => {
      try {
        await submitCentreForReview()
      } catch (e) {
        toast(e instanceof Error ? e.message : 'Could not submit. Please try again.', 'danger')
        return
      }
      toast('Application submitted. ALLCURO will review it and schedule a site visit.')
    })

  const steps: { n: number; title: string; subtitle: string; done: boolean; status: string; to: string }[] = [
    {
      n: 1,
      title: 'Entity & Facility Details',
      subtitle: 'Entity name, registration number & address',
      done: p.entityDone,
      status: 'Done',
      to: PR.profile,
    },
    {
      n: 2,
      title: 'Regulatory & KYC Compliance',
      subtitle: 'CEA license, Fire NOC & Bio-waste clearance',
      done: p.docsDone,
      status: p.docsDone ? 'Uploaded' : 'Upload Docs',
      to: PR.centreCompliance,
    },
    {
      n: 3,
      title: 'Bank Account & Payout Setup',
      subtitle: 'Bank account for your settlements',
      done: p.bankDone,
      status: p.bankDone ? 'Configured' : 'Add Bank Info',
      to: PR.bankAccount,
    },
    {
      n: 4,
      title: 'Rooms & Bed Inventory',
      subtitle: `${rooms.length} room(s) and bed capacity configured`,
      done: p.roomsDone,
      status: p.roomsDone ? `${rooms.length} Rooms` : 'Add Rooms',
      to: PR.centreRooms,
    },
    {
      n: 5,
      title: 'In-House Nursing & Care Staff',
      subtitle: `${staff.length} active duty staff in roster`,
      done: p.staffDone,
      status: p.staffDone ? `${staff.length} Staff` : 'Add Nurses',
      to: PR.centreStaff,
    },
    {
      n: 6,
      title: 'Medical Equipment & Rentals',
      subtitle: `${equipment.length} rental equipment items listed`,
      done: p.equipmentDone,
      status: p.equipmentDone ? `${equipment.length} Items` : 'Add Equipment',
      to: PR.centreEquipment,
    },
  ]

  return (
    <PCard as="section" className="pc-hub">
      <div className="pc-card-head">
        <span className="pc-head-icon">
          <PIcon name="clipboard" size={18} />
        </span>
        <h2>Facility Activation Setup</h2>
        <PBadge tone="ok">
          {p.completed} of 6 Done ({pct}%)
        </PBadge>
      </div>
      <div className="pc-progress" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={pct} aria-label="Setup progress">
        <span style={{ width: `${pct}%` }} />
      </div>
      <p className="p-muted pc-small">
        Complete mandatory statutory documents, bank details, and room/equipment inventory before sending for ALLCURO review &amp;
        on-site audit.
      </p>

      <ol className="pc-steps">
        {steps.map((st) => (
          <li key={st.n}>
            <Link to={st.to} className={`pc-step ${st.done ? 'is-done' : ''}`}>
              <span className="pc-step-dot" aria-hidden="true">
                {st.done ? <PIcon name="check" size={14} /> : st.n}
              </span>
              <span className="pc-step-text">
                <strong>{st.title}</strong>
                <span>{st.subtitle}</span>
              </span>
              <span className={`pc-step-status ${st.done ? 'is-done' : ''}`}>
                <span className="sr-only">{st.done ? 'Complete: ' : 'To do: '}</span>
                {st.status}
              </span>
              <PIcon name="chevron" size={16} />
            </Link>
          </li>
        ))}
      </ol>

      {!p.canSubmit && (
        <p className="p-muted pc-small">
          Compliance documents, bank account and at least one room are required before you can submit.
        </p>
      )}
      <button type="button" className="p-btn p-btn-primary p-btn-block pc-pill-btn" disabled={!canSubmit || !!busy} onClick={submit}>
        {busy ? 'Submitting…' : resubmit ? 'Resubmit for Review' : 'Submit for Review & Schedule Site Visit'}
      </button>
    </PCard>
  )
}

// ---------------------------------------------------------------- stage 2: under review

function SiteVisitCard() {
  const s = usePartnerSession()
  const docs = useCompliance()
  const rooms = useRooms()
  const visitBooked = s.centreStatus === 'siteVisitScheduled'
  const visitAt = s.siteVisitAt ? new Date(s.siteVisitAt) : null
  const visitLabel = visitAt
    ? visitAt.toLocaleString('en-IN', { weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })
    : null
  const uploaded = docs.filter((d) => d.isUploaded).length
  // Only what actually happened is ticked; the rest is ALLCURO's review.
  const audit = [
    { title: 'Application submitted', done: true, time: 'Submitted' },
    {
      title: 'Compliance documents',
      done: false,
      time: `${uploaded} of ${docs.length} uploaded · awaiting ALLCURO review`,
    },
    { title: 'Physical site audit & inspection', done: false, time: visitLabel ? `Scheduled for ${visitLabel}` : 'Not scheduled yet' },
    { title: 'Final approval & listing goes live', done: false, time: 'Pending' },
  ]
  return (
    <PCard as="section" className="pc-review">
      <div className="pc-card-head">
        <span className="pc-head-icon">
          <PIcon name="shield" size={18} />
        </span>
        <h2>Application Under Review</h2>
        <PBadge tone="warn">{visitBooked ? 'Site Visit Scheduled' : 'Pending Review'}</PBadge>
      </div>

      <div className="pc-visit">
        <div className="p-row">
          <PIcon name="calendar" size={16} />
          <strong>{visitLabel ? `Site visit: ${visitLabel}` : 'Site visit: not scheduled yet'}</strong>
        </div>
        <p>
          {visitLabel
            ? 'An ALLCURO officer will inspect bed count, fire clearances, biomedical waste protocols and room hygiene on site.'
            : `ALLCURO will contact you to schedule an on-site inspection of your ${rooms.length ? 'rooms, ' : ''}fire clearances, biomedical waste protocols and hygiene.`}
        </p>
      </div>

      <h3 className="pc-subhead">Verification Checklist</h3>
      <ol className="pc-audit">
        {audit.map((a) => (
          <li key={a.title} className={a.done ? 'is-done' : ''}>
            <span className="pc-audit-dot" aria-hidden="true">
              {a.done && <PIcon name="check" size={12} />}
            </span>
            <span>
              <strong>{a.title}</strong>
              <span className="sr-only">{a.done ? ' (done)' : ' (pending)'}</span>
              <small>{a.time}</small>
            </span>
          </li>
        ))}
      </ol>

      <div className="pc-review-links">
        <Link to={PR.centreCompliance} className="p-btn p-btn-outline p-btn-sm">
          <PIcon name="shield" size={16} /> Compliance docs
        </Link>
        <Link to={PR.centreRooms} className="p-btn p-btn-outline p-btn-sm">
          <PIcon name="bed" size={16} /> Rooms &amp; beds
        </Link>
        <Link to={PR.centreEquipment} className="p-btn p-btn-outline p-btn-sm">
          <PIcon name="box" size={16} /> Equipment
        </Link>
      </div>

      <div className="pc-demo">
        <span>Your centre goes live once the ALLCURO team approves it after the site visit.</span>
        <Link to={PR.publicProfile} className="p-btn p-btn-outline p-btn-sm pc-pill-btn">
          Edit public profile
        </Link>
      </div>
    </PCard>
  )
}

// ---------------------------------------------------------------- stage 3: live dashboard

function LiveDashboard() {
  const s = usePartnerSession()
  const rooms = useRooms()
  const req = useAdmissions(s.partnerIds.centre)
  const { total, occupied, vacant, occupancy } = bedCounts(rooms)
  const preview = req.pending.slice(0, 2)

  return (
    <>
      <Link
        to={PR.centreRooms}
        className="p-card pc-occupancy"
        aria-label={total ? `Bed occupancy ${occupied} of ${total} beds. Manage rooms and admissions` : 'No beds added yet. Add rooms'}
      >
        <div className="pc-occupancy-top">
          <strong>Bed occupancy</strong>
          <span>
            {occupied} / {total} beds
          </span>
        </div>
        <div className="pc-progress is-thick" aria-hidden="true">
          <span style={{ width: `${Math.round(occupancy * 100)}%` }} />
        </div>
        <span className="p-muted pc-small">
          {total ? <>{vacant} beds vacant · tap to manage rooms &amp; admissions</> : 'No beds added yet · tap to add your rooms'}
        </span>
      </Link>

      <div className="pc-statpair">
        <div className="pc-statcard is-warn">
          <strong>{req.pending.length}</strong>
          <span>Pending requests</span>
        </div>
        <div className="pc-statcard is-ok">
          <strong>{req.admittedThisMonth}</strong>
          <span>Admitted this month</span>
        </div>
      </div>

      <section className="pc-stack" aria-labelledby="pc-new-req">
        <PSectionTitle action={<Link to={PR.centreRequests}>See all</Link>}>
          <span id="pc-new-req">New placement requests</span>
        </PSectionTitle>
        {preview.length === 0 ? (
          <p className="p-muted">No placement requests yet. You’ll see them here once families start booking.</p>
        ) : (
          <ul className="p-list">
            {preview.map((r) => (
              <li key={r.id}>
                <Link to={PR.centreRequests} className="p-card pc-req-preview">
                  <span className="p-row-grow">
                    <strong>{r.careType}</strong>
                    <span className="p-muted">{r.familyContact}</span>
                  </span>
                  <PIcon name="chevron" size={18} />
                </Link>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  )
}
