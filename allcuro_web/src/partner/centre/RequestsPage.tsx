import { useState, type ReactNode } from 'react'
import { toast } from '../../lib/toast'
import { usePartnerSession } from '../session'
import { EmptyState, PBody, PCard, PField, PIcon, PSectionTitle } from '../ui'
import { CentreDialog } from './CentreDialog'
import type { PlacementRequest } from './data'
import { useBusy } from './hooks'
import { acceptAdmission, bedCounts, declineAdmission, useAdmissions, useRooms, waitlistAdmission } from './state'
import './centre.css'

// Admissions (features/centre/presentation/requests/centre_requests_screen.dart):
// paid admissions booked with this centre (orders, type 'centre'). Accept
// confirms the admission; decline needs a reason and waitlist takes an optional
// note — both keep the booking open for ALLCURO to follow up with the family.

type NoteAsk = { request: PlacementRequest; kind: 'decline' | 'waitlist' }

export function CentreRequestsPage() {
  const s = usePartnerSession()
  const req = useAdmissions(s.partnerIds.centre)
  const rooms = useRooms()
  const { vacant, total } = bedCounts(rooms)
  const [busy, run] = useBusy()
  const [ask, setAsk] = useState<NoteAsk | null>(null)
  const [note, setNote] = useState('')
  const [tried, setTried] = useState(false)

  const attempt = (key: string, action: () => Promise<void>, done: string, tone: 'success' | 'info' = 'success') =>
    run(key, async () => {
      try {
        await action()
        toast(done, tone)
      } catch (e) {
        toast(`Could not update: ${e instanceof Error ? e.message : 'please try again'}`, 'danger')
        throw e
      }
    })

  const accept = (r: PlacementRequest) => void attempt(`${r.id}:accept`, () => acceptAdmission(r.id), 'Admission accepted').catch(() => undefined)

  const openAsk = (r: PlacementRequest, kind: NoteAsk['kind']) => {
    setNote('')
    setTried(false)
    setAsk({ request: r, kind })
  }

  const submitAsk = async () => {
    if (!ask) return
    setTried(true)
    const text = note.trim()
    if (ask.kind === 'decline' && !text) return
    const { request: r, kind } = ask
    try {
      if (kind === 'decline') await attempt(`${r.id}:decline`, () => declineAdmission(r.id, text), 'Admission declined', 'info')
      else await attempt(`${r.id}:wait`, () => waitlistAdmission(r.id, text), 'Added to waitlist', 'info')
      setAsk(null)
    } catch {
      // Toast shown; keep the dialog open to retry.
    }
  }

  const waiting = req.pending.filter((r) => !r.waitlisted)
  const waitlisted = req.pending.filter((r) => r.waitlisted)

  return (
    <PBody>
      <header className="pc-tab-head">
        <h1>Requests</h1>
        <p>Placement requests waiting for your response</p>
      </header>

      {s.centreStatus !== 'verified' && (
        <div className="p-note is-info" role="note">
          <PIcon name="clock" size={18} />
          <span>Your centre isn&apos;t live yet. Families can send placement requests once ALLCURO verifies your facility.</span>
        </div>
      )}

      <div className={`p-note ${vacant > 0 ? 'is-ok' : ''}`} role="status">
        <PIcon name="bed" size={18} />
        <span>
          {total === 0
            ? 'No beds added yet — add your rooms so families can see availability.'
            : vacant > 0
              ? `${vacant} bed${vacant === 1 ? '' : 's'} vacant right now.`
              : 'All beds are occupied — consider waitlisting new requests.'}
        </span>
      </div>

      {req.phase === 'loading' ? (
        <PCard>
          <p className="p-muted">Loading requests…</p>
        </PCard>
      ) : req.phase === 'error' ? (
        <PCard>
          <EmptyState icon="clipboard" title="Could not load requests" text={req.error ?? 'Please refresh the page.'} />
        </PCard>
      ) : waiting.length === 0 ? (
        <PCard>
          <EmptyState
            icon="clipboard"
            title="No placement requests yet"
            text="You’ll see them here once families start booking."
          />
        </PCard>
      ) : (
        <ul className="pc-cards">
          {waiting.map((r) => (
            <li key={r.id}>
              <RequestCard request={r}>
                <button type="button" className="p-btn p-btn-outline pc-pill-btn" onClick={() => openAsk(r, 'decline')} disabled={!!busy}>
                  {busy === `${r.id}:decline` ? 'Declining…' : 'Decline'}
                </button>
                <button type="button" className="p-btn p-btn-outline pc-pill-btn" onClick={() => openAsk(r, 'waitlist')} disabled={!!busy}>
                  {busy === `${r.id}:wait` ? 'Saving…' : 'Waitlist'}
                </button>
                <button type="button" className="p-btn p-btn-primary pc-pill-btn" onClick={() => accept(r)} disabled={!!busy}>
                  {busy === `${r.id}:accept` ? 'Accepting…' : 'Accept'}
                </button>
              </RequestCard>
            </li>
          ))}
        </ul>
      )}

      {waitlisted.length > 0 && (
        <section className="pc-stack" aria-labelledby="pc-waitlist">
          <PSectionTitle>
            <span id="pc-waitlist">Waitlist ({waitlisted.length})</span>
          </PSectionTitle>
          <ul className="pc-cards">
            {waitlisted.map((r) => (
              <li key={r.id}>
                <RequestCard request={r} waitlisted>
                  <button type="button" className="p-btn p-btn-outline pc-pill-btn" onClick={() => openAsk(r, 'decline')} disabled={!!busy}>
                    {busy === `${r.id}:decline` ? 'Declining…' : 'Decline'}
                  </button>
                  <button type="button" className="p-btn p-btn-primary pc-pill-btn" onClick={() => accept(r)} disabled={!!busy}>
                    {busy === `${r.id}:accept` ? 'Accepting…' : 'Admit now'}
                  </button>
                </RequestCard>
              </li>
            ))}
          </ul>
        </section>
      )}

      {ask && (
        <CentreDialog
          title={ask.kind === 'decline' ? 'Decline admission' : 'Waitlist admission'}
          onClose={() => !busy && setAsk(null)}
          onSubmit={submitAsk}
          submitLabel="Confirm"
          submitTone={ask.kind === 'decline' ? 'danger' : 'primary'}
          busy={!!busy}
        >
          <p className="pc-dialog-text">{ask.request.careType}</p>
          <PField
            label={ask.kind === 'decline' ? 'Why are you declining?' : 'Note for the family (optional)'}
            error={tried && ask.kind === 'decline' && !note.trim() ? 'Tell us why you’re declining' : null}
            hint={ask.kind === 'decline' ? 'ALLCURO uses this to follow up with the family and arrange the refund.' : undefined}
          >
            <textarea rows={3} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} autoFocus />
          </PField>
        </CentreDialog>
      )}
    </PBody>
  )
}

function RequestCard({
  request: r,
  waitlisted = false,
  children,
}: {
  request: PlacementRequest
  waitlisted?: boolean
  children: ReactNode
}) {
  return (
    <article className="p-card pc-req" aria-label={`${r.careType}, ${r.familyContact}`}>
      <div className="pc-req-head">
        <div className="p-row-grow">
          <h3>{r.careType}</h3>
          <span className="p-muted">{r.familyContact}</span>
        </div>
        {waitlisted && <span className="p-pill is-warn">Waitlisted</span>}
      </div>
      <div className="pc-req-pref">
        <PIcon name="help" size={15} />
        <span>{r.preference}</span>
      </div>
      <div className="pc-req-meta">
        <PIcon name="clock" size={15} />
        <span>{r.duration}</span>
      </div>
      <div className={`pc-req-actions ${waitlisted ? 'is-two' : ''}`}>{children}</div>
    </article>
  )
}
