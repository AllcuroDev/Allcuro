import { useEffect, useMemo, useState } from 'react'
import {
  AlertIcon,
  BoltIcon,
  BoxIcon,
  BuildingIcon,
  CheckIcon,
  ClockIcon,
  NavigateIcon,
  NurseIcon,
  PhoneIcon,
  PillIcon,
  ShieldIcon,
  StarIcon,
} from '../components/Icons'
import { Link } from '../components/Link'
import { TrackingMap } from '../components/TrackingMap'
import { WhatsappPrompt } from '../components/WhatsappUpdates'
import { Bill, PageHead, PageLoading, PartnerPhoto, Rating, Screen, Spinner, StepList, TextArea, type Step } from '../components/ui'
import { centreFormalities } from '../data/booking'
import { site } from '../data/site'
import { verifyCheckout } from '../lib/cashfree'
import { inr, timeAgo, useNow } from '../lib/format'
import { distanceMeters, geocode, mapsConfigured, type LatLng } from '../lib/googleMaps'
import { toast } from '../lib/toast'
import { CONDITIONS, formatReading, VITAL_INTERVALS, VITAL_PARAMS, type VisitReport, type VitalReading } from '../partner/nurse/visitReport'
import { navigate, useQuery } from '../router'
import { useAuth } from '../state/auth'
import { raiseSos, sosAvailable, sosStatusText, useSosAlert, type SosAlert } from '../state/sos'
import {
  hasReceipt,
  receiptPath,
  bookingsAvailable,
  isActive,
  NO_BACKEND,
  OTP_STATUSES,
  professionalLabel,
  rateOrder,
  rememberOrder,
  statusLabel,
  TRACKING_STATUSES,
  useOrder,
  useOrderEvents,
  useOrderOtp,
  useOrders,
  usePartner,
  usePartnerLocation,
  type Order,
  type OrderEvent,
  type OrderType,
  type PartnerInfo,
} from '../state/orders'
import { NotFound } from './CategoryPage'
import { SignInPrompt } from './AccountPages'

const TYPE_ICON: Record<OrderType, typeof NurseIcon> = { visit: NurseIcon, centre: BuildingIcon, equipment: BoxIcon, medicine: PillIcon }
const DETAIL_CTA: Record<OrderType, string> = {
  visit: 'Track visit & view OTP',
  centre: 'View admission details',
  equipment: 'Track delivery',
  medicine: 'Track order',
}

const capital = (s: string) => s.charAt(0).toUpperCase() + s.slice(1)

/** "10:42 AM" today, "3 Dec, 10:42 AM" otherwise. */
function when(iso: string | null) {
  if (!iso) return ''
  const d = new Date(iso)
  const time = d.toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' })
  return d.toDateString() === new Date().toDateString() ? time : `${d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short' })}, ${time}`
}

/** 2530 s → "42:10", 4000 s → "1:06:40". */
function clock(totalSeconds: number) {
  const s = Math.max(0, Math.floor(totalSeconds))
  const h = Math.floor(s / 3600)
  const m = Math.floor((s % 3600) / 60)
  const sec = String(s % 60).padStart(2, '0')
  return h ? `${h}:${String(m).padStart(2, '0')}:${sec}` : `${m}:${sec}`
}

function Unavailable({ title }: { title: string }) {
  return (
    <div className="container page page-narrow">
      <PageHead back="/" title={title} />
      <div className="empty">
        <p>{NO_BACKEND}</p>
        <div className="row-actions">
          <a className="btn btn-primary" href={site.phoneHref}>
            <PhoneIcon size={18} /> Call {site.phoneDisplay}
          </a>
        </div>
      </div>
    </div>
  )
}

// ---------------------------------------------------------------- list

/** Visits, centres, equipment & medicines in one list (the app's BookingsScreen). */
export function BookingsPage() {
  const { isLoggedIn } = useAuth()
  const { orders, status, error } = useOrders()
  const [tab, setTab] = useState<'active' | 'past'>('active')
  // Back from a Cashfree redirect (?order=<id>): open that booking.
  const returned = useQuery('order')
  useEffect(() => {
    if (returned) navigate(`/bookings/${returned}`, { replace: true })
  }, [returned])

  if (!bookingsAvailable) return <Unavailable title="My Bookings" />
  if (!isLoggedIn) {
    return (
      <div className="container page page-narrow">
        <PageHead back="/" title="My Bookings" subtitle="Home visits, centres, equipment & medicines" />
        <SignInPrompt reason="Sign in to see and track your bookings." />
      </div>
    )
  }

  // Checkouts that never reached Cashfree's "paid" aren't bookings yet.
  const shown = orders.filter((o) => o.status !== 'awaiting_payment')
  const list = shown.filter((o) => (tab === 'active' ? isActive(o) : !isActive(o)))

  return (
    <div className="container page page-narrow">
      <PageHead back="/" title="My Bookings" subtitle="Home visits, centres, equipment & medicines" />
      <WhatsappPrompt />
      <div className="seg" role="tablist" aria-label="Booking status">
        {(['active', 'past'] as const).map((t) => (
          <button key={t} type="button" role="tab" aria-selected={tab === t} onClick={() => setTab(t)}>
            {t === 'active' ? 'Active & upcoming' : 'Past'}
          </button>
        ))}
      </div>

      {status === 'loading' || status === 'idle' ? (
        <PageLoading />
      ) : status === 'error' ? (
        <div className="empty">
          <p>We couldn’t load your bookings. {error}</p>
          <div className="row-actions">
            <button type="button" className="btn btn-primary" onClick={() => window.location.reload()}>
              Try again
            </button>
          </div>
        </div>
      ) : list.length === 0 ? (
        <div className="empty">
          <p>{tab === 'active' ? 'No active bookings right now.' : 'No past bookings yet.'}</p>
          <div className="row-actions">
            <Link to="/services/nursing" className="btn btn-primary">
              <BoltIcon /> Book a nurse in 45 mins
            </Link>
            <Link to="/services/all" className="btn btn-outline">
              See all services
            </Link>
          </div>
        </div>
      ) : (
        <div className="stack">
          {list.map((o) => (
            <OrderCard key={o.id} order={o} />
          ))}
        </div>
      )}
    </div>
  )
}

