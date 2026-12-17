import { useCallback, useEffect, useId, useRef, useState, type ReactNode } from 'react'
import { Modal } from '../../components/ui'
import { TrackingMap } from '../../components/TrackingMap'
import { initials, useNow } from '../../lib/format'
import { directionsUrl, distanceMeters, type LatLng } from '../../lib/googleMaps'
import { toast } from '../../lib/toast'
import { PR } from '../routes'
import { Link } from '../../components/Link'
import { EmptyState, PBody, PCard, PIcon, PPageHead } from '../ui'
import { usePartnerSession } from '../session'
import { ProgressBar, SosButton } from './parts'
import { formatDuration, formatTimer } from './state'
import { site } from '../../data/site'
import {
  KIND_LABEL,
  STATUS_LABEL,
  completeVisit,
  currentVisit,
  destinationOf,
  durationLabel,
  fetchVisit,
  fullAddress,
  patientLine,
  patientOf,
  reportFrom,
  saveReport,
  sendLocation,
  startVisit,
  statusTone,
  tripUpdate,
  useVisits,
  type PartnerOrder,
  type VisitsState,
} from './orders'
import {
  ACKNOWLEDGMENT,
  CONDITIONS,
  PULSE_RHYTHMS,
  SERVICES_RENDERED,
  SUGAR_CONTEXTS,
  VITAL_INTERVALS,
  VITAL_PARAMS,
  formatReading,
  readingCoreComplete,
  readingValid,
  reportMissing,
  vitalError,
  type PulseRhythm,
  type SugarContext,
  type TempUnit,
  type VisitReport,
  type VitalInterval,
  type VitalReading,
} from './visitReport'

// A home visit the admin assigned to this partner (public.orders) —
// requests/nurse_visit_execution_screen.dart: trip (start travel → live GPS on
// a map → arrived), the patient's start OTP (starts the booked-time countdown),
// the vital signs & visit report (autosaved to the order), and completion —
// which needs the report and either the booked time to be over or a reason
// for finishing early. Every step goes through the partner RPCs in orders.ts.

const ms = (iso: string | null) => (iso ? new Date(iso).getTime() : null)
const formatDate = (t: number) => new Date(t).toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric' })
const formatTime = (t: number) => new Date(t).toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' })

/** /partner/nurse/visit-execution — whichever visit is under way, else the next assigned one. */
export function NurseVisitExecutionPage() {
  const visits = useVisits()
  const order = currentVisit(visits.orders)
  return order ? <VisitScreen key={order.id} order={order} /> : <NoVisit visits={visits} />
}

/** /partner/nurse/visit/:id — one assigned visit (also opened from Schedule and Requests). */
export function NurseVisitPage({ id }: { id: string }) {
  const visits = useVisits()
  const order = visits.orders.find((o) => o.id === id) ?? null
  const [lookedUp, setLookedUp] = useState(false)

  useEffect(() => {
    if (visits.phase !== 'ready' || order) return
    let live = true
    void fetchVisit(id).finally(() => live && setLookedUp(true))
    return () => {
      live = false
    }
  }, [visits.phase, order, id])

  if (order) return <VisitScreen key={order.id} order={order} />
  const searching = visits.phase === 'loading' || visits.phase === 'idle' || (visits.phase === 'ready' && !lookedUp)
  return <NoVisit visits={visits} missing={!searching} searching={searching} />
}

function NoVisit({ visits, missing = false, searching = false }: { visits: VisitsState; missing?: boolean; searching?: boolean }) {
  const content =
    visits.phase === 'offline'
      ? { title: 'Visits aren’t connected', text: 'This build isn’t connected to ALLCURO bookings, so there are no visits to show.' }
      : searching || visits.phase === 'loading'
        ? { title: 'Loading your visits…', text: undefined }
        : visits.phase === 'error'
          ? { title: 'Couldn’t load your visits', text: visits.error ?? 'Check your connection and try again.' }
          : missing
            ? { title: 'Visit not found', text: 'This visit isn’t assigned to you any more, or the link is wrong.' }
            : { title: 'No active visit', text: 'When ALLCURO assigns you a visit, your trip, OTP check-in and visit report will be here.' }
  return (
    <>
      <PPageHead back={PR.nurseHome} title="Visit" />
      <PBody narrow>
        <PCard>
          <EmptyState
            icon="pin"
            title={content.title}
            text={content.text}
            action={
              <Link to={PR.nurseSchedule} className="p-btn p-btn-outline p-btn-sm">
                Open schedule
              </Link>
            }
          />
        </PCard>
      </PBody>
    </>
  )
}

// ---------------------------------------------------------------- the visit

function VisitScreen({ order }: { order: PartnerOrder }) {
  const tracked = order.status === 'en_route' || order.status === 'arrived' || order.status === 'in_progress'
  const geo = useLiveLocation(order.id, tracked)
  const draft = useReportDraft(order)
  const reportOpen = order.status === 'in_progress' || order.status === 'completed'

  return (
    <>
      <PPageHead
        back={PR.nurseHome}
        title={
          <span className="pn-visit-title">
            {order.code}
            <span className={`pn-status ${statusTone(order.status)}`}>{STATUS_LABEL[order.status].toUpperCase()}</span>
          </span>
        }
        subtitle={order.title}
        aside={
          <SosButton text="Sends an emergency alert for this visit to ALLCURO’s 24x7 clinical desk with your location." orderId={order.id} />
        }
      />
      <PBody>
        {order.status === 'cancelled' && (
          <PCard as="section" className="pn-report-locked">
            <PIcon name="close" size={18} />
            <p>
              <strong>This visit was cancelled</strong>
              <span className="p-muted pn-small">ALLCURO cancelled this booking. You don’t need to go.</span>
            </p>
          </PCard>
        )}
        <div className="pn-visit-grid">
          <div className="pn-col">
            <PatientCard order={order} />
            {order.status !== 'cancelled' && <TripCard order={order} geo={geo} />}
          </div>
          <div className="pn-col">
            <TimerCard order={order} />
            <ReportHeaderCard order={order} />
          </div>
        </div>
        {reportOpen ? (
          <VisitReportForm
            report={draft.report}
            readOnly={order.status !== 'in_progress'}
            edit={draft.edit}
            save={draft.save}
            footer={<CompletionFooter order={order} report={draft.report} save={draft.save} onComplete={draft.complete} />}
          />
        ) : order.status !== 'cancelled' ? (
          <PCard as="section" className="pn-report-locked">
            <PIcon name="shield" size={18} />
            <p>
              <strong>Vital signs &amp; visit report</strong>
              <span className="p-muted pn-small">Unlocks once you enter the patient&apos;s OTP to start the visit.</span>
            </p>
          </PCard>
        ) : null}
      </PBody>
    </>
  )
}

