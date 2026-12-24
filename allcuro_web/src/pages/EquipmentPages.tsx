import { useState } from 'react'
import { EquipmentPhoto } from '../components/EquipmentPhoto'
import { PageHead } from '../components/ui'
import { equipment, equipmentById, equipmentCategories } from '../data/providers'
import { inr } from '../lib/format'
import { navigate, useQuery } from '../router'
import { RentSheet } from '../booking/RentSheet'

/** Medical equipment on rent (the app's EquipmentScreen). */
export function EquipmentPage() {
  const [category, setCategory] = useState<string | null>(null)
  const list = category ? equipment.filter((e) => e.category === category) : equipment
  // `?rent=<id>`: that item's plan & delivery sheet is open (Back closes it).
  const rentId = useQuery('rent')
  const renting = equipmentById(rentId)
  const openRent = (id: string) => navigate(`/equipment?rent=${encodeURIComponent(id)}`, { replace: !!rentId })
  const closeRent = () => navigate('/equipment', { replace: true })

  return (
    <div className="container page">
      <PageHead back="/" title="Medical Equipment" subtitle="Hospital-grade, sanitised & delivered to your home" />
      <div className="chip-row filter-row" role="group" aria-label="Filter equipment">
        <button
          type="button"
          className={`chip ${!category ? 'is-active' : ''}`}
          aria-pressed={!category}
          onClick={() => setCategory(null)}
        >
          All
        </button>
        {equipmentCategories.map((c) => (
          <button
            key={c}
            type="button"
            className={`chip ${category === c ? 'is-active' : ''}`}
            aria-pressed={category === c}
            onClick={() => setCategory(c)}
          >
            {c}
          </button>
        ))}
      </div>
      <div className="card-grid">
        {list.map((e) => (
          <article key={e.id} className="place-card">
            <div className="place-photo">
              <EquipmentPhoto e={e} />
              <span className="place-badge">{e.condition}</span>
              {e.discountPercent > 0 && <span className="place-urgent">{Math.round(e.discountPercent)}% off</span>}
            </div>
            <div className="place-body">
              <span className="muted small">{e.category}</span>
              <h3>{e.name}</h3>
              {e.description && <p className="muted small">{e.description}</p>}
              <p className="place-price">
                {e.discountPercent > 0 && <s className="muted">{inr(e.mrpPerDay)}</s>} <strong>{inr(e.perDay)}</strong> / day ·{' '}
                {inr(e.perMonth)} / month
              </p>
              <div className="place-row">
                <span className="muted small">Deposit {inr(e.deposit)} (refundable)</span>
                {e.inStock ? (
                  <button type="button" className="btn btn-primary btn-sm" onClick={() => openRent(e.id)}>
                    Rent
                  </button>
                ) : (
                  <span className="muted small">Out of stock</span>
                )}
              </div>
            </div>
          </article>
        ))}
        {renting && <RentSheet key={renting.id} item={renting} onClose={closeRent} />}
        {!list.length && (
          <p className="empty">
            {category ? `Nothing listed under ${category} yet — call us and we’ll source it.` : 'No equipment is listed yet — call us and we’ll source it.'}
          </p>
        )}
      </div>
    </div>
  )
}