function OrderCard({ order: o }: { order: Order }) {
  const partner = usePartner(o.type === 'visit' ? o.partner_id : null)
  const Icon = TYPE_ICON[o.type]
  const done = !isActive(o)
  return (
    <article className="booking-card">
      <div className="booking-card-head">
        <span className="booking-icon">
          <Icon />
        </span>
        <div>
          <h3>{o.title}</h3>
          <p>{o.slot || when(o.created_at)}</p>
        </div>
        <span className={`status-pill ${done ? 'is-muted' : ''}`}>{statusLabel(o, partner?.display_name)}</span>
      </div>
      <div className="booking-card-foot">
        <span className="muted small">{o.code}</span>
        <strong>{inr(o.amount)}</strong>
      </div>
      <Link to={`/bookings/${o.id}`} className={`btn ${done ? 'btn-outline' : 'btn-primary'} btn-block`}>
        {done ? 'View details' : DETAIL_CTA[o.type]}
      </Link>
    </article>
  )
}

// ---------------------------------------------------------------- detail

export function BookingDetailPage({ id }: { id: string }) {
  const { isLoggedIn } = useAuth()
  if (!bookingsAvailable) return <Unavailable title="Booking" />
  if (!isLoggedIn) {
    return (
      <div className="container page page-narrow">
        <PageHead back="/bookings" title="Booking" />
        <SignInPrompt reason="Sign in to view this booking." />
      </div>
    )
  }
  return <BookingDetail id={id} />
}

function BookingDetail({ id }: { id: string }) {
  const { order, notFound, error } = useOrder(id)
  if (order) {
    if (order.status === 'awaiting_payment') return <PaymentPending order={order} />
    return order.type === 'visit' ? <VisitTracker order={order} /> : <OrderTracker order={order} />
  }
  if (notFound) return <NotFound />
  if (error)
    return (
      <div className="container page page-narrow">
        <PageHead back="/bookings" title="Booking" />
        <p className="form-error">We couldn’t load this booking. {error}</p>
      </div>
    )
  return <PageLoading />
}

/** A checkout whose payment hasn't been confirmed: ask Cashfree once, then explain. */
function PaymentPending({ order: o }: { order: Order }) {
  const [checking, setChecking] = useState(true)
  useEffect(() => {
    let live = true
    verifyCheckout(o.id)
      .then(({ order }) => rememberOrder(order as unknown as Order))
      .catch(() => {})
      .finally(() => live && setChecking(false))
    return () => {
      live = false
    }
  }, [o.id])
  return (
    <div className="container page page-narrow">
      <PageHead back="/bookings" title={o.code} subtitle={o.title} />
      <div className="stack">
        {checking ? (
          <PageLoading />
        ) : (
          <section className="panel">
            <h2 className="panel-title">Payment not completed</h2>
            <p className="muted">
              We haven’t received the payment for this booking, so nothing was charged. If money was deducted, it updates
              here on its own within a few minutes — or call us on {site.phoneDisplay}.
            </p>
            <div className="row-actions">
              <Link to="/" className="btn btn-primary">
                Book again
              </Link>
              <a className="btn btn-outline" href={site.phoneHref}>
                <PhoneIcon size={18} /> Call support
              </a>
            </div>
          </section>
        )}
      </div>
    </div>
  )
}

function StoppedNote({ order: o }: { order: Order }) {
  if (o.status === 'cancelled')
    return (
      <p className="warn-note" role="status">
        <AlertIcon /> This booking was cancelled{o.cancel_reason ? `: ${o.cancel_reason}` : '.'} Any refund goes back to
        your original payment method.
      </p>
    )
  if (o.status === 'payment_failed')
    return (
      <p className="warn-note" role="status">
        <AlertIcon /> The payment didn’t go through, so this booking wasn’t placed. No money was taken.
      </p>
    )
  return null
}