function PatientCard({ order }: { order: PartnerOrder }) {
  const p = patientOf(order)
  const address = fullAddress(order)
  const destination = destinationOf(order)
  return (
    <PCard as="section" className="pn-stack">
      <div className="pn-active-body">
        <span className="pn-avatar-md" aria-hidden="true">
          {initials(p.name)}
        </span>
        <div className="p-row-grow pn-ellipsis-col">
          <strong className="pn-title pn-lg">{patientLine(order)}</strong>
          <span className="pn-coral pn-small">
            {order.title}
            {order.visit_kind && KIND_LABEL[order.visit_kind] ? ` · ${KIND_LABEL[order.visit_kind]}` : ''}
          </span>
          <span className="p-muted pn-small">{address || 'No address on the booking'}</span>
          <span className="p-muted pn-small">
            {order.is_instant ? 'Instant visit' : order.slot || 'Slot not set'} · {durationLabel(order.duration_minutes)}
          </span>
          {order.contact_name && <span className="p-muted pn-small">Booked by: {order.contact_name}</span>}
        </div>
      </div>
      {p.notes && (
        <div className="pn-instructions">
          <h3 className="pn-overline">Notes from the family</h3>
          <p className="pn-small pn-m0 pn-prewrap">{p.notes}</p>
        </div>
      )}
      <hr className="pn-hr" />
      <div className="pn-btn-pair">
        <a
          className="p-btn p-btn-outline pn-btn-primary-text pn-border-primary"
          href={directionsUrl(destination ?? address)}
          target="_blank"
          rel="noreferrer"
          aria-disabled={!destination && !address}
        >
          <PIcon name="navigate" size={16} /> Directions
        </a>
        <a className="p-btn p-btn-primary" href={site.phoneHref} title="Families' numbers aren't shared — the ALLCURO care desk connects you">
          <PIcon name="phone" size={16} /> Call ALLCURO care desk
        </a>
      </div>
    </PCard>
  )
}

// ---------------------------------------------------------------- trip & live location

type GeoStatus = 'off' | 'starting' | 'on' | 'denied' | 'unavailable' | 'unsupported'

interface Geo {
  status: GeoStatus
  pos: LatLng | null
  accuracy: number | null
  sentAt: number | null
  sendError: string | null
  retry: () => void
}

const SEND_EVERY_MS = 10_000
const SEND_MOVED_M = 25

/**
 * Watches the browser's position while `active` (on the way → in progress)
 * and sends it to update_partner_location every ~10 s, or sooner after moving
 * more than 25 m. Stops when the page closes or the visit ends.
 */
function useLiveLocation(orderId: string, active: boolean): Geo {
  const supported = typeof navigator !== 'undefined' && 'geolocation' in navigator && window.isSecureContext
  const [attempt, setAttempt] = useState(0)
  const [s, setS] = useState<Omit<Geo, 'retry' | 'status'> & { status: GeoStatus }>({
    status: 'off',
    pos: null,
    accuracy: null,
    sentAt: null,
    sendError: null,
  })

  useEffect(() => {
    if (!active || !supported) return
    let live = true
    let last: { at: number; pos: LatLng } | null = null
    let latest: { pos: LatLng; heading: number | null; accuracy: number | null; at: number } | null = null

    const send = (pos: LatLng, heading: number | null, accuracy: number | null) => {
      last = { at: Date.now(), pos }
      sendLocation(orderId, pos.lat, pos.lng, heading, accuracy)
        .then(() => live && setS((x) => ({ ...x, sentAt: Date.now(), sendError: null })))
        .catch((e: Error) => live && setS((x) => ({ ...x, sendError: e.message })))
    }

    const watch = navigator.geolocation.watchPosition(
      (p) => {
        const pos = { lat: p.coords.latitude, lng: p.coords.longitude }
        const heading = Number.isFinite(p.coords.heading) ? p.coords.heading : null
        const accuracy = Number.isFinite(p.coords.accuracy) ? Math.round(p.coords.accuracy) : null
        latest = { pos, heading, accuracy, at: Date.now() }
        if (!live) return
        setS((x) => ({ ...x, status: 'on', pos, accuracy }))
        const now = Date.now()
        if (!last || now - last.at >= SEND_EVERY_MS || (distanceMeters(last.pos, pos) > SEND_MOVED_M && now - last.at >= 3000)) {
          send(pos, heading, accuracy)
        }
      },
      (err) => {
        if (!live) return
        if (err.code === err.PERMISSION_DENIED) setS((x) => ({ ...x, status: 'denied' }))
        else if (err.code === err.POSITION_UNAVAILABLE) setS((x) => ({ ...x, status: 'unavailable' }))
        // TIMEOUT: keep waiting for the next fix.
      },
      { enableHighAccuracy: true, maximumAge: 5000, timeout: 30_000 },
    )

    // Standing still, watchPosition goes quiet: keep the last fix (if under a
    // minute old) fresh so the family's map doesn't look stale.
    const heartbeat = window.setInterval(() => {
      const now = Date.now()
      if (latest && now - latest.at < 60_000 && (!last || now - last.at >= SEND_EVERY_MS)) send(latest.pos, latest.heading, latest.accuracy)
    }, SEND_EVERY_MS)

    return () => {
      live = false
      navigator.geolocation.clearWatch(watch)
      window.clearInterval(heartbeat)
    }
  }, [orderId, active, supported, attempt])

  const status: GeoStatus = !active ? 'off' : !supported ? 'unsupported' : s.status === 'off' ? 'starting' : s.status
  const retry = useCallback(() => {
    setS((x) => ({ ...x, status: 'off' }))
    setAttempt((a) => a + 1)
  }, [])
  return { ...s, status, pos: active ? s.pos : null, retry }
}

