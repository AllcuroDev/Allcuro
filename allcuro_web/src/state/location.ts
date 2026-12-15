import { useMemo } from 'react'
import { site } from '../data/site'
import { persistedStore } from '../lib/store'
import { supabase } from '../lib/supabase'
import { toast } from '../lib/toast'

// Saved care addresses, mirroring allcuro/lib/features/location
// (UserAddress + LocationViewModel).

export type AddressTag = 'home' | 'work' | 'parents' | 'other'

export interface UserAddress {
  id: string
  title: string
  addressLine: string
  locality: string
  arrivalTime: string
  tag: AddressTag
  /** Coordinates, when the address came from the device's location. */
  lat?: number
  lng?: number
  /** Form parts, kept so the address can be edited (houseNo + landmark make addressLine). */
  houseNo?: string
  landmark?: string
  /** City and PIN code as typed (locality above shows them too). */
  city?: string
  pincode?: string
  /** Detected location only: the neighbourhood, for pre-filling the address form. */
  area?: string
  /** True once the row lives in public.customer_addresses (id is its uuid). */
  remote?: boolean
}

/** The address's city: its own field, else the last part of the locality text. */
export function addressCity(a: Pick<UserAddress, 'city' | 'locality'>) {
  if (a.city?.trim()) return a.city.trim()
  return (
    a.locality
      .split(',')
      .map((x) => x.replace(/\b\d{6}\b/, '').trim())
      .filter(Boolean)
      .pop() ?? ''
  )
}

/** A typed, saved address a visit can go to (not the detected GPS position). */
export const isBookable = (a: UserAddress) => a.id !== 'gps' && a.id !== 'unset' && !!a.addressLine.trim() && !!addressCity(a)

/** One short line for a detected location: street (when known), area, city. */
export const shortAddress = (a: UserAddress) =>
  [a.addressLine === 'Current location' ? '' : a.addressLine.split(', ').pop(), a.locality].filter(Boolean).join(', ')

export const fullAddress = (a: UserAddress) => [a.addressLine, a.locality].filter(Boolean).join(', ')

/** Shown until the visitor adds an address or uses their location. */
export const UNSET_ADDRESS: UserAddress = {
  id: 'unset',
  title: 'Set your location',
  addressLine: 'Add your address',
  locality: '',
  arrivalTime: '',
  tag: 'other',
}

interface LocationState {
  currentId: string
  saved: UserAddress[]
  /** Owner of the `remote` rows in `saved` (null for a signed-out visitor). */
  uid?: string | null
}

// Cached in localStorage so the header renders instantly; when signed in,
// public.customer_addresses is the source of truth (load on sign-in, write through).
const store = persistedStore<LocationState>('location', { currentId: '', saved: [] })

// Older builds seeded three sample addresses; drop them from saved browsers.
const OLD_SAMPLE_LINES = new Set([
  'Flat 402, Green Glen Palms, 12th Main',
  'Sanjeevani Villa, 4th Cross, 100ft Road',
  'Prestige Tech Park, Outer Ring Road',
])
if (store.get().saved.some((a) => OLD_SAMPLE_LINES.has(a.addressLine)))
  store.set((s) => ({ ...s, saved: s.saved.filter((a) => !OLD_SAMPLE_LINES.has(a.addressLine)) }))

export function useLocation() {
  const { currentId, saved } = store.use()
  return { current: saved.find((a) => a.id === currentId) ?? saved[0] ?? UNSET_ADDRESS, saved }
}

const TITLES: Record<AddressTag, string> = { home: 'Home', work: 'Work', parents: "Parents' Home", other: 'Other' }

export interface AddressForm {
  houseNo: string
  landmark: string
  /** Area / neighbourhood. */
  locality: string
  city: string
  pincode: string
  tag: AddressTag
  /** Where the browser was when the form was pre-filled from GPS. */
  lat?: number
  lng?: number
}

const placeText = (locality: string, city: string, pincode: string) => {
  const area = locality.trim()
  const c = city.trim()
  const place = !c || area.toLowerCase().endsWith(c.toLowerCase()) ? area || c : area ? `${area}, ${c}` : c
  return [place, pincode.trim()].filter(Boolean).join(' ')
}

const composeLine = (houseNo: string, landmark: string) =>
  landmark.trim() ? `${houseNo.trim()}, ${landmark.trim()}` : houseNo.trim()

