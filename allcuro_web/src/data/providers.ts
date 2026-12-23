// Nurses, doctors, physiotherapists, caregivers, care centres and rentable
// equipment. Only partners an admin has approved appear here: state/content.ts
// fills these live arrays from public.partners_public,
// public.partner_offerings_public (admin-set prices) and public.equipment.

export interface ShiftOption {
  /** public.partner_offerings_public id — what checkout sends as `offeringId`. */
  offeringId: string
  label: string
  /** 'per visit', 'per shift', 'per day', 'per month' */
  unit: string
  serviceId?: string
  /** Price before discount. */
  mrp: number
  /** Price the customer pays, after the admin's discount. */
  price: number
  available: boolean
  /** Sub-services (areas of specialisation) ticked under this service; empty = all of them. */
  subServiceIds?: string[]
}

export type PartnerKind = 'nurse' | 'doctor' | 'physiotherapist' | 'caregiver'

/** A freelancer's availability window (public.partner_availability_public). */
export interface AvailabilityWindow {
  start: Date
  end: Date
}

export interface Nurse {
  /** URL slug. */
  id: string
  /** public.partners id. */
  partnerId: string
  kind: PartnerKind
  name: string
  /** Empty until the partner uploads a photo: show initials instead. */
  photo: string
  allcuroId: string
  level: string
  experience: number
  city: string
  languages: string[]
  tags: string[]
  /** null until the first review. */
  rating: number | null
  reviews: number
  highlights: string[]
  bio: string
  shifts: ShiftOption[]
  /** Catalog services this partner offers. */
  serviceIds: string[]
  employment: 'Freelance' | 'Full-time' | 'Part-time' | 'Live-in'
  /** partners.is_available — the partner's duty switch. */
  available: boolean
  /** public.city_key(city): customers only see partners in their own city. */
  cityKey: string
  /** Freelancers are shown only inside their availability windows. */
  isFreelance: boolean
  /** Upcoming windows (freelancers), soonest first. */
  windows: AvailabilityWindow[]
}

export interface Centre {
  id: string
  partnerId: string
  name: string
  type: string
  locality: string
  city: string
  photo: string
  photos: string[]
  photoCount: number
  rating: number | null
  reviews: number
  since: number | null
  licence: string
  staffRatio: string
  /** Daily price before discount; null until the admin sets prices. */
  mrpPerDay: number | null
  pricePerDay: number | null
  pricePerMonth: number | null
  discountPercent: number
  bedsLeft: number
  services: string[]
  roomTypes: string[]
  about: string
  /** partners.is_available — the centre's "Accepting new placements" switch. */
  available: boolean
  /** public.city_key(city). */
  cityKey: string
}

export interface Equipment {
  id: string
  name: string
  category: string
  photo: string
  description: string
  features: string[]
  /** Daily rate before discount. */
  mrpPerDay: number
  perDay: number
  perMonth: number
  discountPercent: number
  deposit: number
  condition: string
  availableIn: string
  inStock: boolean
}

export const nurses: Nurse[] = []

/** Filters on the nurses list, matched against kind, `level` and `tags` (as in nurses_list_screen.dart). */
export const nurseFilters: { label: string; match: string[] }[] = [
  { label: 'All', match: [] },
  { label: 'Nurses', match: ['kind:nurse'] },
  { label: 'Doctors', match: ['kind:doctor'] },
  { label: 'Physiotherapists', match: ['kind:physiotherapist'] },
  { label: 'Caregivers', match: ['kind:caregiver'] },
  { label: 'Elderly Care', match: ['Elderly', 'Bed Bath', 'Mobility', 'Attendant'] },
  { label: 'Post-Op Recovery', match: ['Post-Op', 'Wound', 'Injections'] },
  { label: 'ICU / Critical Care', match: ['Critical', 'ICU', 'Ventilator', 'Tracheostomy'] },
  { label: 'Palliative', match: ['Palliative'] },
  { label: 'Pediatric', match: ['Mother & Baby', 'Midwife'] },
]

export const centres: Centre[] = []

export const equipment: Equipment[] = []

/** Categories present in the loaded equipment catalog. */
export const equipmentCategories: string[] = []

/** "From" price for a partner's card: the lowest price the admin has set. null until priced. */
export const lowestPrice = (n: Pick<Nurse, 'shifts'>) =>
  n.shifts.length ? Math.min(...n.shifts.map((s) => s.price)) : null

/** Customer-facing title for a partner kind. */
export const kindLabel: Record<PartnerKind, string> = {
  nurse: 'Nurse',
  doctor: 'Doctor',
  physiotherapist: 'Physiotherapist',
  caregiver: 'Caregiver',
}

/** Partner kinds that can do a category's services when they haven't picked services explicitly. */
const kindsFor: Record<string, PartnerKind[]> = {
  'Nursing Care': ['nurse'],
  'Elder Care': ['nurse', 'caregiver'],
  'Mother & Baby Care': ['nurse', 'caregiver'],
  Physiotherapy: ['physiotherapist'],
  'Doctor Care': ['doctor'],
  Caregivers: ['caregiver'],
}

/** Approved partners who offer this service: priced it on their profile, or are the right kind and haven't narrowed their list. */
export const canServe = (n: Pick<Nurse, 'serviceIds' | 'kind'>, s: { id: string; category: string; alsoIn?: string[] }) =>
  n.serviceIds.includes(s.id) ||
  (n.serviceIds.length === 0 && [s.category, ...(s.alsoIn ?? [])].some((c) => (kindsFor[c] ?? []).includes(n.kind)))

/** Does the partner take this sub-service of the service (ticked it, or ticked none = all)? */
export const coversSub = (n: Pick<Nurse, 'shifts'>, serviceId: string, subId: string | undefined) => {
  if (!subId) return true
  const ticked = n.shifts.find((s) => s.serviceId === serviceId)?.subServiceIds ?? []
  return ticked.length === 0 || ticked.includes(subId)
}

export const nurseById = (id: string | null | undefined) => nurses.find((n) => n.id === id)
export const centreById = (id: string | null | undefined) => centres.find((c) => c.id === id)
export const equipmentById = (id: string | null | undefined) => equipment.find((e) => e.id === id)
