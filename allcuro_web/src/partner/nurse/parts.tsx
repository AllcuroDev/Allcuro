import { useEffect, useId, useState, type ReactNode } from 'react'
import { Modal } from '../../components/ui'
import { toast } from '../../lib/toast'
import { PIcon } from '../ui'
import { dismissSos, loadRecentSos, raiseSos, sosAvailable, useSos, type SosStatus } from '../sos'
import { SOS_LOCATION_NOTE, SOS_PHONE } from './data'
import { telUrl } from './state'
import './nurse.css'

// Small building blocks shared by the nurse pages.

/** Heading for the tab pages (Requests / Schedule) — the app's ScreenHeader without a back button. */
export function PageIntro({ title, subtitle, aside }: { title: string; subtitle?: string; aside?: ReactNode }) {
  return (
    <div className="pn-intro">
      <div>
        <h1>{title}</h1>
        {subtitle && <p>{subtitle}</p>}
      </div>
      {aside}
    </div>
  )
}

export function ProgressBar({ value, tone = 'primary', label }: { value: number; tone?: 'primary' | 'ok' | 'amber'; label: string }) {
  const pct = Math.max(0, Math.min(100, value))
  return (
    <div className={`pn-progress is-${tone}`} role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(pct)} aria-label={label}>
      <span style={{ width: `${pct}%` }} />
    </div>
  )
}

export function Stars({ value, size = 16 }: { value: number; size?: number }) {
  return (
    <span className="pn-stars" role="img" aria-label={`${value} out of 5 stars`}>
      {[1, 2, 3, 4, 5].map((i) => (
        <span key={i} className={i <= Math.round(value) ? 'is-on' : ''}>
          <PIcon name="star" size={size} />
        </span>
      ))}
    </span>
  )
}

/** Red SOS pill + the "Emergency SOS" dialog (home and visit screens). `orderId` ties the alert to that visit. */
export function SosButton({ text, orderId = null }: { text: string; orderId?: string | null }) {
  const [open, setOpen] = useState(false)
  return (
    <>
      <button type="button" className="pn-sos" onClick={() => setOpen(true)} aria-haspopup="dialog">
        <PIcon name="sos" size={16} /> SOS
      </button>
      {open && <SosDialog text={text} orderId={orderId} onClose={() => setOpen(false)} />}
    </>
  )
}

const SOS_STATUS: Record<SosStatus, { title: string; text: string; tone: string }> = {
  open: { title: 'Alert sent', text: 'The ALLCURO emergency desk has been alerted. Stay on this screen or call them now.', tone: 'is-open' },
  acknowledged: { title: 'ALLCURO is on it', text: 'The emergency desk has your alert and is calling you.', tone: 'is-ack' },
  resolved: { title: 'Resolved', text: 'The desk marked this alert resolved.', tone: 'is-done' },
}

const timeOf = (iso: string | null) => (iso ? new Date(iso).toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' }) : '')

/**
 * Raise an SOS (raise_sos with the device location when allowed) and follow its
 * status — plus Call 112 and the ALLCURO care desk, which are always offered.
 */
export function SosDialog({ text, orderId = null, onClose }: { text: string; orderId?: string | null; onClose: () => void }) {
  const id = useId()
  const { alert, sending } = useSos()
  const [note, setNote] = useState('')
  const [error, setError] = useState('')

  useEffect(() => {
    void loadRecentSos()
  }, [])

  const send = async () => {
    setError('')
    try {
      await raiseSos(orderId, note)
      toast('SOS alert sent to ALLCURO.', 'danger')
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Couldn’t send the alert. Call instead.')
    }
  }

  const st = alert ? SOS_STATUS[alert.status] : null
  return (
    <Modal onClose={onClose} labelledBy={id} className="pn-modal">
      <div className="pn-sos-head">
        <span className="pn-sos-icon">
          <PIcon name="sos" size={22} />
        </span>
        <h2 id={id}>Emergency SOS</h2>
      </div>
      {alert && st ? (
        <div className={`pn-sos-status ${st.tone}`} role="status" aria-live="polite">
          <strong>
            {st.title} · {timeOf(alert.status === 'resolved' ? alert.resolved_at : alert.status === 'acknowledged' ? alert.acknowledged_at : alert.created_at)}
          </strong>
          <span>{alert.status === 'resolved' && alert.resolution_note ? alert.resolution_note : st.text}</span>
          <span className="pn-sos-loc">
            <PIcon name="pin" size={14} />
            {alert.lat != null && alert.lng != null ? 'Your location was shared with the desk.' : SOS_LOCATION_NOTE}
          </span>
          {alert.status === 'resolved' && (
            <button type="button" className="p-btn p-btn-ghost p-btn-sm" onClick={dismissSos}>
              Raise a new alert
            </button>
          )}
        </div>
      ) : (
        <>
          <p className="pn-modal-text">{text}</p>
          {sosAvailable() ? (
            <>
              <label className="p-field">
                <span className="p-field-label">What’s happening? (optional)</span>
                <textarea rows={2} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder="e.g. Patient collapsed, need an ambulance" />
              </label>
              <div className="pn-gps">
                <PIcon name="pin" size={18} />
                <span>Your location is sent with the alert if you allow it in the browser.</span>
              </div>
              {error && (
                <p className="p-field-error" role="alert">
                  {error}
                </p>
              )}
              <button type="button" className="p-btn p-btn-danger pn-sos-send" onClick={send} disabled={sending}>
                <PIcon name="sos" size={16} /> {sending ? 'Sending alert…' : 'Send SOS alert'}
              </button>
            </>
          ) : (
            <div className="pn-gps">
              <PIcon name="pin" size={18} />
              <span>{SOS_LOCATION_NOTE}</span>
            </div>
          )}
        </>
      )}
      <div className="pn-sos-calls">
        <a href={telUrl('112')} className="p-btn p-btn-outline pn-sos-call">
          <PIcon name="phone" size={16} /> Call 112
        </a>
        <a href={telUrl(SOS_PHONE)} className="p-btn p-btn-outline pn-sos-call" onClick={() => toast('Calling the ALLCURO care desk…', 'info')}>
          <PIcon name="phone" size={16} /> Call care desk
        </a>
      </div>
      <div className="pn-modal-actions">
        <button type="button" className="p-btn p-btn-ghost pn-muted-btn" onClick={onClose}>
          Close
        </button>
      </div>
    </Modal>
  )
}