function TripCard({ order, geo }: { order: PartnerOrder; geo: Geo }) {
  const [busy, setBusy] = useState<null | 'en_route' | 'arrived'>(null)
  const destination = destinationOf(order)
  const address = fullAddress(order)
  const distance = destination && geo.pos ? distanceMeters(geo.pos, destination) : null
  const tracked = order.status === 'en_route' || order.status === 'arrived' || order.status === 'in_progress'
  // Once the visit has started the map isn't needed: it folds away (location
  // keeps being shared — useLiveLocation runs in VisitScreen, not here).
  const collapsible = order.status === 'in_progress'
  const [open, setOpen] = useState(false)
  const collapsed = collapsible && !open
  const geoBad = geo.status === 'denied' || geo.status === 'unavailable' || geo.status === 'unsupported'

  const move = async (status: 'en_route' | 'arrived') => {
    setBusy(status)
    try {
      await tripUpdate(order.id, status)
      toast(status === 'en_route' ? 'Travel started — the family can follow you on the map.' : 'Marked as arrived. Ask for the visit OTP to start.', 'info')
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Could not update the visit. Try again.', 'danger')
    }
    setBusy(null)
  }

  return (
    <PCard as="section" className="pn-stack">
      <div className="pn-card-head">
        <PIcon name="pin" size={18} />
        <h2>Trip &amp; live location</h2>
        {order.status === 'arrived' || order.status === 'in_progress' || order.status === 'completed' ? (
          <span className="p-pill is-ok">
            <PIcon name="check" size={12} /> Arrived
          </span>
        ) : order.status === 'en_route' ? (
          <span className="p-pill is-warn">On the way</span>
        ) : null}
        {collapsible && (
          <button type="button" className="p-btn p-btn-outline p-btn-sm" aria-expanded={open} onClick={() => setOpen((v) => !v)}>
            {open ? 'Hide' : 'Show map'}
          </button>
        )}
      </div>

      {collapsed && !geoBad && <p className="p-muted pn-small pn-m0">Your live location is still being shared with the family in the background.</p>}

      {!collapsed && order.status !== 'completed' && (
        <TrackingMap destination={destination} address={address} partner={geo.pos} partnerLabel="You" className="pn-visit-map" />
      )}

      {!collapsed && order.status !== 'completed' && order.status !== 'cancelled' && (destination || address) && (
        <a className="p-btn p-btn-outline p-btn-block pn-btn-primary-text" href={directionsUrl(destination ?? address)} target="_blank" rel="noreferrer">
          <PIcon name="navigate" size={16} /> Navigate in Google Maps
        </a>
      )}

      {distance != null && order.status === 'en_route' && (
        <p className="p-muted pn-small pn-m0">About {distance < 1000 ? `${Math.round(distance)} m` : `${(distance / 1000).toFixed(1)} km`} away (straight line).</p>
      )}

      {tracked && (!collapsed || geoBad) && <LocationNote geo={geo} />}

      {order.status === 'assigned' && (
        <button type="button" className="p-btn p-btn-primary p-btn-block" disabled={busy != null} onClick={() => void move('en_route')}>
          <PIcon name="navigate" size={16} /> {busy === 'en_route' ? 'Starting…' : 'Start travel'}
        </button>
      )}
      {(order.status === 'assigned' || order.status === 'en_route') && (
        <button
          type="button"
          className={`p-btn p-btn-block ${order.status === 'en_route' ? 'p-btn-warm' : 'p-btn-outline'}`}
          disabled={busy != null}
          onClick={() => void move('arrived')}
        >
          <PIcon name="pin" size={16} /> {busy === 'arrived' ? 'Updating…' : 'I’ve arrived'}
        </button>
      )}
      {order.status === 'assigned' && (
        <p className="p-muted pn-small pn-m0">Tap “Start travel” when you leave. Your location is shared with the family only from then until the visit ends.</p>
      )}
    </PCard>
  )
}

function LocationNote({ geo }: { geo: Geo }) {
  const text: Record<GeoStatus, string> = {
    off: '',
    starting: 'Getting your location… allow location access if your browser asks.',
    on: geo.sentAt
      ? `Sharing your live location — last sent ${formatTime(geo.sentAt)}${geo.accuracy ? ` (±${geo.accuracy} m)` : ''}.`
      : 'Location found — sharing it with the family…',
    denied: 'Location access is blocked. Allow location for this site in your browser settings, then tap Retry. The family won’t see you on the map until then.',
    unavailable: 'Your device can’t find your location right now. Check GPS / location services, then tap Retry.',
    unsupported: 'This browser can’t share your location (it needs a secure https page and location support). The family won’t see you on the map.',
  }
  const bad = geo.status === 'denied' || geo.status === 'unavailable' || geo.status === 'unsupported'
  return (
    <div className={`pn-geo ${bad ? 'is-bad' : ''}`} role="status">
      <PIcon name={bad ? 'shield' : 'navigate'} size={16} />
      <div className="p-row-grow">
        <span>{text[geo.status]}</span>
        {geo.sendError && geo.status === 'on' && <span className="pn-geo-err">Couldn’t send your location: {geo.sendError}</span>}
        <strong className="pn-geo-keep">Location is shared only while this page stays open — keep it open while you travel and during the visit.</strong>
      </div>
      {(geo.status === 'denied' || geo.status === 'unavailable') && (
        <button type="button" className="p-btn p-btn-outline p-btn-sm" onClick={geo.retry}>
          Retry
        </button>
      )}
    </div>
  )
}

