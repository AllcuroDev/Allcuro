import { digitsOnly } from '../lib/format'
import { confirmOtp, requestOtp, signOut } from '../lib/phoneAuth'
import { persistedStore } from '../lib/store'
import { supabase } from '../lib/supabase'
import type { RegistryRecord } from './auth/data'

// Partner (nurse / clinician / centre) session — the web twin of the partner
// app's AuthSession + AuthViewModel (allcuro_partner/lib/features/auth).
//
// Sign-in is real phone OTP through Supabase Auth (lib/phoneAuth.ts). Each role
// a partner signs up for is one row in public.partners (unique per user +
// role). Every change here is written to that row; the row's status is the
// truth for approval — only an admin can move a partner to verified (approved),
// site visit, rejected or suspended (enforced by the partners_guard trigger).
// The local store is a cache so the portal renders instantly.

export type ProviderRole = 'nurse' | 'clinician' | 'centre'

/** A clinician is a doctor (NMC register) or a physiotherapist (certificate only). Also partners.kind. */
export type ClinicianProfession = 'doctor' | 'physiotherapist'

export const PROFESSION_LABEL: Record<ClinicianProfession, string> = { doctor: 'Doctor', physiotherapist: 'Physiotherapist' }

/** Freelance or full-time — picked by nurses, doctors and physios right after the role, before KYC. */
export type Engagement = 'freelance' | 'fullTime'

/** Also the value stored in partners.employment_type. */
export const ENGAGEMENT_LABEL: Record<Engagement, string> = { freelance: 'Freelance', fullTime: 'Full-time' }

const engagementFrom = (v: unknown): Engagement | null => {
  const n = typeof v === 'string' ? v.trim().toLowerCase() : ''
  return n === 'freelance' ? 'freelance' : n === 'fulltime' || n === 'full-time' ? 'fullTime' : null
}

/** incomplete → onboarding (setup hub) → underReview → verified (live, approved by admin). */
export type NurseVerificationStatus = 'incomplete' | 'onboarding' | 'underReview' | 'verified' | 'rejected' | 'suspended'

/** incomplete → onboarding → pendingReview → siteVisitScheduled → verified. */
export type CentreVerificationStatus =
  | 'incomplete'
  | 'onboarding'
  | 'pendingReview'
  | 'siteVisitScheduled'
  | 'verified'
  | 'rejected'
  | 'suspended'

/** Registration (checked with the council register) + Aadhaar KYC done before the sign-up wizard (identity/data/verified_identity.dart). */
export interface VerifiedIdentity {
  fullName: string
  dob: string // ISO date, '' when not known yet
  gender: string
  address: string
  aadhaarLast4: string
  registrationLabel: string
  registrationNumber: string
  council: string
  qualification: string
  /** Clinicians only: 'Doctor' | 'Physiotherapist'. */
  profession?: string
  /** What the NRTS / NMC register returned — shown to the admin during review. */
  registry?: RegistryRecord
}

export interface PartnerSession {
  isLoggedIn: boolean
  phone: string
  role: ProviderRole | null
  /** Doctor or physiotherapist, for the clinician role (picked on the role screen). */
  clinicianProfession: ClinicianProfession | null
  /** Freelance / full-time per visit-based role; missing until picked. */
  engagement: Partial<Record<ProviderRole, Engagement>>
  nurseStatus: NurseVerificationStatus
  clinicianStatus: NurseVerificationStatus
  centreStatus: CentreVerificationStatus
  nurseIdentity: VerifiedIdentity | null
  clinicianIdentity: VerifiedIdentity | null
  /** Display name — filled in by the sign-up wizards (centre name for a centre). */
  name: string
  /** Bank / UPI payout details saved from the bank account screen. */
  bank: {
    holder: string
    account: string
    ifsc: string
    bankName: string
    /** Same keys as the app's BankAccountInfo ('Savings Account' | 'Current Account'). */
    accountType?: string
    pan?: string
    upi?: string
  } | null
  /** Free-form per-role sign-up answers saved by the wizards (skills, city, beds…). */
  signup: Record<string, unknown>
  /** Note from the admin, shown when a profile is rejected or suspended. */
  adminNote: string
  /** public.partners ids, per role. */
  partnerIds: Partial<Record<ProviderRole, string>>
  /** Admin-maintained fields of the active role's row (read-only for the partner). */
  photoUrl: string | null
  rating: number | null
  reviewCount: number
  /** ISO timestamp of the centre's site visit, once an admin schedules it. */
  siteVisitAt: string | null
  /** partners.is_available — "Taking visits" / "Paused" (null until loaded). */
  isAvailable?: boolean | null
  /** partners.is_active is false: ALLCURO turned the profile off (hidden, no new bookings). */
  adminOff?: boolean
  /** partners.city is blank: nobody can see the partner (customers only see partners in their city). */
  cityMissing?: boolean
}