// ---------------------------------------------------------------- home visit

const VISIT_FLOW = ['paid', 'assigned', 'en_route', 'arrived', 'in_progress', 'completed'] as const

/** Where the visit is: saved coordinates, else the geocoded address. */
function useDestination(o: Order, enabled: boolean) {
  const saved = useMemo(() => (o.lat != null && o.lng != null ? { lat: o.lat, lng: o.lng } : null), [o.lat, o.lng])
  const [geo, setGeo] = useState<{ address: string; at: LatLng | null } | null>(null)
  useEffect(() => {
    if (saved || !enabled || !mapsConfigured) return
    let live = true
    void geocode(o.address).then((at) => live && setGeo({ address: o.address, at }))
    return () => {
      live = false
    }
  }, [saved, enabled, o.address])
  return saved ?? (geo?.address === o.address ? geo.at : null)
}

function VisitTracker({ order: o }: { order: Order }) {
  const now = useNow(1000)
  const partner = usePartner(o.partner_id)
  const otp = useOrderOtp(o)
  const tracking = TRACKING_STATUSES.includes(o.status)
  const fix = usePartnerLocation(o.id, tracking)
  const home = useDestination(o, tracking)
  const [sos, setSos] = useState(false)
  const sosAlert = useSosAlert(o.id)
  const [rating, setRating] = useState(false)
  const pro = professionalLabel(o)
  const name = partner?.display_name ?? ''
  const first = name.split(' ')[0] || `Your ${pro}`

  const steps: (Step & { at: string | null })[] = [
    { title: 'Booking confirmed', subtitle: `Payment received · we’re matching a verified ${pro}`, at: o.paid_at },
    {
      title: name ? `${name} assigned` : `${capital(pro)} assigned`,
      subtitle: partner ? partner.qualification || partner.headline || `ALLCURO verified ${pro}` : `An ALLCURO verified ${pro}`,
      at: o.assigned_at,
    },
    { title: 'On the way', subtitle: 'Live location on the map', at: o.en_route_at },
    { title: 'Arrived', subtitle: 'Share your OTP to start the visit', at: o.arrived_at },
    {
      title: 'Visit in progress',
      subtitle: o.duration_minutes ? `${durationText(o.duration_minutes)} booked · timer starts with your OTP` : 'Timer starts with your OTP',
      at: o.started_at,
    },
    { title: 'Visit completed', subtitle: 'Visit report filed with ALLCURO', at: o.completed_at },
  ]
  const flowIndex = VISIT_FLOW.indexOf(o.status as (typeof VISIT_FLOW)[number])
  const current =
    o.status === 'completed' ? steps.length : flowIndex >= 0 ? flowIndex : steps.filter((s) => s.at).length
  const shownSteps = steps.map((s) => ({ title: s.title, subtitle: s.at ? `${s.subtitle} · ${when(s.at)}` : s.subtitle }))

  return (
    <div className="container page page-narrow">
      <PageHead
        back="/bookings"
        title={
          <>
            {o.code} <span className={`status-pill ${isActive(o) ? '' : 'is-muted'}`}>{statusLabel(o, name)}</span>
          </>
        }
        subtitle={o.title}
        aside={
          isActive(o) && (
            <button type="button" className="btn btn-danger btn-sm" onClick={() => setSos(true)}>
              <AlertIcon /> SOS
            </button>
          )
        }
      />

      <div className="stack">
        <StoppedNote order={o} />
        {sosAlert && <SosStatusNote alert={sosAlert} onOpen={() => setSos(true)} />}

        {o.status === 'paid' && (
          <p className="arrived-note" role="status">
            <ClockIcon />{' '}
            {o.is_instant
              ? `We’re assigning the nearest verified ${pro}. Their name and live location appear here as soon as they’re assigned.`
              : `Booked for ${o.slot}. We’ll assign a verified ${pro} before then — their name appears here.`}
          </p>
        )}
        {o.status === 'arrived' && (
          <p className="arrived-note" role="status">
            <ShieldIcon /> {first} has arrived — share your OTP to start the visit.
          </p>
        )}

        {(OTP_STATUSES.includes(o.status) || o.status === 'in_progress') && (
          <section className={`otp-card${o.status === 'in_progress' ? ' is-end' : ''}`}>
            <div className="otp-card-head">
              <span>
                <ShieldIcon size={16} /> {o.status === 'in_progress' ? 'VISIT END OTP' : 'VISIT START OTP'}
              </span>
              <span className="otp-badge">CONFIDENTIAL</span>
            </div>
            <strong className="otp-code" aria-label={otp ? `OTP ${otp.split('').join(' ')}` : 'Loading OTP'}>
              {otp ?? '····'}
            </strong>
            <p>
              {o.status === 'in_progress'
                ? `Share this code when the visit ends — your ${pro} needs it to close the visit.`
                : `Share to start: give this to your ${pro} when they arrive. Don’t share it on the phone — it starts the visit and its timer.`}
            </p>
          </section>
        )}

        {tracking && (
          <section className="map-card">
            <TrackingMap destination={home} address={o.address} partner={fix} partnerLabel={name || capital(pro)} />
            <div className="map-eta">
              <strong>{etaTitle(o, first, fix, home)}</strong>
              <span>
                {fix
                  ? `Live location · updated ${ago(now - Date.parse(fix.updated_at))}`
                  : `${first}’s live location appears once they start the trip`}
              </span>
            </div>
          </section>
        )}

        {o.status === 'in_progress' && <VisitTimer order={o} now={now} />}

        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">Visit status</h2>
            {tracking && <span className="live-sync">Live</span>}
          </div>
          <StepList steps={shownSteps} current={current} />
        </section>

        <PartnerCard order={o} partner={partner} />

        {o.status === 'completed' && (
          <section className="panel">
            <div className="panel-head">
              <h2 className="panel-title">Your rating</h2>
            </div>
            {o.rating ? (
              <>
                <p className="rating-stars" aria-label={`${o.rating} out of 5 stars`}>
                  {'★'.repeat(o.rating)}
                  <span className="muted">{'★'.repeat(5 - o.rating)}</span>
                </p>
                {o.review && <p className="muted">“{o.review}”</p>}
              </>
            ) : (
              <>
                <p className="muted">How was your visit{name ? ` with ${name}` : ''}?</p>
                <div className="row-actions">
                  <button type="button" className="btn btn-primary" onClick={() => setRating(true)}>
                    <StarIcon /> Rate your visit
                  </button>
                </div>
              </>
            )}
          </section>
        )}

        {o.status === 'completed' && o.report && <VisitReportView report={o.report} />}
        {o.status === 'in_progress' && (
          <section className="panel">
            <div className="panel-head">
              <h2 className="panel-title">Vital signs & visit report</h2>
              <span className="live-sync">Recording</span>
            </div>
            <p className="vitals-box">
              {first} is recording vitals and care notes. The full report appears here when the visit is complete.
            </p>
          </section>
        )}

        <PatientCard order={o} />
        <PaymentCard order={o} />

        <Link to="/bookings" className="btn btn-outline btn-lg btn-block">
          Back to My Bookings
        </Link>
      </div>

      {sos && <SosDialog order={o} alert={sosAlert} onClose={() => setSos(false)} />}
      {rating && <RatingDialog order={o} partnerName={name} onClose={() => setRating(false)} />}
    </div>
  )
}