// ---------------------------------------------------------------- timer & OTP

function TimerCard({ order }: { order: PartnerOrder }) {
  const now = useNow(1000)
  const [otpOpen, setOtpOpen] = useState(false)
  const started = ms(order.started_at)
  const ends = ms(order.ends_at)
  const done = ms(order.completed_at)
  const inProgress = order.status === 'in_progress'
  const left = ends != null ? ends - now : null
  const overtime = inProgress && left != null && left <= 0
  const total = started != null && ends != null ? ends - started : null

  let label = 'Booked time'
  let value = durationLabel(order.duration_minutes)
  if (inProgress && left != null) {
    label = overtime ? 'Overtime — you can complete the visit' : 'Time remaining'
    value = `${overtime ? '+' : ''}${formatTimer(Math.abs(left) / 1000)}`
  } else if (order.status === 'completed') {
    label = 'Visit duration'
    value = started != null && done != null ? formatDuration(done - started) : '—'
  }

  return (
    <PCard as="section" className="pn-stack">
      <div className="pn-rowcard pn-flat">
        <span className={`pn-square ${inProgress ? 'is-coral' : ''}`}>
          <PIcon name="clock" size={24} />
        </span>
        <div className="p-row-grow">
          <span className="p-muted pn-small">{label}</span>
          <strong className={`pn-timer ${inProgress ? 'pn-coral' : ''}`} aria-live="off">
            {value}
          </strong>
          {inProgress && ends != null && (
            <span className="p-muted pn-small">
              Started {started ? formatTime(started) : '—'} · ends {formatTime(ends)}
            </span>
          )}
          {!inProgress && order.status !== 'completed' && order.status !== 'cancelled' && (
            <span className="p-muted pn-small">The countdown starts when you enter the patient’s OTP.</span>
          )}
        </div>
        {order.status === 'arrived' && (
          <button type="button" className="p-btn p-btn-primary" onClick={() => setOtpOpen(true)} aria-haspopup="dialog">
            <PIcon name="shield" size={16} /> Enter OTP
          </button>
        )}
      </div>
      {inProgress && total != null && total > 0 && left != null && (
        <ProgressBar value={((total - Math.max(0, left)) / total) * 100} tone={overtime ? 'ok' : 'primary'} label="Booked time used" />
      )}
      {order.status === 'completed' && order.early_finish_reason && (
        <p className="p-muted pn-small pn-m0">Finished early: {order.early_finish_reason}</p>
      )}
      {otpOpen && <StartOtpDialog order={order} onClose={() => setOtpOpen(false)} />}
    </PCard>
  )
}

/** The report's header block — read-only, from the booking. */
function ReportHeaderCard({ order }: { order: PartnerOrder }) {
  const s = usePartnerSession()
  const today = useNow(60_000)
  const p = patientOf(order)
  const rows: [string, string][] = [
    ['Patient name', p.name],
    ['Age / gender', [p.age ? `${p.age} yrs` : '', p.gender].filter(Boolean).join(' / ') || '—'],
    ['Address / booking ID', `${fullAddress(order) || '—'} · ${order.code}`],
    ['Date of visit', formatDate(ms(order.started_at) ?? today)],
    ['Visit type', order.title],
    ...(s.name.trim() ? ([['Attending', s.name.trim()]] as [string, string][]) : []),
    ['Visit time', order.is_instant ? 'Instant' : order.slot || '—'],
  ]
  return (
    <PCard as="section" className="pn-stack">
      <div className="pn-card-head">
        <PIcon name="clipboard" size={18} />
        <h2>Vital Signs &amp; Visit Report</h2>
      </div>
      <dl className="pn-report-meta">
        {rows.map(([k, v]) => (
          <div key={k}>
            <dt>{k}</dt>
            <dd>{v}</dd>
          </div>
        ))}
      </dl>
    </PCard>
  )
}

function StartOtpDialog({ order, onClose }: { order: PartnerOrder; onClose: () => void }) {
  const id = useId()
  const [otp, setOtp] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  const submit = async () => {
    const code = otp.trim()
    if (!/^\d{4}$/.test(code)) {
      setError('Enter the 4-digit OTP')
      return
    }
    setBusy(true)
    try {
      await startVisit(order.id, code)
      onClose()
      toast('Visit started — the countdown is running. Fill in the visit report.')
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not start the visit. Try again.')
      setOtp('')
    }
    setBusy(false)
  }

  return (
    <Modal onClose={onClose} labelledBy={id} className="pn-modal" dismissable={!busy}>
      <div className="pn-sos-head">
        <span className="pn-circle">
          <PIcon name="shield" size={20} />
        </span>
        <div>
          <h2 id={id}>Start visit</h2>
          <p className="p-muted pn-small">Ask the patient / family for the 4-digit visit OTP in their ALLCURO app</p>
        </div>
      </div>
      <form
        onSubmit={(e) => {
          e.preventDefault()
          void submit()
        }}
        className="pn-stack"
      >
        <label className="sr-only" htmlFor={`${id}-otp`}>
          Visit OTP
        </label>
        <input
          id={`${id}-otp`}
          className={`pn-otp ${error ? 'has-error' : ''}`}
          inputMode="numeric"
          autoComplete="one-time-code"
          maxLength={4}
          placeholder="• • • •"
          value={otp}
          autoFocus
          aria-invalid={!!error}
          aria-describedby={error ? `${id}-err` : undefined}
          onChange={(e) => {
            setOtp(e.target.value.replace(/\D/g, '').slice(0, 4))
            setError(null)
          }}
        />
        {error && (
          <span id={`${id}-err`} className="p-field-error" role="alert">
            {error}
          </span>
        )}
        <button type="submit" className="p-btn p-btn-primary p-btn-block" disabled={busy}>
          {busy ? 'Checking…' : 'Verify OTP & start visit'}
        </button>
      </form>
    </Modal>
  )
}