/** Form values for editing a saved address. */
export const addressForm = (a: UserAddress): AddressForm => {
  const city = addressCity(a)
  const pincode = a.pincode ?? a.locality.match(/\b\d{6}\b/)?.[0] ?? ''
  const area = a.locality
    .replace(/\b\d{6}\b/, '')
    .split(',')
    .map((x) => x.trim())
    .filter((x) => x && x.toLowerCase() !== city.toLowerCase())
    .join(', ')
  return {
    houseNo: a.houseNo ?? a.addressLine,
    landmark: a.houseNo != null ? (a.landmark ?? '') : '',
    locality: area,
    city,
    pincode,
    tag: a.tag,
  }
}

// ---- Supabase rows ----

interface AddressRow {
  id: string
  tag: AddressTag
  title: string
  house_no: string
  address_line: string
  landmark: string
  locality: string
  city: string
  pincode: string
  lat: number | null
  lng: number | null
  is_default: boolean
  created_at: string
}

const COLUMNS = 'id, tag, title, house_no, address_line, landmark, locality, city, pincode, lat, lng, is_default, created_at'

function fromRow(r: AddressRow): UserAddress {
  const area = r.locality.trim()
  const city = r.city.trim()
  const place = !city || area.toLowerCase().endsWith(city.toLowerCase()) ? area || city : area ? `${area}, ${city}` : city
  const locality = r.pincode && !place.includes(r.pincode) ? [place, r.pincode].filter(Boolean).join(' ') : place
  return {
    id: r.id,
    title: r.title || TITLES[r.tag] || 'Home',
    // address_line holds the full street line; rows written elsewhere may keep the house number apart.
    addressLine:
      r.house_no && !r.address_line.toLowerCase().includes(r.house_no.toLowerCase())
        ? [r.house_no, r.address_line].filter(Boolean).join(', ')
        : r.address_line,
    locality,
    arrivalTime: '',
    tag: r.tag,
    lat: r.lat ?? undefined,
    lng: r.lng ?? undefined,
    houseNo: r.house_no || undefined,
    landmark: r.house_no ? r.landmark : undefined,
    city: city || undefined,
    pincode: r.pincode || undefined,
    remote: true,
  }
}

/** "Indiranagar, Bengaluru 560038" → locality / city / pincode columns. */
function toRow(a: UserAddress) {
  if (a.city) {
    const f = addressForm(a)
    return {
      tag: a.tag,
      title: a.title,
      house_no: a.houseNo ?? '',
      address_line: a.addressLine,
      landmark: a.landmark ?? '',
      locality: f.locality,
      city: f.city,
      pincode: f.pincode,
      lat: a.lat ?? null,
      lng: a.lng ?? null,
    }
  }
  const pincode = a.locality.match(/\b\d{6}\b/)?.[0] ?? ''
  // The PIN code gets its own column; the area / city text keeps the rest.
  const parts = a.locality
    .split(',')
    .map((x) => x.replace(/\b\d{6}\b/, '').trim())
    .filter(Boolean)
  return {
    tag: a.tag,
    title: a.title,
    house_no: a.houseNo ?? '',
    address_line: a.addressLine,
    landmark: a.landmark ?? '',
    locality: parts.length > 1 ? parts.slice(0, -1).join(', ') : (parts[0] ?? ''),
    city: parts.length > 1 ? parts[parts.length - 1] : '',
    pincode,
    lat: a.lat ?? null,
    lng: a.lng ?? null,
  }
}

const dedupeKey = (a: Pick<UserAddress, 'addressLine' | 'locality'>) =>
  `${a.addressLine}|${a.locality}`.toLowerCase().replace(/\s+/g, ' ').trim()

/** The detected location stays on this device; everything else syncs when signed in. */
const syncable = (a: UserAddress) => a.id !== 'gps' && a.id !== 'unset'

const signedInUid = () => {
  const { uid } = store.get()
  return supabase && uid ? uid : null
}

const failed = (what: string) => toast(`Couldn’t ${what} on your account. Please try again.`, 'danger')

// Set once the visitor picks "Use current location" by hand, so a sign-in sync doesn't override it.
let gpsPicked = false

