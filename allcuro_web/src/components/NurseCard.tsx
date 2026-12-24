import { useState } from 'react'
import { ProBookSheet } from '../booking/ProBookSheet'
import { kindLabel, lowestPrice, type Nurse } from '../data/providers'
import { site } from '../data/site'
import { inr } from '../lib/format'
import { ArrowIcon, ShieldIcon } from './Icons'
import { Link } from './Link'
import { availabilityText, listable } from '../state/nearby'
import { PartnerPhoto, Rating } from './ui'

/** An approved partner on a list: photo, qualification, tags and the admin-set "from" price. */
export function NurseCard({ nurse, serviceId }: { nurse: Nurse; serviceId?: string }) {
  const [slotOpen, setSlotOpen] = useState(false)
  const from = lowestPrice(nurse)
  return (
    <article className="nurse-card">
      <Link to={`/nurses/${nurse.id}`} className="nurse-card-main">
        <PartnerPhoto src={nurse.photo} name={nurse.name} className="nurse-photo" size={72} />
        <div className="nurse-card-text">
          <h3>
            {nurse.name} <ShieldIcon size={16} />
          </h3>
          <p>{[nurse.level || kindLabel[nurse.kind], nurse.experience ? `${nurse.experience} yrs exp` : '', nurse.city].filter(Boolean).join(' · ')}</p>
          <div className="tag-row">
            {nurse.tags.slice(0, 3).map((t) => (
              <span key={t} className="tag">
                {t}
              </span>
            ))}
          </div>
        </div>
        <Rating value={nurse.rating} count={nurse.reviews} />
      </Link>
      <div className="nurse-card-foot">
        <span className={listable(nurse) ? 'avail-dot' : 'muted'}>{availabilityText(nurse)}</span>
        <span className="nurse-from">{from != null ? `from ${inr(from)}` : 'Price on request'}</span>
        <Link to={`/nurses/${nurse.id}`} className="btn btn-outline btn-sm">
          Profile
        </Link>
        {from != null ? (
          <button type="button" className="btn btn-primary btn-sm" onClick={() => setSlotOpen(true)}>
            Book Slot <ArrowIcon size={16} />
          </button>
        ) : (
          <a className="btn btn-primary btn-sm" href={site.phoneHref}>
            Call to book
          </a>
        )}
      </div>
      {slotOpen && <ProBookSheet nurse={nurse} serviceId={serviceId} onClose={() => setSlotOpen(false)} />}
    </article>
  )
}
