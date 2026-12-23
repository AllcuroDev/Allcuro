import { subsOf, type DoctorCatalogService, type ServicePicks } from './doctorServices'

/** Tick-list of services; a ticked service with areas opens its areas (several can be ticked). */
export function DoctorServicePicker({
  catalog,
  value,
  onChange,
}: {
  catalog: DoctorCatalogService[]
  value: ServicePicks
  onChange: (next: ServicePicks) => void
}) {
  const toggle = (id: string) => {
    const next = { ...value }
    if (id in next) delete next[id]
    else next[id] = []
    onChange(next)
  }
  const toggleSub = (id: string, sub: string) => {
    const cur = value[id] ?? []
    onChange({ ...value, [id]: cur.includes(sub) ? cur.filter((x) => x !== sub) : [...cur, sub] })
  }
  return (
    <ul className="ds-list">
      {catalog.map((s) => {
        const on = s.id in value
        const subs = subsOf(s)
        return (
          <li key={s.id} className={on ? 'is-on' : ''}>
            <label className="ds-service">
              <input type="checkbox" checked={on} onChange={() => toggle(s.id)} />
              <span>
                <strong>{s.name}</strong>
                {subs.length > 0 && <small>{on ? 'Tick the areas you take' : `${subs.length} areas of specialisation`}</small>}
              </span>
            </label>
            {on && subs.length > 0 && (
              <div className="ds-subs">
                {subs.map((x) => (
                  <label key={x.id} className="ds-sub">
                    <input type="checkbox" checked={(value[s.id] ?? []).includes(x.id)} onChange={() => toggleSub(s.id, x.id)} />
                    <span>
                      {x.name}
                      {x.detail && <small>{x.detail}</small>}
                    </span>
                  </label>
                ))}
              </div>
            )}
          </li>
        )
      })}
    </ul>
  )
}