const initial: PartnerSession = {
  isLoggedIn: false,
  phone: '',
  role: null,
  clinicianProfession: null,
  engagement: {},
  nurseStatus: 'incomplete',
  clinicianStatus: 'incomplete',
  centreStatus: 'incomplete',
  nurseIdentity: null,
  clinicianIdentity: null,
  name: '',
  bank: null,
  signup: {},
  adminNote: '',
  partnerIds: {},
  photoUrl: null,
  rating: null,
  reviewCount: 0,
  siteVisitAt: null,
}

export const partnerSession = persistedStore<PartnerSession>('partner.session', initial)
export const usePartnerSession = () => partnerSession.use()

export const usesNurseShell = (role: ProviderRole | null) => role === 'nurse' || role === 'clinician'

/** Status of whichever visit-based role (nurse or clinician) is active. */
export const practitionerStatus = (s: PartnerSession): NurseVerificationStatus =>
  s.role === 'clinician' ? s.clinicianStatus : s.nurseStatus

export const practitionerIdentity = (s: PartnerSession): VerifiedIdentity | null =>
  s.role === 'clinician' ? s.clinicianIdentity : s.nurseIdentity

export const activeEngagement = (s: PartnerSession): Engagement | null => (s.role ? (s.engagement?.[s.role] ?? null) : null)

/** Doctor unless the partner picked physiotherapist (older sessions predate the choice). */
export const activeProfession = (s: PartnerSession): ClinicianProfession => s.clinicianProfession ?? 'doctor'

/** Nurses, doctors and physios pick freelance / full-time before KYC. Partners who finished KYC before this step existed skip it. */
export const engagementPending = (s: PartnerSession) => usesNurseShell(s.role) && !activeEngagement(s) && practitionerIdentity(s) == null

/** "Nurse", "Doctor", "Physiotherapist" or "Care centre". */
export const roleLabel = (s: PartnerSession) =>
  s.role === 'nurse' ? 'Nurse' : s.role === 'clinician' ? PROFESSION_LABEL[activeProfession(s)] : s.role === 'centre' ? 'Care centre' : 'Partner'

export const identityPending = (s: PartnerSession) =>
  usesNurseShell(s.role) && practitionerIdentity(s) == null

export const signupIncomplete = (s: PartnerSession) =>
  s.role === 'centre'
    ? s.centreStatus === 'incomplete'
    : s.role
      ? practitionerStatus(s) === 'incomplete'
      : false

export class PartnerAuthError extends Error {}

// ---------------------------------------------------------------- DB mapping

type DbStatus = 'incomplete' | 'onboarding' | 'under_review' | 'site_visit_scheduled' | 'approved' | 'rejected' | 'suspended'

const toDbStatus = (st: NurseVerificationStatus | CentreVerificationStatus): DbStatus =>
  (
    ({
      incomplete: 'incomplete',
      onboarding: 'onboarding',
      underReview: 'under_review',
      pendingReview: 'under_review',
      siteVisitScheduled: 'site_visit_scheduled',
      verified: 'approved',
      rejected: 'rejected',
      suspended: 'suspended',
    }) as const
  )[st]

function fromDbStatus(st: DbStatus, centre: true): CentreVerificationStatus
function fromDbStatus(st: DbStatus, centre: false): NurseVerificationStatus
function fromDbStatus(st: DbStatus, centre: boolean): NurseVerificationStatus | CentreVerificationStatus {
  switch (st) {
    case 'under_review':
      return centre ? 'pendingReview' : 'underReview'
    case 'site_visit_scheduled':
      return centre ? 'siteVisitScheduled' : 'underReview'
    case 'approved':
      return 'verified'
    default:
      return st
  }
}