const durationText = (mins: number) =>
  mins % 60 === 0 ? `${mins / 60} hr${mins === 60 ? '' : 's'}` : mins > 60 ? `${Math.floor(mins / 60)} hr ${mins % 60} min` : `${mins} min`

const ago = (ms: number) => {
  const s = Math.max(0, Math.round(ms / 1000))
  if (s < 10) return 'just now'
  if (s < 60) return `${s}s ago`
  return `${Math.round(s / 60)} min ago`
}

/** Straight-line distance → a rough ETA at city speeds. */
function etaTitle(o: Order, first: string, fix: LatLng | null, home: LatLng | null) {
  if (o.status === 'arrived') return `${first} has arrived`
  if (!fix) return o.status === 'en_route' ? `${first} is on the way` : `${first} is getting ready`
  if (!home) return `${first} is on the way`
  const m = distanceMeters(fix, home)
  if (m < 150) return `${first} is almost there`
  const km = m / 1000
  const mins = Math.max(2, Math.round((km / 22) * 60))
  return `About ${mins} min away · ${km < 10 ? km.toFixed(1) : Math.round(km)} km`
}

function VisitTimer({ order: o, now }: { order: Order; now: number }) {
  const end = o.ends_at ? Date.parse(o.ends_at) : NaN
  if (!Number.isFinite(end)) return null
  const left = (end - now) / 1000
  const over = left < 0
  return (
    <section className={`visit-timer ${over ? 'is-over' : ''}`} role="timer" aria-live="off">
      <span className="visit-timer-label">
        <ClockIcon size={16} /> {over ? 'Booked time is over' : 'Visit ends in'}
      </span>
      <strong className="visit-timer-clock">{over ? `+${clock(-left)}` : clock(left)}</strong>
      <span className="visit-timer-sub">
        Started {when(o.started_at)} · ends {when(o.ends_at)}
        {over && ' · overtime'}
      </span>
    </section>
  )
}

