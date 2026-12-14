import { useState } from 'react'
import { site } from '../data/site'

import { CityPicker } from './LocationButton'
import { PinIcon } from './Icons'

/** Shown when nobody nearby fits: the desk can still take a general booking. */
export function NearbyEmpty({ city, onBook, what = 'professionals' }: { city: string; onBook?: () => void; what?: string }) {
  const [picking, setPicking] = useState(false)
  return (
    <div className="empty">
      {city ? (
        <p>
          No ALLCURO {what} in {city} yet. You can still book the service — our care desk will assign a verified
          professional.
        </p>
      ) : (
        <p>Choose your city to see ALLCURO {what} near you.</p>
      )}
      <div className="row-actions">
        {!city && (
          <button type="button" className="btn btn-primary" onClick={() => setPicking(true)}>
            <PinIcon size={16} /> Choose your city
          </button>
        )}
        {city && onBook && (
          <button type="button" className="btn btn-primary" onClick={onBook}>
            Book the service
          </button>
        )}
        <a className="btn btn-outline" href={site.phoneHref}>
          Call {site.phoneDisplay}
        </a>
      </div>
      {picking && <CityPicker current="" onClose={() => setPicking(false)} />}
    </div>
  )
}