interface PartnerRow {
  id: string
  role: ProviderRole
  kind?: string
  status: DbStatus
  display_name: string
  admin_note: string
  identity: Partial<VerifiedIdentity> | null
  bank: PartnerSession['bank']
  details: Record<string, unknown> | null
  photo_url?: string | null
  rating?: number | string | null
  review_count?: number | null
  site_visit_at?: string | null
  is_available?: boolean | null
  is_active?: boolean | null
  city?: string | null
}

const ROW_COLUMNS = 'id, role, kind, status, display_name, admin_note, identity, bank, details, photo_url, rating, review_count, site_visit_at, is_available, is_active, city'

/** The admin-maintained, read-only bits of a row. */
const rowExtras = (r: PartnerRow) => ({
  photoUrl: r.photo_url ?? null,
  rating: r.rating == null ? null : Number(r.rating),
  reviewCount: r.review_count ?? 0,
  siteVisitAt: r.site_visit_at ?? null,
  isAvailable: r.is_available ?? null,
  adminOff: r.status === 'approved' && r.is_active === false,
  cityMissing: r.city != null && !r.city.trim() && r.status !== 'incomplete',
})

const kindFor = (s: PartnerSession, role: ProviderRole, identity: VerifiedIdentity | null) =>
  role === 'centre'
    ? 'centre'
    : role === 'nurse'
      ? 'nurse'
      : (s.clinicianProfession ?? (identity?.profession?.toLowerCase() === 'physiotherapist' ? 'physiotherapist' : 'doctor'))

const str = (v: unknown) => (typeof v === 'string' ? v : '')
const strs = (v: unknown) => (Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : [])

/**
 * Keys the portal used to keep in partners.details before the centre_rooms /
 * centre_staff / centre_equipment tables existed. They are never written back
 * (the tables are the truth now) and are dropped from the cached bag.
 */
const MOVED_DETAIL_KEYS = ['rooms', 'staff', 'equipment']
const withoutMovedKeys = (g: Record<string, unknown>) => {
  if (!MOVED_DETAIL_KEYS.some((k) => k in g)) return g
  const next = { ...g }
  for (const k of MOVED_DETAIL_KEYS) delete next[k]
  return next
}

/**
 * Each role's status as last read from the database. The sign-up answers seed
 * the public-profile columns only while the row is still in sign-up
 * ('incomplete'); after that the public profile page (and the app) own them,
 * so incidental saves (documents, bank, availability) never overwrite edits.
 */
const dbStatus: Partial<Record<ProviderRole, DbStatus>> = {}

/** Bank details saved on this device and not yet written, per role. */
const pendingBank: Partial<Record<ProviderRole, PartnerSession['bank']>> = {}

/** The row for `role`, built from the session (the wizard bag holds most answers). */
function rowFor(s: PartnerSession, role: ProviderRole) {
  const seed = !s.partnerIds[role] || dbStatus[role] === 'incomplete'
  const identity = role === 'clinician' ? s.clinicianIdentity : role === 'nurse' ? s.nurseIdentity : null
  const status = role === 'centre' ? s.centreStatus : role === 'clinician' ? s.clinicianStatus : s.nurseStatus
  const engagement = role === 'centre' ? null : (s.engagement?.[role] ?? null)
  const bag = withoutMovedKeys(s.signup)
  const g = engagement ? { ...bag, engagement } : bag
  const base = {
    role,
    kind: kindFor(s, role, identity),
    status: toDbStatus(status),
    display_name: s.name,
    // partners.phone is filled by the database from the login number.
    city: str(g.city),
    address: str(g.address) || identity?.address || '',
    // partners.bank is written only by saveBank (below): the cached copy may
    // be older than one saved from the app.
    ...(pendingBank[role] !== undefined ? { bank: pendingBank[role] } : {}),
    details: g,
  }
  if (role === 'centre') {
    // Like the app's PartnerRemote.save: the sign-up answers seed the public
    // columns once, when the row is created. After that the public profile and
    // listing pages own them (city, type, ratio, room types, accepting
    // placements…), so later saves (bank, documents, submit) never overwrite
    // their edits. total_beds / beds_available follow centre_rooms (DB trigger).
    if (!seed) {
      const { city: _city, address: _address, ...rest } = base
      void _city
      void _address
      return rest
    }
    return {
      ...base,
      centre_type: str(g.centreType),
      headline: str(g.centreType),
      year_established: Number(g.yearEstablished) || null,
      email: str(g.businessEmail),
      experience_years: Number(g.experienceYears) || 0,
    }
  }
  const registration = {
    registration_number: identity?.registrationNumber ?? str(g.registrationNumber),
    council: identity?.council ?? str(g.council),
    previous_employer: str(g.previousEmployer),
    // Only the last 4 Aadhaar digits are stored; the card photo is in details.documents.
    identity: identity ?? {},
  }
  if (!seed) {
    // Public-profile columns (city, headline, skills, experience, employment
    // type…) belong to the public profile page once sign-up is done.
    const { city: _city, ...rest } = base
    void _city
    return { ...rest, ...registration }
  }
  return {
    ...base,
    ...registration,
    qualification: identity?.qualification || str(g.qualification),
    headline: identity?.qualification || str(g.qualification),
    experience_years: Number(g.experienceYears) || 0,
    employment_type: engagement ? ENGAGEMENT_LABEL[engagement] : str(g.employmentType) || 'Full-time',
    specialisations: strs(g.specialisations),
    skills: strs(g.skills),
  }
}