/** Loads the signed-in customer's addresses, uploading any made on this device while signed out (once). */
async function syncAddresses(uid: string) {
  if (!supabase) return
  const db = supabase
  const { data, error } = await db
    .from('customer_addresses')
    .select(COLUMNS)
    .eq('user_id', uid)
    .order('created_at', { ascending: false })
  if (error) return
  let rows = (data ?? []) as AddressRow[]

  // Local-only addresses (added while signed out, or a write that failed) go up once.
  const before = store.get()
  const known = new Set(rows.map((r) => dedupeKey(fromRow(r))))
  const pending = before.saved.filter((a) => syncable(a) && !a.remote && !known.has(dedupeKey(a)))
  const uploaded = new Set<string>()
  if (pending.length) {
    const makeDefault = !rows.some((r) => r.is_default) && pending.find((a) => a.id === before.currentId)
    const { data: added } = await db
      .from('customer_addresses')
      .insert(pending.map((a) => ({ ...toRow(a), user_id: uid, is_default: a === makeDefault })))
      .select(COLUMNS)
    if (added) {
      rows = [...(added as AddressRow[]), ...rows.map((r) => (makeDefault ? { ...r, is_default: false } : r))]
      pending.forEach((a) => uploaded.add(a.id))
    }
  }

  const remote = rows.map(fromRow)
  const def = rows.find((r) => r.is_default) ?? rows[0]
  store.set((s) => {
    const gps = s.saved.find((a) => a.id === 'gps')
    // Local addresses the upload kept (e.g. it failed) stay, so nothing is lost.
    const localLeft = s.saved.filter((a) => syncable(a) && !a.remote && !uploaded.has(a.id) && !known.has(dedupeKey(a)))
    const saved = [...(gps ? [gps] : []), ...remote, ...localLeft]
    const keep = (s.currentId === 'gps' && gpsPicked) || (!def && saved.some((a) => a.id === s.currentId))
    return { uid, saved, currentId: keep ? s.currentId : (def?.id ?? s.currentId) }
  })
}

let syncedUid: string | null = null
if (supabase) {
  supabase.auth.onAuthStateChange((event, session) => {
    const uid = session?.user.id ?? null
    if (event === 'SIGNED_OUT' || (event === 'INITIAL_SESSION' && !uid)) {
      syncedUid = null
      // Account addresses leave this browser on sign-out; this device's own stay.
      store.set((s) => {
        if (!s.uid && !s.saved.some((a) => a.remote)) return s
        const saved = s.saved.filter((a) => !a.remote)
        return { uid: null, saved, currentId: saved.some((a) => a.id === s.currentId) ? s.currentId : '' }
      })
      return
    }
    if (!uid || uid === syncedUid || (event !== 'INITIAL_SESSION' && event !== 'SIGNED_IN')) return
    syncedUid = uid
    // A cache from another account is never shown to this one.
    if (store.get().uid && store.get().uid !== uid)
      store.set((s) => ({ ...s, uid, saved: s.saved.filter((a) => !a.remote) }))
    else store.set((s) => ({ ...s, uid }))
    // Defer: auth callbacks must not await other Supabase calls.
    setTimeout(() => void syncAddresses(uid), 0)
  })
}

// ---- Add / edit / select / delete (write through when signed in) ----

export function selectAddress(id: string) {
  gpsPicked = id === 'gps'
  store.set((s) => ({ ...s, currentId: id }))
  const uid = signedInUid()
  const a = store.get().saved.find((x) => x.id === id)
  if (!uid || !supabase || !a?.remote) return
  // The default is the address bookings start with (clears the others in the database).
  void supabase
    .from('customer_addresses')
    .update({ is_default: true })
    .eq('id', id)
    .then(({ error }) => error && failed('save your default address'))
}

export function addAddress({ houseNo, landmark, locality, city, pincode, tag, lat, lng }: AddressForm) {
  const address: UserAddress = {
    id: `addr-${Date.now()}`,
    ...(lat != null && lng != null ? { lat, lng } : {}),
    title: TITLES[tag],
    addressLine: composeLine(houseNo, landmark),
    locality: placeText(locality, city, pincode),
    arrivalTime: '',
    tag,
    houseNo: houseNo.trim(),
    landmark: landmark.trim(),
    city: city.trim(),
    pincode: pincode.trim(),
  }
  gpsPicked = false
  store.set((s) => ({ ...s, currentId: address.id, saved: [address, ...s.saved] }))
  upload(address)
  return address
}