// ---------------------------------------------------------------- report draft & autosave

interface SaveState {
  state: 'idle' | 'saving' | 'saved' | 'error'
  at: number | null
  error: string | null
}

const SAVE_DEBOUNCE_MS = 1200

/**
 * The report being filled in, restored from orders.report and autosaved
 * (debounced) through save_visit_report while the visit is in progress.
 */
function useReportDraft(order: PartnerOrder) {
  const [draft, setDraft] = useState<VisitReport>(() => reportFrom(order.report))
  const [save, setSave] = useState<SaveState>({ state: 'idle', at: ms(order.report_updated_at), error: null })
  const latest = useRef(draft)
  const dirty = useRef(false)
  const timer = useRef<number | undefined>(undefined)
  const orderId = order.id
  const editable = order.status === 'in_progress'

  const flush = useCallback(async () => {
    window.clearTimeout(timer.current)
    if (!dirty.current) return
    dirty.current = false
    setSave((s) => ({ ...s, state: 'saving', error: null }))
    try {
      await saveReport(orderId, latest.current)
      setSave({ state: dirty.current ? 'saving' : 'saved', at: Date.now(), error: null })
    } catch (e) {
      dirty.current = true
      setSave((s) => ({ ...s, state: 'error', error: e instanceof Error ? e.message : 'Could not save' }))
      timer.current = window.setTimeout(() => void flush(), 8000)
    }
  }, [orderId])

  const edit = useCallback(
    (change: (r: VisitReport) => VisitReport) => {
      if (!editable) return
      const next = { ...change(latest.current), updatedAt: Date.now() }
      latest.current = next
      setDraft(next)
      dirty.current = true
      window.clearTimeout(timer.current)
      timer.current = window.setTimeout(() => void flush(), SAVE_DEBOUNCE_MS)
    },
    [editable, flush],
  )

  // Save what's pending when leaving the page or once the visit stops being editable.
  useEffect(() => {
    if (!editable) {
      window.clearTimeout(timer.current)
      return
    }
    const onHide = () => document.visibilityState === 'hidden' && void flush()
    document.addEventListener('visibilitychange', onHide)
    return () => {
      document.removeEventListener('visibilitychange', onHide)
      void flush()
    }
  }, [editable, flush])

  const complete = useCallback(
    async (reason: string | null, endOtp: string) => {
      window.clearTimeout(timer.current)
      const wasDirty = dirty.current
      dirty.current = false
      try {
        await completeVisit(orderId, latest.current, reason, endOtp)
      } catch (e) {
        if (wasDirty) {
          dirty.current = true
          timer.current = window.setTimeout(() => void flush(), SAVE_DEBOUNCE_MS)
        }
        throw e
      }
    },
    [orderId, flush],
  )

  // Once completed, show what the server stored.
  const report = order.status === 'completed' && order.report ? reportFrom(order.report) : draft
  return { report, edit, save, complete }
}

// ---------------------------------------------------------------- visit report

/** Applies a change to the report draft (autosaved by useReportDraft). */
type EditReport = (change: (r: VisitReport) => VisitReport) => void

const setReading = (edit: EditReport, interval: VitalInterval, patch: Partial<VitalReading>) =>
  edit((r) => ({ ...r, vitals: { ...r.vitals, [interval]: { ...r.vitals[interval], ...patch } } }))

const toggle = (list: string[], item: string, on: boolean) => (on ? [...list.filter((x) => x !== item), item] : list.filter((x) => x !== item))

/** Keeps only what a reading can contain while typing. */
const sanitize = (mode: 'numeric' | 'decimal' | 'text', v: string) =>
  mode === 'text' ? v.replace(/[^\d/]/g, '').slice(0, 7) : mode === 'decimal' ? v.replace(/[^\d.]/g, '').slice(0, 5) : v.replace(/\D/g, '').slice(0, 3)

type ReportStep = 'vitals' | 'services' | 'condition' | 'notes' | 'finish'

const REPORT_STEPS: { key: ReportStep; label: string }[] = [
  { key: 'vitals', label: 'Vital signs' },
  { key: 'services', label: 'Services rendered' },
  { key: 'condition', label: 'Patient condition' },
  { key: 'notes', label: 'Notes & signatures' },
  { key: 'finish', label: 'Complete visit' },
]

/** Whether a step has what completing the visit needs (mirrors reportMissing). */
function stepDone(step: ReportStep, r: VisitReport): boolean {
  switch (step) {
    case 'vitals':
      return readingCoreComplete(r.vitals.arrival) && readingValid(r.vitals.mid) && readingCoreComplete(r.vitals.departure)
    case 'services':
      return r.services.length > 0
    case 'condition':
      return r.conditions.length > 0
    case 'notes':
      return r.partnerSignature.trim().length >= 2 && r.patientSignature.trim().length >= 2
    case 'finish':
      return false
  }
}

function VisitReportForm({
  report,
  readOnly,
  edit,
  save,
  footer,
}: {
  report: VisitReport
  readOnly: boolean
  edit: EditReport
  save: SaveState
  footer: ReactNode
}) {
  const panels: Record<ReportStep, ReactNode> = {
    vitals: <VitalsLogCard report={report} readOnly={readOnly} edit={edit} />,
    services: (
      <CheckGroupCard
        title="Medical & clinical services rendered"
        icon="clipboard"
        items={SERVICES_RENDERED.map((label) => ({ label, alert: false }))}
        checked={report.services}
        readOnly={readOnly}
        onToggle={(label, on) => edit((r) => ({ ...r, services: toggle(r.services, label, on) }))}
      />
    ),
    condition: (
      <CheckGroupCard
        title="Patient condition & assessment"
        icon="user"
        items={CONDITIONS}
        checked={report.conditions}
        readOnly={readOnly}
        onToggle={(label, on) => edit((r) => ({ ...r, conditions: toggle(r.conditions, label, on) }))}
      />
    ),
    notes: <NotesAndSignaturesCard report={report} readOnly={readOnly} edit={edit} />,
    finish: footer,
  }

  // A submitted report is read top to bottom.
  if (readOnly) {
    return (
      <div className="pn-report">
        {panels.vitals}
        <div className="pn-two-col">
          {panels.services}
          {panels.condition}
        </div>
        {panels.notes}
        {footer}
      </div>
    )
  }
  return <ReportStepper report={report} save={save} panels={panels} />
}