/**
 * The details bag to write: what's in the database merged with the portal's
 * (and details.documents one level deeper) — like the app's PartnerRemote.save
 * — so answers and documents saved from the app are never dropped.
 */
function mergeDetails(current: Record<string, unknown> | null | undefined, next: Record<string, unknown>) {
  const cur = current ?? {}
  const merged: Record<string, unknown> = { ...cur, ...next }
  const docs = (v: unknown) => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : {})
  if ('documents' in cur || 'documents' in next) merged.documents = { ...docs(cur.documents), ...docs(next.documents) }
  return merged
}

let pushChain: Promise<unknown> = Promise.resolve()

/**
 * Upserts the active role's row. Serialised so quick successive edits land in
 * order. By default errors are logged, not thrown, so the portal keeps working
 * from the cache; `strict` rejects instead (for steps that must reach the DB).
 */
function push(role: ProviderRole | null = partnerSession.get().role, strict = false): Promise<unknown> {
  if (!role || !supabase) return pushChain
  const db = supabase
  const run = pushChain.then(async () => {
    const { data: auth } = await db.auth.getSession()
    const userId = auth.session?.user.id
    if (!userId) {
      if (strict) throw new PartnerAuthError('Your session has expired. Please log in again.')
      return
    }
    const s = partnerSession.get()
    const { data: existing, error: readError } = await db
      .from('partners')
      .select('details')
      .eq('user_id', userId)
      .eq('role', role)
      .maybeSingle<{ details: Record<string, unknown> | null }>()
    if (readError) {
      console.warn('Partner profile not saved:', readError.message)
      if (strict) throw new PartnerAuthError(`Could not save your profile: ${readError.message}`)
      return
    }
    const row = rowFor(s, role)
    const sentBank = pendingBank[role]
    const { data, error } = await db
      .from('partners')
      .upsert({ user_id: userId, ...row, details: mergeDetails(existing?.details, row.details) }, { onConflict: 'user_id,role' })
      .select(ROW_COLUMNS)
      .single<PartnerRow>()
    if (error) {
      console.warn('Partner profile not saved:', error.message)
      if (strict) throw new PartnerAuthError(`Could not save your profile: ${error.message}`)
      return
    }
    if (sentBank !== undefined && pendingBank[role] === sentBank) delete pendingBank[role]
    applyRow(data)
  })
  pushChain = run.catch(() => undefined)
  return strict ? run : pushChain
}

/** Writes a DB row's admin-controlled bits (status, note, id) back into the cache. */
function applyRow(r: PartnerRow) {
  dbStatus[r.role] = r.status
  partnerSession.set((s) => {
    const next = { ...s, partnerIds: { ...s.partnerIds, [r.role]: r.id } }
    if (r.role === 'centre') next.centreStatus = fromDbStatus(r.status, true)
    else if (r.role === 'clinician') next.clinicianStatus = fromDbStatus(r.status, false)
    else next.nurseStatus = fromDbStatus(r.status, false)
    if (r.role === s.role) Object.assign(next, { adminNote: r.admin_note ?? '', ...rowExtras(r) })
    return next
  })
}

