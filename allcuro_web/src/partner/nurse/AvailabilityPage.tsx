import { useEffect, useState } from 'react'
import { Link } from '../../components/Link'
import { toast } from '../../lib/toast'
import { PR } from '../routes'
import { usePartnerSession } from '../session'
import { ChipGroup, PBody, PCard, PField, PIcon, PPageHead, Toggle } from '../ui'
import { CLINICIAN_SKILL_OPTIONS, NURSE_SKILL_OPTIONS } from './data'
import {
  dayLabel,
  deleteWindow,
  isFullTime,
  istClock,
  istDate,
  loadSchedule,
  saveWindow,
  scheduleStore,
  upcomingDates,
  windowLabel,
  windowsOn,
  type AvailabilityWindow,
} from './freelanceSchedule'
import { availabilityStore, effectiveSkills, isOnDuty, saveSkillsAndRates, setDutyStatus } from './state'

// Availability (availability/availability_screen.dart). Freelancers pick the
// dates and times they can take visits; full-time partners are rostered by
// ALLCURO, so they only see their skills here.

export function NurseAvailabilityPage() {
  const session = usePartnerSession()
  const fullTime = isFullTime(session)
  return (
    <>
      <PPageHead
        title={fullTime ? 'Skills & Roster' : 'My Availability'}
        subtitle={fullTime ? 'ALLCURO sets your full-time shifts' : 'Add the times you can take visits — families can book you only then'}
        back={PR.nurseHome}
      />
      <PBody>
        <div className="pn-two-col">
          <div className="pn-col">
            {fullTime ? (
              <PCard as="section" className="pn-rowcard">
                <span className="pn-square">
                  <PIcon name="shield" size={24} />
                </span>
                <div className="p-row-grow">
                  <strong className="pn-title">Full-time with ALLCURO</strong>
                  <span className="p-muted pn-small">
                    Your monthly roster is set by ALLCURO and visits are assigned to you. To change your shifts or take leave, contact the care desk.
                  </span>
                </div>
              </PCard>
            ) : (
              <>
                <DutyCard />
                <FreelanceScheduleCard />
              </>
            )}
          </div>
          <div className="pn-col">
            <SkillsCard />
          </div>
        </div>
      </PBody>
    </>
  )
}

function DutyCard() {
  const store = availabilityStore.use()
  const a = { isOnDuty: isOnDuty(store, usePartnerSession()) }
  const toggleDuty = async (v: boolean) => {
    try {
      await setDutyStatus(v)
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Could not update your status.', 'danger')
      return
    }
    toast(v ? 'You are taking visits during the times you added.' : 'Paused — you won’t be assigned new visits.', v ? 'success' : 'info')
  }
  return (
    <PCard as="section" className={`pn-rowcard pn-duty-card ${a.isOnDuty ? 'is-on' : ''}`}>
      <span className="pn-square">
        <PIcon name={a.isOnDuty ? 'bolt' : 'clock'} size={24} />
      </span>
      <div className="p-row-grow">
        <strong className="pn-title">
          {a.isOnDuty ? 'Taking visits' : 'Paused'} <span className="pn-dot-inline" aria-hidden="true" />
        </strong>
        <span className="p-muted pn-small">{a.isOnDuty ? 'Families in your city can book you during the times you added.' : 'Paused — families can’t book you, even during your times.'}</span>
      </div>
      <Toggle checked={a.isOnDuty} onChange={(v) => void toggleDuty(v)} label="Taking visits" />
    </PCard>
  )
}

/**
 * Next 30 days as a strip; tap a date, then add the times you're free on it
 * (e.g. 12:00 – 21:00). Several windows per day; edit or delete each.
 * Saved to public.partner_availability.
 */