/** One section of the report at a time, so nothing needs a long scroll. */
function ReportStepper({ report, save, panels }: { report: VisitReport; save: SaveState; panels: Record<ReportStep, ReactNode> }) {
  // Open on the first section that still needs something.
  const [step, setStep] = useState(() => {
    const i = REPORT_STEPS.findIndex((s) => s.key !== 'finish' && !stepDone(s.key, report))
    return i < 0 ? REPORT_STEPS.length - 1 : i
  })
  const topRef = useRef<HTMLDivElement>(null)
  const go = (i: number) => {
    setStep(i)
    const top = topRef.current
    if (top && top.getBoundingClientRect().top < 0) top.scrollIntoView({ behavior: 'smooth', block: 'start' })
  }
  const current = REPORT_STEPS[step]
  const last = step === REPORT_STEPS.length - 1

  return (
    <div className="pn-report" ref={topRef}>
      <ol className="pn-steps" aria-label="Visit report">
        {REPORT_STEPS.map((s, i) => {
          const done = stepDone(s.key, report)
          return (
            <li key={s.key}>
              <button
                type="button"
                className={`pn-step ${i === step ? 'is-active' : ''} ${done ? 'is-done' : ''}`}
                aria-current={i === step ? 'step' : undefined}
                onClick={() => go(i)}
              >
                <span className="pn-step-dot">{done && i !== step ? <PIcon name="check" size={14} /> : i + 1}</span>
                <span className="pn-step-label">{s.label}</span>
              </button>
            </li>
          )
        })}
      </ol>

      {current.key === 'finish' ? (
        <PCard as="section" className="pn-stack">
          <div className="pn-card-head">
            <PIcon name="check" size={18} />
            <h2>Complete the visit</h2>
          </div>
          {panels.finish}
        </PCard>
      ) : (
        panels[current.key]
      )}

      <div className="pn-step-nav">
        <button type="button" className="p-btn p-btn-outline" disabled={step === 0} onClick={() => go(step - 1)}>
          <PIcon name="back" size={16} /> Back
        </button>
        <span className="pn-step-count">
          {last ? `Step ${step + 1} of ${REPORT_STEPS.length}` : <SaveIndicator save={save} />}
        </span>
        {!last && (
          <button type="button" className="p-btn p-btn-primary" onClick={() => go(step + 1)}>
            Next: {REPORT_STEPS[step + 1].label} <PIcon name="chevron" size={16} />
          </button>
        )}
      </div>
    </div>
  )
}