/** Loads every partners row for the signed-in user into the cache. */
export async function refreshPartner() {
  if (!supabase) return
  const { data: auth } = await supabase.auth.getSession()
  const userId = auth.session?.user.id
  if (!userId) {
    if (partnerSession.get().isLoggedIn) partnerSession.set((s) => ({ ...s, isLoggedIn: false }))
    return
  }
  const { data } = await supabase
    .from('partners')
    .select(ROW_COLUMNS)
    .eq('user_id', userId)
  const rows = (data ?? []) as PartnerRow[]
  partnerSession.set((s) => {
    const next: PartnerSession = { ...s, isLoggedIn: true }
    // A role with no row in the database hasn't been saved yet: never trust a
    // cached status for it (e.g. "verified" left over from the old demo mode).
    const has = (role: ProviderRole) => rows.some((r) => r.role === role)
    if (!has('nurse')) next.nurseStatus = 'incomplete'
    if (!has('clinician')) next.clinicianStatus = 'incomplete'
    if (!has('centre')) next.centreStatus = 'incomplete'
    next.partnerIds = {}
    next.engagement = { ...(next.engagement ?? {}) }
    for (const role of ['nurse', 'clinician', 'centre'] as const) delete dbStatus[role]
    for (const r of rows) {
      dbStatus[r.role] = r.status
      next.partnerIds = { ...next.partnerIds, [r.role]: r.id }
      const engagement = engagementFrom(r.details?.engagement)
      if (engagement) next.engagement[r.role] = engagement
      if (r.role === 'clinician' && (r.kind === 'doctor' || r.kind === 'physiotherapist')) next.clinicianProfession = r.kind
      if (r.role === 'centre') next.centreStatus = fromDbStatus(r.status, true)
      else if (r.role === 'clinician') next.clinicianStatus = fromDbStatus(r.status, false)
      else next.nurseStatus = fromDbStatus(r.status, false)
      const id = r.identity
      if (id?.fullName && r.role !== 'centre') {
        const restored = { address: '', registrationNumber: '', council: '', qualification: '', ...id } as VerifiedIdentity
        if (r.role === 'clinician') next.clinicianIdentity = next.clinicianIdentity ?? restored
        else next.nurseIdentity = next.nurseIdentity ?? restored
      }
    }
    // Pick the role to open: the cached one if it still exists, else the only one.
    if (!next.role || !rows.some((r) => r.role === next.role)) next.role = rows.length === 1 ? rows[0].role : (next.role ?? null)
    const active = rows.find((r) => r.role === next.role)
    if (active) {
      next.name = active.display_name || next.name
      next.bank = active.bank ?? next.bank
      // The database wins: it may hold answers / documents saved from the app.
      next.signup = withoutMovedKeys({ ...next.signup, ...(active.details ?? {}) })
      next.adminNote = active.admin_note ?? ''
      Object.assign(next, rowExtras(active))
    } else {
      Object.assign(next, { photoUrl: null, rating: null, reviewCount: 0, siteVisitAt: null, isAvailable: null, adminOff: false, cityMissing: false })
    }
    return next
  })
}

// Pick up approval changes when the portal opens or the tab comes back into view.
if (typeof window !== 'undefined' && supabase) {
  void refreshPartner()
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible' && partnerSession.get().isLoggedIn) void refreshPartner()
  })
}

// ---------------------------------------------------------------- auth

export async function partnerSendOtp(phone: string) {
  try {
    await requestOtp(phone)
  } catch (e) {
    throw new PartnerAuthError(e instanceof Error ? e.message : 'Could not send the code.')
  }
}

export async function partnerVerifyOtp(phone: string, otp: string) {
  try {
    await confirmOtp(phone, otp)
  } catch (e) {
    throw new PartnerAuthError(e instanceof Error ? e.message : 'Could not verify the code.')
  }
  const digits = digitsOnly(phone)
  const prev = partnerSession.get()
  // A different number is a different account: start from a clean cache.
  partnerSession.set(prev.phone === digits ? { ...prev, isLoggedIn: true } : { ...initial, isLoggedIn: true, phone: digits })
  await refreshPartner()
}

