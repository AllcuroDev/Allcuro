import { availableAt, windowLabel } from '../state/nearby'
import { resolveVisitTime, scheduleDays, type Pro, type VisitTimeChoice } from '../state/visitTime'
import { OptionCard } from './ui'

/** "As soon as possible" or "Schedule a time" (rules in state/visitTime). */
export function VisitTimePicker({
  value,
  onChange,
  pro,
}: {
  value: VisitTimeChoice | null
  onChange: (v: VisitTimeChoice) => void
  pro?: Pro
}) {
  const days = scheduleDays()
  const freeNow = !pro || availableAt(pro, new Date())
  const upcoming = pro?.isFreelance ? pro.windows.filter((w) => w.end > new Date()).slice(0, 4) : []
  const schedule = value?.mode === 'schedule' ? value : null
  const { error } = resolveVisitTime(value, pro)

  return (
    <div className="stack-sm">
      {pro?.isFreelance && (
        <p className="avail-line">
          {upcoming.length ? `${pro.name} is available: ${upcoming.map(windowLabel).join(' · ')}` : `${pro.name} hasn’t set any free hours yet.`}
        </p>
      )}
      <OptionCard name="visit-time" compact checked={value?.mode === 'asap'} onSelect={() => freeNow && onChange({ mode: 'asap' })}>
        <span className="option-text">
          <strong>As soon as possible</strong>
          <small>{freeNow ? 'A professional reaches you in about 30–60 minutes' : `${pro?.name} isn’t free right now`}</small>
        </span>
      </OptionCard>
      <OptionCard
        name="visit-time"
        compact
        checked={value?.mode === 'schedule'}
        onSelect={() => value?.mode !== 'schedule' && onChange({ mode: 'schedule', date: '', time: '' })}
      >
        <span className="option-text">
          <strong>Schedule a time</strong>
          <small>Pick a day and the exact time you want</small>
        </span>
      </OptionCard>
      {schedule && (
        <div className="form-row">
          <label className="field">
            <span className="field-label">Date</span>
            <select className="input" value={schedule.date} onChange={(e) => onChange({ ...schedule, date: e.target.value })}>
              <option value="">Choose a day</option>
              {days.map((d) => (
                <option key={d.value} value={d.value}>
                  {d.label}
                </option>
              ))}
            </select>
          </label>
          <label className="field">
            <span className="field-label">Time</span>
            <input className="input" type="time" value={schedule.time} step={900} onChange={(e) => onChange({ ...schedule, time: e.target.value })} />
          </label>
        </div>
      )}
      {value && error && <p className="form-error">{error}</p>}
    </div>
  )
}