function PartnerCard({ order: o, partner }: { order: Order; partner: PartnerInfo | null }) {
  const pro = professionalLabel(o)
  if (!o.partner_id || o.status === 'payment_failed') {
    if (!isActive(o)) return null
    return (
      <section className="panel">
        <div className="provider-row">
          <span className="booking-icon">
            <NurseIcon />
          </span>
          <div>
            <strong>Your {pro} will appear here</strong>
            <span>Every ALLCURO professional is ID, licence and police verified.</span>
          </div>
        </div>
        <div className="row-actions">
          <a className="btn btn-outline" href={site.phoneHref}>
            <PhoneIcon size={18} /> Call ALLCURO support
          </a>
        </div>
      </section>
    )
  }
  const name = partner?.display_name ?? `Your ${pro}`
  const detail = [partner?.qualification || partner?.headline, partner?.experience_years ? `${partner.experience_years} yrs exp` : '']
    .filter(Boolean)
    .join(' · ')
  return (
    <section className="panel">
      <div className="provider-row">
        <PartnerPhoto src={partner?.photo_url ?? ''} name={name} className="provider-photo" size={52} />
        <div>
          <strong>
            {name} <ShieldIcon size={16} />
          </strong>
          {detail && <span>{detail}</span>}
          {partner && <Rating value={partner.rating == null ? null : Number(partner.rating)} count={partner.review_count} />}
        </div>
      </div>
      {isActive(o) && (
        <div className="row-actions">
          <a className="btn btn-primary" href={site.phoneHref}>
            <PhoneIcon size={18} /> Call ALLCURO support
          </a>
        </div>
      )}
      {isActive(o) && <p className="muted small">Our care desk connects you with your {pro} and stays on the line if you need help.</p>}
    </section>
  )
}

