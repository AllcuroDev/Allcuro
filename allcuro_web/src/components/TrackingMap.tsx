import { useEffect, useRef, useState } from 'react'
import { geocode, loadGoogleMaps, mapsConfigured, type GoogleMaps, type LatLng } from '../lib/googleMaps'

// Google map with the patient's address and the partner's live position.
// Shared by the customer's booking tracker and the partner portal's visit
// screen. The partner marker moves whenever `partner` changes (realtime GPS).

interface Props {
  /** Where the visit is. Falls back to geocoding `address` when null. */
  destination: LatLng | null
  address: string
  /** Latest partner GPS fix, or null before the first one. */
  partner: LatLng | null
  partnerLabel?: string
  className?: string
}

/* eslint-disable @typescript-eslint/no-explicit-any */
type MapState = { maps: GoogleMaps; map: any; home: any; partner: any; line: any }

/** Places / moves the markers and fits the view. */
function draw(s: MapState | null, home: LatLng | null, partner: LatLng | null, partnerLabel: string) {
  if (!s) return
  const { maps, map } = s
  if (home) {
    s.home ??= new maps.Marker({ map, title: 'Patient address', label: { text: '🏠', fontSize: '18px' } })
    s.home.setPosition(home)
  }
  if (partner) {
    s.partner ??= new maps.Marker({
      map,
      title: partnerLabel,
      zIndex: 10,
      icon: { path: maps.SymbolPath.CIRCLE, scale: 9, fillColor: '#26593b', fillOpacity: 1, strokeColor: '#fff', strokeWeight: 3 },
    })
    s.partner.setPosition(partner)
  } else if (s.partner) {
    s.partner.setMap(null)
    s.partner = null
  }
  if (home && partner) {
    s.line ??= new maps.Polyline({ map, strokeColor: '#26593b', strokeOpacity: 0.6, strokeWeight: 4, geodesic: true })
    s.line.setPath([partner, home])
    const bounds = new maps.LatLngBounds()
    bounds.extend(home)
    bounds.extend(partner)
    map.fitBounds(bounds, 56)
  } else {
    s.line?.setMap(null)
    s.line = null
    const only = partner ?? home
    if (only) {
      map.setCenter(only)
      map.setZoom(15)
    }
  }
}

export function TrackingMap({ destination, address, partner, partnerLabel = 'Partner', className = '' }: Props) {
  const el = useRef<HTMLDivElement>(null)
  const state = useRef<MapState | null>(null)
  // Geocoded from the address when no coordinates were saved with the booking.
  const [geocoded, setGeocoded] = useState<{ address: string; at: LatLng | null } | null>(null)
  const home = destination ?? (geocoded?.address === address ? geocoded.at : null)
  const [ready, setReady] = useState(false)
  const [error, setError] = useState<string | null>(mapsConfigured ? null : 'Map unavailable: Google Maps key missing from this build.')

  useEffect(() => {
    if (destination) return
    let live = true
    void geocode(address).then((at) => live && setGeocoded({ address, at }))
    return () => {
      live = false
    }
  }, [destination, address])

  // Create the map once.
  useEffect(() => {
    if (!mapsConfigured) return
    let live = true
    loadGoogleMaps()
      .then((maps) => {
        if (!live || !el.current) return
        const map = new maps.Map(el.current, {
          center: { lat: 12.9716, lng: 77.5946 },
          zoom: 13,
          disableDefaultUI: true,
          zoomControl: true,
          gestureHandling: 'cooperative',
          clickableIcons: false,
        })
        state.current = { maps, map, home: null, partner: null, line: null }
        setError(null)
        setReady(true)
      })
      .catch((e: Error) => live && setError(e.message))
    return () => {
      live = false
    }
  }, [])

  // Markers + fit whenever positions change.
  useEffect(() => {
    if (ready) draw(state.current, home, partner, partnerLabel)
  }, [ready, home, partner, partnerLabel])

  return (
    <div className={`tracking-map ${className}`}>
      <div ref={el} className="tracking-map-canvas" role="img" aria-label={`Map: ${partnerLabel} and the patient’s address`} />
      {error && <p className="tracking-map-error">{error}</p>}
    </div>
  )
}