/** `profession` is set when the role is clinician (doctor / physiotherapist). */
export const selectRole = (role: ProviderRole, profession?: ClinicianProfession) => {
  partnerSession.set((s) => ({ ...s, role, clinicianProfession: profession ?? s.clinicianProfession ?? null }))
  void refreshPartner()
}

/** Freelance / full-time for the active role; null goes back to that choice (from identity verification). Saved with the row at KYC. */
export const setEngagement = (engagement: Engagement | null) =>
  partnerSession.set((s) => {
    if (!s.role) return s
    const next = { ...(s.engagement ?? {}) }
    if (engagement) next[s.role] = engagement
    else delete next[s.role]
    return { ...s, engagement: next }
  })

/** Switch role from the profile screen (the app sends you back to role select). */
export const clearRole = () => partnerSession.set((s) => ({ ...s, role: null }))

/**
 * Saves the verified identity (after registration check + Aadhaar KYC) to the
 * partner row. Rejects if it couldn't be saved; the cache is rolled back so
 * the portal stays on the verification page.
 */
export async function saveIdentity(identity: VerifiedIdentity, documents: Record<string, UploadedDoc> = {}, kycExtra: Record<string, unknown> = {}) {
  const prev = partnerSession.get()
  partnerSession.set((s) => {
    const signup = {
      ...s.signup,
      documents: { ...uploadedDocs(s), ...documents },
      kyc: { aadhaarLast4: identity.aadhaarLast4, consentAt: new Date().toISOString(), registryAutoVerified: identity.registry?.autoVerified ?? false, ...kycExtra },
      ...(identity.address ? { address: identity.address } : {}),
    }
    return s.role === 'clinician'
      ? { ...s, signup, clinicianIdentity: identity, name: s.name || identity.fullName }
      : { ...s, signup, nurseIdentity: identity, name: s.name || identity.fullName }
  })
  try {
    await push(partnerSession.get().role, true)
  } catch (e) {
    partnerSession.set((s) => ({ ...s, nurseIdentity: prev.nurseIdentity, clinicianIdentity: prev.clinicianIdentity, signup: prev.signup }))
    throw e
  }
}

/** Fills in date of birth / gender / address the register didn't provide (sign-up step 1). Saved with the next push. */
export function patchIdentity(patch: Partial<Pick<VerifiedIdentity, 'dob' | 'gender' | 'address'>>) {
  partnerSession.set((s) => {
    const key = s.role === 'clinician' ? 'clinicianIdentity' : 'nurseIdentity'
    const current = s[key]
    return current ? { ...s, [key]: { ...current, ...patch } } : s
  })
}

/** Partners can move themselves only up to "submitted for review"; the DB ignores anything further. */
export async function setPractitionerStatus(status: NurseVerificationStatus) {
  const prev = partnerSession.get()
  partnerSession.set((s) => (s.role === 'clinician' ? { ...s, clinicianStatus: status } : { ...s, nurseStatus: status }))
  try {
    await push(prev.role, true)
  } catch (e) {
    // Not saved: stay where we were so the partner can retry.
    partnerSession.set((s) => ({ ...s, nurseStatus: prev.nurseStatus, clinicianStatus: prev.clinicianStatus }))
    throw e
  }
}

/** Saves the centre's status; like setPractitionerStatus, rejects (and rolls back) when it couldn't be saved. */
export async function setCentreStatus(status: CentreVerificationStatus) {
  const prev = partnerSession.get().centreStatus
  partnerSession.set((s) => ({ ...s, centreStatus: status }))
  try {
    await push('centre', true)
  } catch (e) {
    partnerSession.set((s) => ({ ...s, centreStatus: prev }))
    throw e
  }
}

/**
 * Writes columns of the active role's row directly (the app's
 * PartnerRemote.save `fields`), for pages that own them — e.g. the centre
 * listing's staff ratio and "accepting placements". Rejects on failure.
 */
export async function savePartnerColumns(fields: Record<string, unknown>) {
  const s = partnerSession.get()
  const id = s.role ? s.partnerIds[s.role] : undefined
  if (!supabase || !id) return
  const { error } = await supabase.from('partners').update(fields).eq('id', id)
  if (error) throw new PartnerAuthError(`Could not save: ${error.message}`)
  if (typeof fields.is_available === 'boolean') partnerSession.set((x) => ({ ...x, isAvailable: fields.is_available as boolean }))
}

