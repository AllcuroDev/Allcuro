import { useState } from 'react'
import { Link } from '../../components/Link'
import { toast } from '../../lib/toast'
import { PR } from '../routes'
import { usePartnerSession } from '../session'
import { ChipGroup, PBody, PCard, PIcon, PPageHead, Toggle } from '../ui'
import { CLINICIAN_SKILL_OPTIONS, NURSE_SKILL_OPTIONS } from './data'
import {
  TIME_SLOTS,
  dayLabel,
  isFullTime,
  readAvailability,
  saveAvailability,
  upcomingDates,
  type FreelanceAvailability,
  type TimeSlot,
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
        subtitle={fullTime ? 'ALLCURO sets your full-time shifts' : 'Choose the dates and times you can take visits'}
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
    toast(v ? 'You are taking visits on the dates you picked.' : 'Paused — you won’t be assigned new visits.', v ? 'success' : 'info')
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
        <span className="p-muted pn-small">{a.isOnDuty ? 'ALLCURO assigns nearby visits on your open dates.' : 'Turn on to get visits on your open dates.'}</span>
      </div>
      <Toggle checked={a.isOnDuty} onChange={(v) => void toggleDuty(v)} label="Taking visits" />
    </PCard>
  )
}

/** Next 30 days as a strip; tap a date, then the time slots you're free. Saves as you tap. */
function FreelanceScheduleCard() {
  const session = usePartnerSession()
  const saved = readAvailability(session)
  const dates = upcomingDates()
  const [selected, setSelected] = useState(dates[0])
  const slots = saved[selected] ?? []
  const openDays = Object.keys(saved).length

  const update = (date: string, next: TimeSlot[]) => {
    const all: FreelanceAvailability = { ...saved }
    if (next.length) all[date] = TIME_SLOTS.map((t) => t.key).filter((k) => next.includes(k))
    else delete all[date]
    saveAvailability(all)
  }
  const toggle = (k: TimeSlot) => update(selected, slots.includes(k) ? slots.filter((x) => x !== k) : [...slots, k])
  const wholeDay = slots.length === TIME_SLOTS.length

  return (
    <PCard as="section" className="pn-stack">
      <div>
        <h2 className="pn-h2">Dates &amp; times you’re free</h2>
        <p className="p-muted pn-small">
          Block your dates in advance — ALLCURO assigns nearby visits only in these slots.{' '}
          {openDays ? `${openDays} day${openDays === 1 ? '' : 's'} open in the next 30 days.` : 'No dates open yet.'}
        </p>
      </div>
      <div className="pn-datestrip" role="listbox" aria-label="Pick a date">
        {dates.map((d) => {
          const l = dayLabel(d)
          const count = saved[d]?.length ?? 0
          return (
            <button
              key={d}
              type="button"
              role="option"
              aria-selected={d === selected}
              aria-label={`${l.long}${count ? `, ${count} slot${count === 1 ? '' : 's'} open` : ''}`}
              className={`pn-datechip ${d === selected ? 'is-selected' : ''} ${count ? 'is-open' : ''}`}
              onClick={() => setSelected(d)}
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
        <button type="button" className="p-btn p-btn-ghost p-btn-sm" onClick={() => update(selected, wholeDay ? [] : TIME_SLOTS.map((t) => t.key))}>
          {wholeDay ? 'Clear day' : 'Whole day'}
        </button>
      </div>
      <div className="pn-timeslots" role="group" aria-label={`Time slots on ${dayLabel(selected).long}`}>
        {TIME_SLOTS.map((t) => {
          const on = slots.includes(t.key)
          return (
            <button key={t.key} type="button" aria-pressed={on} className={`pn-timeslot ${on ? 'is-on' : ''}`} onClick={() => toggle(t.key)}>
              <strong>{t.label}</strong>
              <span>{t.time}</span>
            </button>
          )
        })}
      </div>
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
  const valid = skills.length > 0

  return (
    <PCard as="section" className="pn-stack">
      <div>
        <h2 className="pn-h2">Skills &amp; Specialisations</h2>
        <p className="p-muted pn-small">
          Families are matched to you by these skills. Your rates are set by ALLCURO — see them on your{' '}
          <Link to={PR.publicProfile}>public profile</Link>.
        </p>
      </div>
      <ChipGroup options={allOptions} value={skills} onChange={setSkills} />
      <button
        type="button"
        className="p-btn p-btn-primary"
        disabled={!valid}
        onClick={() => {
          saveSkillsAndRates(skills, a.hourlyRate, a.dailyRate)
          toast(`${skills.length} skills saved`)
        }}
      >
        Save skills
      </button>
      {skills.length === 0 && <span className="p-field-error">Select at least one skill.</span>}
    </PCard>
  )
}