/** Inserts a local address for the signed-in customer and swaps in the saved row. */
function upload(address: UserAddress) {
  const uid = signedInUid()
  if (!uid || !supabase) return
  void supabase
    .from('customer_addresses')
    .insert({ ...toRow(address), user_id: uid, is_default: store.get().currentId === address.id })
    .select(COLUMNS)
    .single<AddressRow>()
    .then(({ data, error }) => {
      // On failure it stays local and uploads at the next sign-in.
      if (error || !data) return failed('save this address')
      const row = fromRow(data)
      store.set((s) => ({
        ...s,
        currentId: s.currentId === address.id ? row.id : s.currentId,
        saved: s.saved.map((a) => (a.id === address.id ? row : a)),
      }))
    })
}

export function editAddress(id: string, { houseNo, landmark, locality, city, pincode, tag }: AddressForm) {
  const prev = store.get().saved.find((a) => a.id === id)
  if (!prev) return
  const next: UserAddress = {
    ...prev,
    // A custom title stays; a tag-derived one follows the tag.
    title: prev.title === TITLES[prev.tag] || prev.id === 'gps' ? TITLES[tag] : prev.title,
    addressLine: composeLine(houseNo, landmark),
    locality: placeText(locality, city, pincode),
    tag,
    houseNo: houseNo.trim(),
    landmark: landmark.trim(),
    city: city.trim(),
    pincode: pincode.trim(),
  }
  // An edited detected location becomes an ordinary saved address.
  if (next.id === 'gps') next.id = `addr-${Date.now()}`
  store.set((s) => ({
    ...s,
    currentId: s.currentId === id ? next.id : s.currentId,
    saved: s.saved.map((a) => (a.id === id ? next : a)),
  }))
  if (!next.remote) return upload(next)
  if (signedInUid() && supabase)
    void supabase
      .from('customer_addresses')
      .update(toRow(next))
      .eq('id', next.id)
      .then(({ error }) => error && failed('update this address'))
}

export function deleteAddress(id: string) {
  const a = store.get().saved.find((x) => x.id === id)
  if (!a) return
  store.set((s) => {
    const saved = s.saved.filter((x) => x.id !== id)
    return { ...s, saved, currentId: s.currentId === id ? (saved[0]?.id ?? '') : s.currentId }
  })
  const uid = signedInUid()
  if (!uid || !supabase || !a.remote) return
  const db = supabase
  void db
    .from('customer_addresses')
    .delete()
    .eq('id', id)
    .then(({ error }) => {
      if (error) {
        store.set((s) => ({ ...s, saved: [...s.saved, a] }))
        return failed('remove this address')
      }
      // The next one in the list becomes the default, like the app.
      const { currentId, saved } = store.get()
      const cur = saved.find((x) => x.id === currentId)
      if (cur?.remote) void db.from('customer_addresses').update({ is_default: true }).eq('id', cur.id)
    })
}

export interface GeoPlace {
  /** House / building + street, e.g. "42, 12th Main Road" ('' when unknown). */
  street: string
  /** Neighbourhood, e.g. "Indiranagar" ('' when unknown). */
  area: string
  city: string
  /** 6-digit PIN code ('' when unknown). */
  pincode: string
}

const pin = (v: string | undefined) => (v ?? '').replace(/\s/g, '').match(/^\d{6}$/)?.[0] ?? ''

/** Street-level place from OpenStreetMap's Nominatim (no key; fine for one lookup per visit). */
async function nominatim(lat: number, lng: number): Promise<GeoPlace | null> {
  const res = await fetch(
    `https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${lat}&lon=${lng}&zoom=18&addressdetails=1&accept-language=en`,
  )
  if (!res.ok) return null
  const d = (await res.json()) as { name?: string; address?: Record<string, string> }
  const a = d.address ?? {}
  const city = a.city || a.town || a.city_district || a.village || a.county || a.state_district || a.state || ''
  const building = a.house_number || a.building || a.amenity || (d.name && d.name !== a.road ? d.name : '')
  const road = a.road || a.pedestrian || a.residential || ''
  const street = [building, road].filter(Boolean).join(', ')
  const area = [a.neighbourhood, a.suburb, a.quarter, a.city_district].find((x) => x && x !== city && x !== road) ?? ''
  return city || area || street ? { street, area, city, pincode: pin(a.postcode) } : null
}