function VitalsLogCard({ report, readOnly, edit }: { report: VisitReport; readOnly: boolean; edit: EditReport }) {
  const [active, setActive] = useState<VitalInterval>('arrival')
  const state = (iv: VitalInterval) => {
    const r = report.vitals[iv]
    if (!readingValid(r)) return 'is-error'
    return readingCoreComplete(r) ? 'is-done' : ''
  }
  return (
    <PCard as="section" className="pn-stack">
      <div className="pn-card-head">
        <span className="pn-coral">
          <PIcon name="heart" size={18} />
        </span>
        <h2>Vital Signs Monitoring Log</h2>
        <span className="p-muted pn-small">Recorded at 3 intervals</span>
      </div>
      <div className="pn-vt-tabs" role="tablist" aria-label="Interval">
        {VITAL_INTERVALS.map((iv) => (
          <button
            key={iv.key}
            type="button"
            role="tab"
            aria-selected={active === iv.key}
            className={`pn-vt-tab ${active === iv.key ? 'is-active' : ''} ${state(iv.key)}`}
            onClick={() => setActive(iv.key)}
          >
            {iv.short}
            {iv.optional && <small> (optional)</small>}
          </button>
        ))}
      </div>
      <div className="pn-vt-wrap">
        <table className="pn-vt">
          <thead>
            <tr>
              <th scope="col">Vital parameter</th>
              {VITAL_INTERVALS.map((iv) => (
                <th key={iv.key} scope="col" className={active === iv.key ? 'is-active' : ''}>
                  {iv.title}
                  {iv.optional && <small> (optional)</small>}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {VITAL_PARAMS.map((p) => (
              <tr key={p.key}>
                <th scope="row">
                  <span className="pn-vt-label">
                    {p.label}
                    {p.core && (
                      <span className="pn-required" aria-label="required at arrival and departure">
                        *
                      </span>
                    )}
                  </span>
                  <small>{p.unit}</small>
                </th>
                {VITAL_INTERVALS.map((iv) => (
                  <td key={iv.key} className={active === iv.key ? 'is-active' : ''}>
                    <VitalCell param={p} interval={iv.key} intervalLabel={iv.short} reading={report.vitals[iv.key]} readOnly={readOnly} edit={edit} />
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {!readOnly && <p className="p-muted pn-small">* BP, pulse, SpO2 and temperature are required at arrival and departure. Mid-visit is optional.</p>}
    </PCard>
  )
}

function VitalCell({
  param,
  interval,
  intervalLabel,
  reading,
  readOnly,
  edit,
}: {
  param: (typeof VITAL_PARAMS)[number]
  interval: VitalInterval
  intervalLabel: string
  reading: VitalReading
  readOnly: boolean
  edit: EditReport
}) {
  const id = useId()
  if (readOnly) return <span className="pn-vt-value">{formatReading(param.key, reading)}</span>
  const value = reading[param.key]
  const error = vitalError(param.key, value, reading.tempUnit)
  const label = `${param.label} (${param.unit}) — ${intervalLabel}`
  return (
    <div className={`pn-vt-cell ${error ? 'has-error' : ''}`}>
      <div className="pn-vt-inputs">
        <input
          aria-label={label}
          value={value}
          placeholder={`e.g. ${param.key === 'temperature' && reading.tempUnit === 'C' ? '37.0' : param.hint}`}
          inputMode={param.mode === 'text' ? 'numeric' : param.mode}
          aria-invalid={!!error}
          aria-describedby={error ? `${id}-err` : undefined}
          onChange={(e) => setReading(edit, interval, { [param.key]: sanitize(param.mode, e.target.value) })}
        />
        {param.key === 'pulse' && (
          <select aria-label={`Pulse rhythm — ${intervalLabel}`} value={reading.pulseRhythm} onChange={(e) => setReading(edit, interval, { pulseRhythm: e.target.value as PulseRhythm })}>
            {PULSE_RHYTHMS.map((x) => (
              <option key={x}>{x}</option>
            ))}
          </select>
        )}
        {param.key === 'bloodSugar' && (
          <select aria-label={`Blood sugar timing — ${intervalLabel}`} value={reading.sugarContext} onChange={(e) => setReading(edit, interval, { sugarContext: e.target.value as SugarContext })}>
            {SUGAR_CONTEXTS.map((x) => (
              <option key={x}>{x}</option>
            ))}
          </select>
        )}
        {param.key === 'temperature' && (
          <select aria-label={`Temperature unit — ${intervalLabel}`} value={reading.tempUnit} onChange={(e) => setReading(edit, interval, { tempUnit: e.target.value as TempUnit })}>
            <option value="F">°F</option>
            <option value="C">°C</option>
          </select>
        )}
      </div>
      {error && (
        <span id={`${id}-err`} className="pn-vt-err">
          {error}
        </span>
      )}
    </div>
  )
}

function CheckGroupCard({
  title,
  icon,
  items,
  checked,
  readOnly,
  onToggle,
}: {
  title: string
  icon: 'clipboard' | 'user'
  items: { label: string; alert: boolean }[]
  checked: string[]
  readOnly: boolean
  onToggle: (label: string, on: boolean) => void
}) {
  return (
    <PCard as="section" className="pn-stack">
      <div className="pn-card-head">
        <PIcon name={icon} size={18} />
        <h2>{title}</h2>
        <span className="pn-done-count">{checked.length} ticked</span>
      </div>
      <ul className="pn-checklist">
        {items.map((item) => {
          const on = checked.includes(item.label)
          return (
            <li key={item.label}>
              <label className={`${on ? 'is-done' : ''} ${item.alert ? 'is-alert' : ''}`}>
                <input type="checkbox" checked={on} disabled={readOnly} onChange={(e) => onToggle(item.label, e.target.checked)} />
                <span>{item.label}</span>
              </label>
            </li>
          )
        })}
      </ul>
    </PCard>
  )
}

function NotesAndSignaturesCard({ report, readOnly, edit }: { report: VisitReport; readOnly: boolean; edit: EditReport }) {
  const id = useId()
  const sign = (who: 'partner' | 'patient', value: string) =>
    edit((r) => {
      const at = value.trim() ? Date.now() : null
      return who === 'partner' ? { ...r, partnerSignature: value, partnerSignedAt: at } : { ...r, patientSignature: value, patientSignedAt: at }
    })
  return (
    <PCard as="section" className="pn-stack">
      <div className="pn-card-head">
        <PIcon name="edit" size={18} />
        <h2 id={`${id}-notes`}>Clinical notes, advice &amp; prescriptions</h2>
      </div>
      {readOnly ? (
        <p className="pn-report-notes">{report.notes.trim() || 'No notes.'}</p>
      ) : (
        <textarea
          className="pn-report-textarea"
          aria-labelledby={`${id}-notes`}
          rows={4}
          maxLength={2000}
          value={report.notes}
          placeholder="Write doctor/nurse notes, diagnosis, prescribed medicines, dietary advice, or follow-up instructions…"
          onChange={(e) => edit((r) => ({ ...r, notes: e.target.value }))}
        />
      )}
      <hr className="pn-hr" />
      <p className="pn-ack">
        <strong>Acknowledgment:</strong> {ACKNOWLEDGMENT}
      </p>
      <div className="pn-signatures">
        <Signature
          label="Attending doctor / nurse — type your name"
          value={report.partnerSignature}
          signedAt={report.partnerSignedAt}
          readOnly={readOnly}
          onChange={(v) => sign('partner', v)}
        />
        <Signature
          label="Patient / caregiver — type their name"
          value={report.patientSignature}
          signedAt={report.patientSignedAt}
          readOnly={readOnly}
          onChange={(v) => sign('patient', v)}
        />
      </div>
    </PCard>
  )
}

function Signature({
  label,
  value,
  signedAt,
  readOnly,
  onChange,
}: {
  label: string
  value: string
  signedAt: number | null
  readOnly: boolean
  onChange: (v: string) => void
}) {
  const id = useId()
  return (
    <div className="pn-signature">
      {readOnly ? (
        <strong className="pn-signature-name">{value}</strong>
      ) : (
        <input id={id} value={value} maxLength={80} autoComplete="off" placeholder="Type name" onChange={(e) => onChange(e.target.value)} />
      )}
      <label htmlFor={id}>{label}</label>
      {signedAt && value.trim() && (
        <span className="p-muted pn-small">
          Signed {formatDate(signedAt)}, {formatTime(signedAt)}
        </span>
      )}
    </div>
  )
}

function SaveIndicator({ save }: { save: SaveState }) {
  const text =
    save.state === 'saving'
      ? 'Saving…'
      : save.state === 'error'
        ? `Not saved — ${save.error ?? 'retrying'}. Retrying shortly.`
        : save.at
          ? `Saved ${formatTime(save.at)}`
          : 'Changes save automatically'
  return (
    <span className={`pn-save ${save.state === 'error' ? 'is-bad' : ''}`} role="status" aria-live="polite">
      {text}
    </span>
  )
}

function CompletionFooter({
  order,
  report,
  save,
  onComplete,
}: {
  order: PartnerOrder
  report: VisitReport
  save: SaveState
  onComplete: (reason: string | null, endOtp: string) => Promise<void>
}) {
  const now = useNow(1000)
  const [busy, setBusy] = useState(false)
  const [earlyOpen, setEarlyOpen] = useState(false)
  const [endOtp, setEndOtp] = useState('')
  const [otpError, setOtpError] = useState<string | null>(null)
  const otpId = useId()

  if (order.status === 'completed') {
    const at = ms(order.completed_at)
    return (
      <div className="pn-complete">
        <span className="pn-complete-icon">
          <PIcon name="check" size={20} />
        </span>
        <div className="p-row-grow">
          <strong>Visit completed</strong>
          <span className="p-muted pn-small">Your visit report was submitted{at ? ` at ${formatTime(at)}` : ''}.</span>
        </div>
      </div>
    )
  }

  const missing = reportMissing(report)
  const ends = ms(order.ends_at)
  const early = ends != null && now < ends

  const otpOk = /^\d{4}$/.test(endOtp)

  const finish = async (reason: string | null) => {
    if (!otpOk) {
      setOtpError('Enter the 4-digit end OTP from the patient’s ALLCURO app.')
      setEarlyOpen(false)
      return
    }
    setBusy(true)
    setOtpError(null)
    try {
      await onComplete(reason, endOtp)
      setEarlyOpen(false)
      toast('Visit completed — report submitted.')
    } catch (e) {
      const message = e instanceof Error ? e.message : 'Could not complete the visit. Try again.'
      if (/end OTP/i.test(message)) {
        setEarlyOpen(false)
        setOtpError(message)
        setEndOtp('')
        setBusy(false)
        return
      }
      // The server's clock says the booked time isn't over (this device's clock
      // is ahead): ask for the early-finish reason instead of a dead end.
      if (reason == null && ends != null && /booked time/i.test(message)) setEarlyOpen(true)
      else toast(message, 'danger')
    }
    setBusy(false)
  }

  return (
    <div className="pn-stack">
      <SaveIndicator save={save} />
      {missing.length > 0 && (
        <div className="pn-missing" role="status">
          <strong>Before you can complete the visit:</strong>
          <ul>
            {missing.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}
      {missing.length === 0 && early && (
        <p className="p-muted pn-small pn-m0">
          The booked time ends at {formatTime(ends)}. Finishing before then needs a reason, which ALLCURO reviews.
        </p>
      )}
      <label htmlFor={otpId} className="pn-small">
        <strong>Patient’s end OTP</strong> — ask the family for the 4-digit END code shown in their ALLCURO app. It’s different from the start
        code.
      </label>
      <input
        id={otpId}
        className={`pn-otp ${otpError ? 'has-error' : ''}`}
        inputMode="numeric"
        autoComplete="one-time-code"
        maxLength={4}
        placeholder="••••"
        value={endOtp}
        disabled={busy || missing.length > 0}
        aria-invalid={otpError != null}
        onChange={(e) => {
          setEndOtp(e.target.value.replace(/\D/g, '').slice(0, 4))
          setOtpError(null)
        }}
      />
      {otpError && (
        <span className="p-field-error" role="alert">
          {otpError}
        </span>
      )}
      <button
        type="button"
        className="p-btn p-btn-primary p-btn-block pn-big-btn"
        disabled={busy || missing.length > 0 || !otpOk}
        onClick={() => (early ? setEarlyOpen(true) : void finish(null))}
      >
        <PIcon name="check" size={18} /> {busy ? 'Submitting…' : early ? 'Finish early & submit report' : 'Complete visit & submit report'}
      </button>
      {earlyOpen && <EarlyFinishDialog busy={busy} onClose={() => setEarlyOpen(false)} onSubmit={(r) => void finish(r)} />}
    </div>
  )
}

const MIN_REASON = 10

function EarlyFinishDialog({ busy, onClose, onSubmit }: { busy: boolean; onClose: () => void; onSubmit: (reason: string) => void }) {
  const id = useId()
  const [reason, setReason] = useState('')
  const [touched, setTouched] = useState(false)
  const short = reason.trim().length < MIN_REASON
  return (
    <Modal onClose={onClose} labelledBy={id} className="pn-modal" dismissable={!busy}>
      <h2 id={id} className="pn-h2">
        Finish before the booked time?
      </h2>
      <p className="pn-modal-text">The family booked this visit for a set time. Tell ALLCURO why you’re finishing early — it’s flagged for review.</p>
      <form
        className="pn-stack"
        onSubmit={(e) => {
          e.preventDefault()
          setTouched(true)
          if (!short) onSubmit(reason.trim())
        }}
      >
        <label htmlFor={`${id}-reason`} className="pn-small">
          Reason (at least {MIN_REASON} characters)
        </label>
        <textarea
          id={`${id}-reason`}
          className="pn-report-textarea"
          rows={3}
          maxLength={500}
          value={reason}
          autoFocus
          aria-invalid={touched && short}
          aria-describedby={touched && short ? `${id}-err` : undefined}
          placeholder="e.g. Patient asked to end the session after the dressing was done"
          onChange={(e) => setReason(e.target.value)}
        />
        {touched && short && (
          <span id={`${id}-err`} className="p-field-error" role="alert">
            Give a reason of at least {MIN_REASON} characters.
          </span>
        )}
        <div className="pn-modal-actions">
          <button type="button" className="p-btn p-btn-ghost pn-muted-btn" onClick={onClose} disabled={busy}>
            Keep visiting
          </button>
          <button type="submit" className="p-btn p-btn-primary" disabled={busy}>
            {busy ? 'Submitting…' : 'Finish early'}
          </button>
        </div>
      </form>
    </Modal>
  )
}