/**
 * "Taking visits" / "Paused" — partners.is_available, which the admin sees when
 * assigning. Updated on its own (not through push) so it never overwrites edits
 * made elsewhere.
 */
export async function setAvailability(isAvailable: boolean) {
  const s = partnerSession.get()
  const id = s.role ? s.partnerIds[s.role] : undefined
  partnerSession.set((x) => ({ ...x, isAvailable }))
  if (!supabase || !id) return
  const { error } = await supabase.from('partners').update({ is_available: isAvailable }).eq('id', id)
  if (error) {
    partnerSession.set((x) => ({ ...x, isAvailable: s.isAvailable ?? null }))
    throw new PartnerAuthError(`Could not update your status: ${error.message}`)
  }
}

export const setPartnerName = (name: string) => {
  partnerSession.set((s) => ({ ...s, name }))
  void push()
}

export const saveSignup = (patch: Record<string, unknown>) => {
  partnerSession.set((s) => ({ ...s, signup: { ...s.signup, ...patch } }))
  void push()
}

// ---------------------------------------------------------------- documents

/** A KYC / compliance file the partner uploaded, kept in partners.details.documents by document id. */
export interface UploadedDoc {
  fileName: string
  /** Object path in the private kyc-documents bucket; null when built without Supabase. */
  path: string | null
  /** ISO timestamp. */
  uploadedAt: string
}

export function uploadedDocs(s: PartnerSession): Record<string, UploadedDoc> {
  const raw = s.signup.documents
  return raw && typeof raw === 'object' && !Array.isArray(raw) ? (raw as Record<string, UploadedDoc>) : {}
}

/**
 * Uploads a document to the private kyc-documents bucket (under the user's own
 * folder, as the storage policy requires) and records it on the partner row so
 * the admin can review it. Throws when the upload fails.
 */
export async function uploadPartnerDocument(docId: string, file: File) {
  const doc = await uploadKycFile(docId, file)
  saveSignup({ documents: { ...uploadedDocs(partnerSession.get()), [docId]: doc } })
}

/** Uploads a file to the private kyc-documents bucket without recording it on the row. */
export async function uploadKycFile(docId: string, file: File): Promise<UploadedDoc> {
  let path: string | null = null
  if (supabase) {
    const { data: auth } = await supabase.auth.getSession()
    const userId = auth.session?.user.id
    if (!userId) throw new PartnerAuthError('Please log in again to upload documents.')
    const role = partnerSession.get().role ?? 'partner'
    const ext = file.name.includes('.') ? file.name.split('.').pop()!.toLowerCase() : 'bin'
    path = `${userId}/${role}/${docId}-${Date.now()}.${ext}`
    const { error } = await supabase.storage.from('kyc-documents').upload(path, file, { upsert: true, contentType: file.type || undefined })
    if (error) throw new Error(`Upload failed: ${error.message}`)
  }
  return { fileName: file.name, path, uploadedAt: new Date().toISOString() }
}

export const saveBank = (bank: PartnerSession['bank']) => {
  const role = partnerSession.get().role
  if (role) pendingBank[role] = bank
  partnerSession.set((s) => ({ ...s, bank }))
  void push()
}

export const partnerLogout = () => {
  partnerSession.set((s) => ({ ...s, isLoggedIn: false }))
  void signOut()
}

/** Header badge text for the current role and verification stage. */
export function statusBadge(s: PartnerSession): { label: string; tone: 'ok' | 'warn' | 'info' } {
  const st = s.role === 'centre' ? s.centreStatus : practitionerStatus(s)
  switch (st) {
    case 'verified':
      return { label: 'Verified · Live', tone: 'ok' }
    case 'underReview':
    case 'pendingReview':
      return { label: 'Under review', tone: 'info' }
    case 'siteVisitScheduled':
      return { label: 'Site visit scheduled', tone: 'info' }
    case 'rejected':
      return { label: 'Changes requested', tone: 'warn' }
    case 'suspended':
      return { label: 'Suspended', tone: 'warn' }
    default:
      return { label: 'Setup pending', tone: 'warn' }
  }
}
