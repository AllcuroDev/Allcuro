// Loads the Google Maps JavaScript API once (key from GOOGLE_MAPS_API_KEY, see
// vite.config.ts). Copied from allcuro_web/src/lib/googleMaps.ts; used by the
// admin's order map and Live Shifts map. Typed loosely: we only touch a few classes.

const KEY = (import.meta.env.GOOGLE_MAPS_API_KEY as string) ?? ''

export const mapsConfigured = KEY !== ''

/* eslint-disable @typescript-eslint/no-explicit-any */
export type GoogleMaps = any

declare global {
  interface Window {
    google?: { maps?: GoogleMaps }
    __allcuroMapsReady?: () => void
  }
}

let loading: Promise<GoogleMaps> | null = null

export function loadGoogleMaps(): Promise<GoogleMaps> {
  if (window.google?.maps) return Promise.resolve(window.google.maps)
  if (!KEY) return Promise.reject(new Error('Google Maps key missing from this build (GOOGLE_MAPS_API_KEY).'))
  loading ??= new Promise((resolve, reject) => {
    window.__allcuroMapsReady = () => resolve(window.google!.maps)
    const s = document.createElement('script')
    s.src = `https://maps.googleapis.com/maps/api/js?key=${encodeURIComponent(KEY)}&callback=__allcuroMapsReady&loading=async&v=weekly`
    s.async = true
    s.onerror = () => {
      loading = null
      reject(new Error('Could not load Google Maps. Check your connection.'))
    }
    document.head.appendChild(s)
  })
  return loading
}

export interface LatLng {
  lat: number
  lng: number
}

/** Geocodes an address once per page load (for bookings saved without coordinates). */
const geocodeCache = new Map<string, Promise<LatLng | null>>()
export function geocode(address: string): Promise<LatLng | null> {
  const key = address.trim().toLowerCase()
  if (!key) return Promise.resolve(null)
  let hit = geocodeCache.get(key)
  if (!hit) {
    hit = loadGoogleMaps()
      .then(
        (maps) =>
          new Promise<LatLng | null>((resolve) => {
            new maps.Geocoder().geocode({ address, region: 'in' }, (results: any[] | null, status: string) => {
              const loc = status === 'OK' ? results?.[0]?.geometry?.location : null
              resolve(loc ? { lat: loc.lat(), lng: loc.lng() } : null)
            })
          }),
      )
      .catch(() => null)
    geocodeCache.set(key, hit)
  }
  return hit
}

/** Straight-line distance in metres. */
export function distanceMeters(a: LatLng, b: LatLng) {
  const R = 6371e3
  const rad = (d: number) => (d * Math.PI) / 180
  const dLat = rad(b.lat - a.lat)
  const dLng = rad(b.lng - a.lng)
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2
  return 2 * R * Math.asin(Math.sqrt(h))
}

/** Google Maps directions link (opens the app on phones). */
export const directionsUrl = (to: LatLng | string) =>
  `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(typeof to === 'string' ? to : `${to.lat},${to.lng}`)}&travelmode=driving`