function FreelanceScheduleCard() {
  const sched = scheduleStore.use()
  const dates = upcomingDates()
  const [selected, setSelected] = useState(dates[0])
  const [editing, setEditing] = useState<AvailabilityWindow | 'new' | null>(null)
  const [start, setStart] = useState('09:00')
  const [end, setEnd] = useState('18:00')
  const [busy, setBusy] = useState(false)
  const [formError, setFormError] = useState<string | null>(null)

  useEffect(() => {
    void loadSchedule()
  }, [])

  const dayWindows = windowsOn(sched.windows, selected)
  const openDays = new Set(sched.windows.map((w) => istDate(w.startsAt))).size

  const openForm = (w: AvailabilityWindow | 'new') => {
    setEditing(w)
    setFormError(null)
    if (w === 'new') {
      setStart('09:00')
      setEnd('18:00')
    } else {
      setStart(istClock(w.startsAt))
      setEnd(istClock(w.endsAt))
    }
  }

  const save = async () => {
    setBusy(true)
    setFormError(null)
    try {
      await saveWindow(selected, start, end, editing && editing !== 'new' ? editing.id : undefined)
      setEditing(null)
      toast('Availability saved', 'success')
    } catch (e) {
      setFormError(e instanceof Error ? e.message : 'Could not save.')
    }
    setBusy(false)
  }

  const remove = async (w: AvailabilityWindow) => {
    if (!window.confirm(`Remove ${windowLabel(w)}? Families won’t be able to book you then.`)) return
    try {
      await deleteWindow(w.id)
      toast('Removed', 'info')
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Could not delete.', 'danger')
    }
  }

  return (
    <PCard as="section" className="pn-stack">
      <div>
        <h2 className="pn-h2">When you’re available</h2>
        <p className="p-muted pn-small">
          Families can book you only during these times (India time).{' '}
          {sched.loading
            ? 'Loading…'
            : openDays
              ? `${openDays} day${openDays === 1 ? '' : 's'} open in the next 30 days.`
              : 'No times added yet — add some so families can find you.'}
        </p>
      </div>
      {sched.error && <div className="p-note">{sched.error}</div>}
      <div className="pn-datestrip" role="listbox" aria-label="Pick a date">
        {dates.map((d) => {
          const l = dayLabel(d)
          const count = windowsOn(sched.windows, d).length
          return (
            <button
              key={d}
              type="button"
              role="option"
              aria-selected={d === selected}
              aria-label={`${l.long}${count ? `, ${count} time${count === 1 ? '' : 's'} added` : ''}`}
              className={`pn-datechip ${d === selected ? 'is-selected' : ''} ${count ? 'is-open' : ''}`}
              onClick={() => {
                setSelected(d)
                setEditing(null)
              }}
            >
              <span>{l.weekday}</span>
              <strong>{l.day}</strong>
              <span>{l.month}</span>
              <i aria-hidden="true" />
            </button>
          )
        })}
      </div>
      <div className="pn-card-head">
        <h3 className="pn-small">{dayLabel(selected).long}</h3>
        {editing == null && (
          <button type="button" className="p-btn p-btn-ghost p-btn-sm" onClick={() => openForm('new')}>
            <PIcon name="plus" size={16} /> Add time
          </button>
        )}
      </div>
      {dayWindows.length === 0 && editing == null && <p className="p-muted pn-small">Not available on this day.</p>}
      {dayWindows.map((w) => (
        <div key={w.id} className="pn-rowcard">
          <span className="pn-square">
            <PIcon name="clock" size={20} />
          </span>
          <strong className="p-row-grow">{windowLabel(w)}</strong>
          <button type="button" className="p-btn p-btn-ghost p-btn-sm" onClick={() => openForm(w)}>
            Edit
          </button>
          <button type="button" className="p-btn p-btn-ghost p-btn-sm" onClick={() => void remove(w)}>
            Delete
          </button>
        </div>
      ))}
      {editing != null && (
        <div className="pn-stack">
          <div className="pn-two-col">
            <PField label="From">
              <input type="time" value={start} onChange={(e) => setStart(e.target.value)} />
            </PField>
            <PField label="To" hint="Earlier than “From” means it runs past midnight.">
              <input type="time" value={end} onChange={(e) => setEnd(e.target.value)} />
            </PField>
          </div>
          {formError && <div className="p-note">{formError}</div>}
          <div className="pn-card-head">
            <button type="button" className="p-btn p-btn-ghost p-btn-sm" onClick={() => setEditing(null)}>
              Cancel
            </button>
            <button type="button" className="p-btn p-btn-primary p-btn-sm" disabled={busy} onClick={() => void save()}>
              {busy ? 'Saving…' : editing === 'new' ? 'Add' : 'Save'}
            </button>
          </div>
        </div>
      )}
    </PCard>
  )
}

function SkillsCard() {
  const session = usePartnerSession()
  const a = availabilityStore.use()
  const current = effectiveSkills(a, session)
  const options = session.role === 'clinician' ? CLINICIAN_SKILL_OPTIONS : NURSE_SKILL_OPTIONS
  const allOptions = [...options, ...current.filter((s) => !options.includes(s))]
  const [skills, setSkills] = useState(current)

  return (
    <PCard as="section" className="pn-stack">
      <div>
        <h2 className="pn-h2">Skills &amp; Specialisations (optional)</h2>
        <p className="p-muted pn-small">
          Families are matched to you by these skills. Your rates are set by ALLCURO — see them on your{' '}
          <Link to={PR.publicProfile}>public profile</Link>.
        </p>
      </div>
      <ChipGroup options={allOptions} value={skills} onChange={setSkills} />
      <button
        type="button"
        className="p-btn p-btn-primary"
        onClick={() => {
          saveSkillsAndRates(skills, a.hourlyRate, a.dailyRate)
          toast(skills.length ? `${skills.length} skills saved` : 'Skills cleared')
        }}
      >
        Save skills
      </button>
    </PCard>
  )
}