/** Locality + city only, from a second key-less geocoder, when Nominatim is unavailable. */
async function bigDataCloud(lat: number, lng: number): Promise<GeoPlace | null> {
  const res = await fetch(
    `https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=${lat}&longitude=${lng}&localityLanguage=en`,
  )
  if (!res.ok) return null
  const d = (await res.json()) as { locality?: string; city?: string; principalSubdivision?: string; postcode?: string }
  const city = d.city || d.principalSubdivision || ''
  const area = d.locality && d.locality !== city ? d.locality : ''
  return city || area ? { street: '', area, city, pincode: pin(d.postcode) } : null
}

export async function reverseGeocode(lat: number, lng: number): Promise<GeoPlace | null> {
  for (const lookup of [nominatim, bigDataCloud]) {
    try {
      const place = await lookup(lat, lng)
      if (place) return place
    } catch {
      // try the next geocoder
    }
  }
  return null
}

/** Served city ("Delhi-NCR") matching a geocoded city name ("Gurugram"), if any. */
const CITY_ALIASES: Record<string, string[]> = {
  bengaluru: ['bengaluru', 'bangalore'],
  'delhi-ncr': ['delhi', 'gurugram', 'gurgaon', 'noida', 'ghaziabad', 'faridabad'],
  mumbai: ['mumbai', 'bombay', 'thane', 'navi mumbai'],
  hyderabad: ['hyderabad', 'secunderabad'],
}
function servedCity(name: string, served: string[]) {
  const n = name.toLowerCase()
  return served.find((c) => {
    const aliases = CITY_ALIASES[c.toLowerCase()] ?? [c.toLowerCase()]
    return aliases.some((a) => n.includes(a))
  })
}

/**
 * The browser's real location, named by reverse geocoding when it can be
 * (falls back to coordinates). Becomes the current address, and the city
 * shown to signed-out visitors when it is one we serve.
 * Throws with a readable message when location is unavailable or denied.
 */
export async function detectGpsLocation({ auto = false }: { auto?: boolean } = {}) {
  if (!('geolocation' in navigator)) throw new Error('Your browser can’t share its location. Please add the address instead.')
  const pos = await new Promise<GeolocationPosition>((resolve, reject) =>
    navigator.geolocation.getCurrentPosition(resolve, reject, { enableHighAccuracy: true, timeout: 10000, maximumAge: 300000 }),
  ).catch(() => {
    throw new Error('We couldn’t get your location. Allow location access, or add the address instead.')
  })
  const { latitude, longitude } = pos.coords
  const place = await reverseGeocode(latitude, longitude)
  const gps: UserAddress = {
    id: 'gps',
    title: 'Current Location',
    addressLine: place?.street || 'Current location',
    locality: place
      ? [[place.area, place.city].filter(Boolean).join(', '), place.pincode].filter(Boolean).join(' ')
      : `${latitude.toFixed(5)}, ${longitude.toFixed(5)}`,
    arrivalTime: '',
    tag: 'other',
    lat: latitude,
    lng: longitude,
    landmark: place?.street ?? '',
    area: place?.area ?? '',
    city: place?.city ?? '',
    pincode: place?.pincode ?? '',
  }
  if (!auto) gpsPicked = true
  store.set((s) => {
    // An automatic detection never replaces an address the customer chose (or their account default).
    const chosen = s.saved.find((a) => a.id === s.currentId && a.id !== 'gps')
    return {
      ...s,
      currentId: auto && chosen ? s.currentId : gps.id,
      saved: [gps, ...s.saved.filter((a) => a.id !== gps.id)],
    }
  })
  const city = place?.city && servedCity(place.city, site.cities)
  if (city) cityStore.set(city)
  // Short exact address for the header: "12th Main Road, Indiranagar, Bengaluru".
  detectedStore.set(shortAddress(gps))
}

let autoStarted = false
/**
 * Runs once when the site opens: finds where the visitor is, like other
 * delivery / home-service apps. It never replaces an address they chose (an
 * automatic detection keeps their selection) but pre-fills new addresses.
 * Fails quietly (they can still type one).
 */