/** The partner's vital signs & visit report, read-only. */
function VisitReportView({ report }: { report: Partial<VisitReport> }) {
  // Older visits may also have mid-visit readings; new ones are taken at arrival and departure only.
  const vitals = report.vitals as Record<string, VitalReading> | undefined
  const [arrival, departure] = VITAL_INTERVALS
  const intervals = [arrival, { key: 'mid', short: 'Mid-visit' }, departure].filter(
    (i) => vitals?.[i.key] && VITAL_PARAMS.some((p) => (vitals[i.key][p.key] ?? '').trim() !== ''),
  )
  const services = report.services ?? []
  const conditions = report.conditions ?? []
  const signed = (at: number | null | undefined) => (at ? when(new Date(at).toISOString()) : '')
  return (
    <section className="panel report-panel">
      <div className="panel-head">
        <h2 className="panel-title">Vital signs & visit report</h2>
        <span className="live-sync">Filed</span>
      </div>

      {intervals.length > 0 && vitals && (
        <div className="report-table-wrap">
          <table className="report-table">
            <thead>
              <tr>
                <th scope="col">Vital</th>
                {intervals.map((i) => (
                  <th key={i.key} scope="col">
                    {i.short}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {VITAL_PARAMS.map((p) => (
                <tr key={p.key}>
                  <th scope="row">
                    {p.label}
                    <small>{p.unit}</small>
                  </th>
                  {intervals.map((i) => (
                    <td key={i.key}>{formatReading(p.key, vitals[i.key])}</td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {services.length > 0 && (
        <>
          <h3 className="report-sub">Services rendered</h3>
          <ul className="list-yes">
            {services.map((s) => (
              <li key={s}>
                <CheckIcon size={16} /> <span>{s}</span>
              </li>
            ))}
          </ul>
        </>
      )}

      {conditions.length > 0 && (
        <>
          <h3 className="report-sub">Patient condition</h3>
          <div className="tag-row">
            {conditions.map((c) => (
              <span key={c} className={`tag ${CONDITIONS.find((x) => x.label === c)?.alert ? 'tag-alert' : ''}`}>
                {c}
              </span>
            ))}
          </div>
        </>
      )}

      {report.notes?.trim() && (
        <>
          <h3 className="report-sub">Notes</h3>
          <p className="report-notes">{report.notes}</p>
        </>
      )}

      <dl className="info-list report-signatures">
        {report.partnerSignature && (
          <div>
            <dt>Attending professional</dt>
            <dd>
              {report.partnerSignature}
              {signed(report.partnerSignedAt) && <small> · {signed(report.partnerSignedAt)}</small>}
            </dd>
          </div>
        )}
        {report.patientSignature && (
          <div>
            <dt>Patient / caregiver</dt>
            <dd>
              {report.patientSignature}
              {signed(report.patientSignedAt) && <small> · {signed(report.patientSignedAt)}</small>}
            </dd>
          </div>
        )}
      </dl>
    </section>
  )
}

// ---------------------------------------------------------------- centre / equipment / medicine

const STAGES: Record<Exclude<OrderType, 'visit'>, { status: string; title: string; subtitle: (o: Order) => string }[]> = {
  centre: [
    { status: 'paid', title: 'Booking received', subtitle: () => 'Payment received · room reserved, deposit in escrow' },
    { status: 'confirmed', title: 'Admission confirmed', subtitle: () => 'The centre has confirmed your room' },
    { status: 'in_progress', title: 'Admitted', subtitle: () => 'Checked in at the centre' },
    { status: 'completed', title: 'Discharged', subtitle: () => 'Stay completed' },
  ],
  equipment: [
    { status: 'paid', title: 'Order received', subtitle: () => 'Payment received · equipment reserved' },
    { status: 'confirmed', title: 'Confirmed & sanitised', subtitle: () => 'Hospital-grade cleaning and function test' },
    { status: 'in_progress', title: 'Delivered · Active rental', subtitle: (o) => (o.slot ? `Delivery ${o.slot}` : 'Set up at home with a short demo') },
    { status: 'completed', title: 'Returned', subtitle: () => 'Rental closed · deposit refund started' },
  ],
  medicine: [
    { status: 'paid', title: 'Order placed', subtitle: () => 'Payment received · sent to a licensed pharmacy' },
    { status: 'confirmed', title: 'Pharmacist verified', subtitle: () => 'Medicines and any prescription checked' },
    { status: 'in_progress', title: 'Out for delivery', subtitle: (o) => o.slot || 'Our delivery partner is on the way' },
    { status: 'completed', title: 'Delivered', subtitle: () => 'Handed over at your address' },
  ],
}

const firstEvent = (events: OrderEvent[], status: string) => events.find((e) => e.status === status)?.created_at ?? null

function OrderTracker({ order: o }: { order: Order }) {
  const type = o.type as Exclude<OrderType, 'visit'>
  const events = useOrderEvents(o)
  const stages = STAGES[type]
  const at = (status: string) =>
    status === 'paid' ? o.paid_at : status === 'completed' ? (o.completed_at ?? firstEvent(events, status)) : firstEvent(events, status)
  const steps: Step[] = stages.map((s) => {
    const t = at(s.status)
    const sub = s.subtitle(o)
    return { title: s.title, subtitle: t ? `${sub} · ${when(t)}` : sub }
  })
  const idx = stages.findIndex((s) => s.status === o.status)
  const current = o.status === 'completed' ? steps.length : idx >= 0 ? idx : stages.filter((s) => at(s.status)).length

  return (
    <div className="container page page-narrow">
      <PageHead
        back="/bookings"
        title={
          <>
            {o.code} <span className={`status-pill ${isActive(o) ? '' : 'is-muted'}`}>{statusLabel(o)}</span>
          </>
        }
        subtitle={o.title}
      />
      <div className="stack">
        <StoppedNote order={o} />
        {type === 'centre' && <CentreResponseNote order={o} />}

        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">{type === 'centre' ? 'Admission status' : type === 'equipment' ? 'Delivery status' : 'Order status'}</h2>
            {isActive(o) && <span className="live-sync">Live</span>}
          </div>
          <StepList steps={steps} current={current} />
        </section>

        {type === 'centre' && <CentreDetails order={o} />}
        {type === 'equipment' && <EquipmentDetails order={o} />}
        {type === 'medicine' && <MedicineDetails order={o} />}

        <PatientCard order={o} />
        <PaymentCard order={o} />

        <Link to="/bookings" className="btn btn-outline btn-lg btn-block">
          Back to My Bookings
        </Link>
      </div>
    </div>
  )
}

/** The centre's waitlist / decline answer on a paid admission (same text as the app's status banner). */
function CentreResponseNote({ order: o }: { order: Order }) {
  if (o.status !== 'paid') return null
  const note = (o.centre_response_note ?? '').trim()
  if (o.centre_response === 'waitlisted')
    return (
      <p className="warn-note" role="status">
        <AlertIcon /> The centre has put you on its waitlist{note ? `: ${note}` : '.'} Our care desk will call you as soon as a bed is
        free.
      </p>
    )
  if (o.centre_response === 'declined')
    return (
      <p className="warn-note" role="status">
        <AlertIcon /> The centre couldn’t take this admission{note ? `: ${note}` : '.'} Our care desk will call you to arrange another
        centre or a full refund.
      </p>
    )
  return null
}

function CentreDetails({ order: o }: { order: Order }) {
  const name = (o.item.centreName as string) || o.title
  const maps = `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(o.address)}`
  return (
    <>
      <section className="panel">
        <div className="provider-row">
          <span className="booking-icon">
            <BuildingIcon />
          </span>
          <div>
            <strong>{name}</strong>
            {o.item.roomType && (
              <span className="accent">
                {o.item.roomType as string}
                {o.item.days ? ` · ${o.item.days as number} days` : ''}
              </span>
            )}
            <span>{o.address}</span>
            {o.slot && <span>{o.slot}</span>}
          </div>
        </div>
        <div className="row-actions">
          <a className="btn btn-outline" href={maps} target="_blank" rel="noreferrer">
            <NavigateIcon /> Google Maps
          </a>
          <a className="btn btn-primary" href={site.phoneHref}>
            <PhoneIcon size={18} /> Call ALLCURO
          </a>
        </div>
      </section>
      {isActive(o) && (
        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">Bring these to the centre desk</h2>
          </div>
          <ul className="list-yes">
            <li>
              <ShieldIcon size={16} /> <span>Your booking code {o.code}</span>
            </li>
            {centreFormalities
              .filter((f) => !f.includes('OTP'))
              .map((f) => (
                <li key={f}>
                  <ShieldIcon size={16} /> <span>{f}</span>
                </li>
              ))}
          </ul>
        </section>
      )}
    </>
  )
}

function EquipmentDetails({ order: o }: { order: Order }) {
  return (
    <section className="panel">
      <h2 className="panel-title">Rental</h2>
      <dl className="info-list">
        <div>
          <dt>Equipment</dt>
          <dd>{o.title}</dd>
        </div>
        {o.item.planLabel && (
          <div>
            <dt>Plan</dt>
            <dd>{o.item.planLabel as string}</dd>
          </div>
        )}
        {o.slot && (
          <div>
            <dt>Delivery</dt>
            <dd>{o.slot}</dd>
          </div>
        )}
        {typeof o.item.deposit === 'number' && o.item.deposit > 0 && (
          <div>
            <dt>Refundable deposit</dt>
            <dd>{inr(o.item.deposit)}</dd>
          </div>
        )}
        <div>
          <dt>Delivery address</dt>
          <dd>{o.address}</dd>
        </div>
      </dl>
      <div className="row-actions">
        <a className="btn btn-primary" href={site.phoneHref}>
          <PhoneIcon size={18} /> Call equipment desk
        </a>
      </div>
    </section>
  )
}

interface MedicineLine {
  id: string
  name: string
  pack: string
  qty: number
  price: number
}

function MedicineDetails({ order: o }: { order: Order }) {
  const items = (Array.isArray(o.item.items) ? o.item.items : []) as MedicineLine[]
  return (
    <>
      <section className="panel">
        <div className="panel-head">
          <h2 className="panel-title">Medicines ({items.length})</h2>
        </div>
        <ul className="order-items">
          {items.map((it) => (
            <li key={it.id}>
              <span>
                <strong>{it.name}</strong>
                <small>
                  {it.pack} · {inr(it.price)} × {it.qty}
                </small>
              </span>
              <strong>{inr(it.price * it.qty)}</strong>
            </li>
          ))}
        </ul>
        {o.item.prescriptionName && (
          <p className="trust-note">
            <ShieldIcon size={20} /> Prescription sent: {o.item.prescriptionName as string}
          </p>
        )}
      </section>
      <section className="panel">
        <h2 className="panel-title">Delivery address</h2>
        <p>{o.address}</p>
        <div className="row-actions">
          <a className="btn btn-primary" href={site.phoneHref}>
            <PhoneIcon size={18} /> Call pharmacy desk
          </a>
        </div>
      </section>
    </>
  )
}

// ---------------------------------------------------------------- shared

function PatientCard({ order: o }: { order: Order }) {
  const p = o.patient ?? {}
  if (!p.name) return null
  const facts = [p.age != null && p.age !== 0 ? `${p.age}y` : '', p.gender].filter(Boolean).join(', ')
  return (
    <section className="panel">
      <h2 className="panel-title">{o.type === 'visit' ? 'Patient & visit address' : 'Patient'}</h2>
      <p>
        <strong>
          {p.name}
          {facts && ` (${facts})`}
        </strong>
      </p>
      {p.notes && <p className="accent">{p.notes}</p>}
      {o.type === 'visit' && <p className="muted">{o.address}</p>}
    </section>
  )
}

function PaymentCard({ order: o }: { order: Order }) {
  const lines = Array.isArray(o.lines) && o.lines.length ? o.lines : [{ label: o.title, amount: Number(o.amount) }]
  const paid = o.payment_status === 'paid' || o.payment_status === 'refunded'
  return (
    <section className="panel">
      <div className="panel-head">
        <h2 className="panel-title">Payment</h2>
        <span className={`status-pill ${paid ? '' : 'is-warm'}`}>
          {o.payment_status === 'refunded' ? 'Refunded' : paid ? 'Paid' : o.payment_status === 'failed' ? 'Failed' : 'Pending'}
        </span>
      </div>
      <Bill lines={lines.map((l) => ({ label: l.label, amount: Number(l.amount) }))} totalLabel={paid ? 'Total paid' : 'Total'} />
      {o.paid_at && (
        <p className="muted small">
          {[o.payment_method && `Cashfree · ${o.payment_method.replace(/_/g, ' ')}`, `Booking ${o.code}`, when(o.paid_at)]
            .filter(Boolean)
            .join(' · ')}
        </p>
      )}
      {hasReceipt(o) && (
        <div className="row-actions">
          <Link to={receiptPath(o.id)} className="btn btn-outline btn-sm">
            View / download receipt
          </Link>
        </div>
      )}
    </section>
  )
}

const sosStatusTone = (a: SosAlert) => (a.status === 'open' ? '' : `is-${a.status}`)

/** The customer's SOS for this visit and where the care desk is with it (updates live). */
function SosStatusNote({ alert: a, onOpen }: { alert: SosAlert; onOpen?: () => void }) {
  const now = useNow(30_000)
  const at = a.resolved_at ?? a.acknowledged_at ?? a.created_at
  return (
    <div className={`sos-status ${sosStatusTone(a)}`} role="status" aria-live="polite">
      {a.status === 'resolved' ? <CheckIcon /> : <AlertIcon size={18} />}
      <div>
        <strong>SOS · {sosStatusText[a.status]}</strong>
        <small>
          {a.status === 'resolved' && a.resolution_note
            ? a.resolution_note
            : a.status === 'acknowledged'
              ? 'A supervisor has seen your alert and is responding. Keep your phone close.'
              : a.status === 'open'
                ? 'A supervisor will call you shortly. In a life-threatening emergency, call 112.'
                : 'This alert is closed.'}{' '}
          · {timeAgo(at, now)}
        </small>
        {onOpen && a.status !== 'resolved' && (
          <button type="button" className="notif-link sos-status-action" onClick={onOpen}>
            Call for help
          </button>
        )}
      </div>
    </div>
  )
}

function SosDialog({ order, alert: existing, onClose }: { order: Order; alert: SosAlert | null; onClose: () => void }) {
  const [note, setNote] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [sent, setSent] = useState<{ located: boolean } | null>(null)
  // An alert still being handled is shown instead of raising another one.
  const active = existing && existing.status !== 'resolved' ? existing : null
  const showAlert = sent || active ? existing : null

  const send = async () => {
    setBusy(true)
    setError('')
    try {
      const { located } = await raiseSos(order.id, note)
      setSent({ located })
      toast('🚨 SOS sent to the ALLCURO care desk')
    } catch (e) {
      setError(e instanceof Error ? e.message : 'We couldn’t send the alert. Please call the care desk.')
    } finally {
      setBusy(false)
    }
  }

  return (
    <Screen title={sent || active ? 'SOS alert sent' : 'Emergency help'} subtitle={order.code} onClose={onClose} closable={!busy}>

      {sent || active ? (
        <>
          <p className="login-sub">
            The ALLCURO 24×7 clinical supervisor has your alert for {order.code}
            {sent?.located ? ' with your current location' : ''} and will call you right away.
          </p>
          {showAlert && <SosStatusNote alert={showAlert} />}
        </>
      ) : (
        <>
          <p className="login-sub">
            Alert the ALLCURO 24×7 clinical supervisor about this visit — we’ll share your location if you’ve allowed
            it. In a life-threatening emergency, call 112 first.
          </p>
          {sosAvailable && (
            <TextArea
              label="What’s happening? (optional)"
              placeholder="e.g. Patient is breathless"
              value={note}
              maxLength={500}
              onChange={(e) => setNote(e.target.value)}
            />
          )}
          {error && (
            <p className="form-error" role="alert">
              {error}
            </p>
          )}
        </>
      )}

      <div className="sos-actions">
        {sosAvailable && !sent && !active && (
          <button type="button" className="btn btn-danger btn-lg" onClick={() => void send()} disabled={busy}>
            {busy ? <Spinner /> : <AlertIcon size={18} />} {busy ? 'Sending alert…' : 'Send SOS alert'}
          </button>
        )}
        <a className="btn btn-danger btn-lg" href="tel:112">
          <PhoneIcon size={18} /> Call 112 (Emergency)
        </a>
        <a className="btn btn-outline btn-lg" href={site.phoneHref}>
          <PhoneIcon size={18} /> Call ALLCURO care desk ({site.phoneDisplay})
        </a>
        {(sent || active) && (
          <button type="button" className="btn btn-outline" onClick={onClose}>
            Close
          </button>
        )}
      </div>
    </Screen>
  )
}

function RatingDialog({ order, partnerName, onClose }: { order: Order; partnerName: string; onClose: () => void }) {
  const [stars, setStars] = useState(order.rating ?? 5)
  const [review, setReview] = useState(order.review ?? '')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const submit = async () => {
    setBusy(true)
    setError('')
    try {
      await rateOrder(order.id, stars, review.trim())
      toast('Thank you! Your rating was submitted.')
      onClose()
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not submit your rating.')
      setBusy(false)
    }
  }
  return (
    <Screen title="Rate your visit" onClose={onClose} closable={!busy}>
      <p className="login-sub">How was your visit{partnerName ? ` with ${partnerName}` : ''}?</p>
      <div className="star-picker" role="radiogroup" aria-label="Rating">
        {[1, 2, 3, 4, 5].map((n) => (
          <button
            key={n}
            type="button"
            role="radio"
            aria-checked={n === stars}
            aria-label={`${n} star${n > 1 ? 's' : ''}`}
            className={n <= stars ? 'is-on' : ''}
            onClick={() => setStars(n)}
          >
            <StarIcon size={34} />
          </button>
        ))}
      </div>
      <label className="field">
        <span className="field-label">Write a review (optional)</span>
        <textarea
          className="input"
          rows={3}
          maxLength={1000}
          placeholder="e.g. Very gentle with wound dressing, punctual and caring."
          value={review}
          onChange={(e) => setReview(e.target.value)}
        />
      </label>
      {error && <p className="form-error">{error}</p>}
      <button type="button" className="btn btn-primary btn-lg btn-block" onClick={() => void submit()} disabled={busy}>
        {busy ? 'Submitting…' : 'Submit rating'}
      </button>
    </Screen>
  )
}