export function autoDetectLocation() {
  if (autoStarted) return
  autoStarted = true
  detectGpsLocation({ auto: true }).catch(() => {})
}

// ---- City for signed-out visitors ----
// Before signing in a visitor only picks a city (from the admin's "Cities
// served" list, site.cities); saved addresses are shown once they sign in.

const cityStore = persistedStore<string>('city', '')

/** Area name from the last auto-detected location ("Indiranagar, Bengaluru"). */
const detectedStore = persistedStore<string>('detected', '')
export const useDetectedPlace = () => detectedStore.use()

/** The visitor's chosen city, or the first city served. */
export function useCity(fallback: string) {
  return cityStore.use() || fallback
}

export const selectCity = (city: string) => {
  cityStore.set(city)
  // A city picked by hand wins over the detected area.
  detectedStore.set('')
}

/**
 * Area + city of where the browser is now, for pre-filling a city field. Never
 * a full address: GPS is often off by a street or more. Throws when location
 * is unavailable or not allowed.
 */
export async function detectCityArea(): Promise<{ area: string; city: string }> {
  if (!('geolocation' in navigator)) throw new Error('Your browser can’t share its location.')
  const pos = await new Promise<GeolocationPosition>((resolve, reject) =>
    navigator.geolocation.getCurrentPosition(resolve, reject, { enableHighAccuracy: false, timeout: 10000, maximumAge: 600000 }),
  ).catch(() => {
    throw new Error('Location isn’t allowed. Please choose your city.')
  })
  const place = await reverseGeocode(pos.coords.latitude, pos.coords.longitude)
  if (!place?.city) throw new Error('We couldn’t tell your city from your location. Please choose it.')
  return { area: place.area.replace(/\b\d{6}\b/, '').trim(), city: place.city }
}

/** Location permission already granted (so asking won't pop a prompt)? */
export async function locationAllowed(): Promise<boolean> {
  try {
    const p = await navigator.permissions?.query({ name: 'geolocation' as PermissionName })
    return p?.state === 'granted'
  } catch {
    return false
  }
}

// ---- Typed addresses (booking forms) ----

export const EMPTY_ADDRESS: AddressForm = { houseNo: '', landmark: '', locality: '', city: '', pincode: '', tag: 'home' }

/**
 * A new address form pre-filled from the detected location (street & landmark,
 * locality, city, PIN code); the house / flat number is left for the customer.
 * EMPTY_ADDRESS when nothing was detected.
 */
export function gpsAddressForm(saved: UserAddress[]): AddressForm {
  const gps = saved.find((a) => a.id === 'gps')
  if (!gps || gps.lat == null || !gps.city) return EMPTY_ADDRESS
  return {
    houseNo: '',
    landmark: gps.landmark ?? '',
    locality: gps.area ?? '',
    city: gps.city,
    pincode: gps.pincode ?? '',
    tag: 'home',
    lat: gps.lat,
    lng: gps.lng,
  }
}

/** The pre-filled form for a new address (from GPS when known). */
export function useGpsAddressForm() {
  const { saved } = store.use()
  return useMemo(() => gpsAddressForm(saved), [saved])
}

/** Fills in a new-address form from the browser's location now (asks for permission if needed). */
export async function detectAddressForm(): Promise<AddressForm> {
  await detectGpsLocation()
  const form = gpsAddressForm(store.get().saved)
  if (!form.city) throw new Error('We couldn’t read an address from your location. Please type it.')
  return form
}

/** True while the form is still blank (so a late GPS result may fill it). */
export const isBlankAddress = (f: AddressForm) => !f.houseNo && !f.landmark && !f.locality && !f.city && !f.pincode

/** What's missing from an address form, or '' when it's complete. Street & landmark and locality are optional. */
export function addressFormError(f: AddressForm) {
  if (!f.houseNo.trim()) return 'Please enter the flat / house number and building.'
  if (!f.city.trim()) return 'Please enter the city.'
  if (!/^\d{6}$/.test(f.pincode.trim())) return 'Please enter the 6-digit PIN code.'
  return ''
}

/** The address a booking goes to: the selected one if it's a full typed address, else the first such. */
export function pickBookingAddress(current: UserAddress, saved: UserAddress[]): UserAddress | null {
  return isBookable(current) ? current : (saved.find(isBookable) ?? null)
}
