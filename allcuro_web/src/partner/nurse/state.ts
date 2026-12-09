import { persistedStore } from '../../lib/store'
import { saveSignup, setAvailability, uploadedDocs, type PartnerSession } from '../session'
import {
  CERTIFICATE_DOC_IDS,
  MEDICAL_DOC_ID,
  OPTIONAL_DOCS,
  SIGNUP_CERTIFICATE_DOC_IDS,
  SHIFT_TIME_OPTIONS,
  TRAINING_MODULES,
  type ComplianceDoc,
  type Course,
} from './data'

// State for the nurse / clinician pages — the web twin of the app's
// NurseService + PartnerOnboardingState nurse fields.
//
// Assigned visits come from public.orders (see orders.ts). What the partner
// sets up themselves (duty status, availability, documents, training
// progress) is cached in localStorage, and
// skills go to public.partners through the sign-up bag.

// Caches from the old demo build held seeded patients, payouts and reviews.
// Drop them so returning browsers don't keep showing fabricated data.
if (typeof localStorage !== 'undefined') {
  // v2.requests / v2.shifts / v3.visit were local-only stand-ins before visits came from public.orders.
  for (const key of ['requests', 'shifts', 'visit', 'performance', 'payouts', 'availability', 'kyc', 'courses', 'v2.requests', 'v2.shifts', 'v2.requestDetails', 'v3.visit']) {
    try {
      localStorage.removeItem(`allcuro.partner.nurse.${key}`)
    } catch {
      // Storage blocked: nothing cached to clear.
    }
  }
}

// ---------------------------------------------------------------- duty & availability

export interface AvailabilityState {
  isOnDuty: boolean
  /** One of SHIFT_TIME_OPTIONS. */
  timing: string
  /** `${day}-${slot}` keys, e.g. "Mon-Morning". */
  daySlots: string[]
  /** ISO dates (yyyy-mm-dd). */
  blockedDates: string[]
  /** null → use what the sign-up wizard saved (or the app's defaults). */
  skills: string[] | null
  hourlyRate: number
  dailyRate: number
}

export const availabilityStore = persistedStore<AvailabilityState>('partner.nurse.v2.availability', {
  isOnDuty: false,
  timing: SHIFT_TIME_OPTIONS[2],
  daySlots: [],
  blockedDates: [],
  skills: null,
  hourlyRate: 250,
  dailyRate: 2200,
})

/** Taking visits / paused — saved as partners.is_available (see session.setAvailability). */
export async function setDutyStatus(isOnDuty: boolean, timing?: string) {
  availabilityStore.set((a) => ({ ...a, isOnDuty, timing: timing ?? a.timing }))
  await setAvailability(isOnDuty)
}

/** The saved status when known, else this browser's last choice. */
export const isOnDuty = (a: AvailabilityState, s: PartnerSession) => (typeof s.isAvailable === 'boolean' ? s.isAvailable : a.isOnDuty)

/** Saves skills locally and to public.partners (via the sign-up bag). Rates are admin-set; the args are kept for the app's API. */
export const saveSkillsAndRates = (skills: string[], hourlyRate: number, dailyRate: number) => {
  availabilityStore.set((a) => ({ ...a, skills, hourlyRate, dailyRate }))
  saveSignup({ skills })
}

/** Skills chosen here, else the sign-up wizard's. */
export function effectiveSkills(a: AvailabilityState, s: PartnerSession): string[] {
  if (a.skills) return a.skills
  const fromSignup = s.signup.skills
  if (Array.isArray(fromSignup) && fromSignup.every((x) => typeof x === 'string')) return fromSignup as string[]
  return []
}

/** "12-Hr Day (08:00 AM – 08:00 PM)" → "08:00 AM – 08:00 PM" for the compact duty bar. */
export const timingHours = (timing: string) => timing.match(/\(([^)]+)\)/)?.[1] ?? timing

// ---------------------------------------------------------------- KYC & setup hub

/**
 * The registration certificate from sign-up (when there is one), then the
 * optional documents — marked uploaded from partners.details.documents.
 */
export function nurseDocs(s: PartnerSession): ComplianceDoc[] {
  const uploaded = uploadedDocs(s)
  const signupCerts: ComplianceDoc[] = SIGNUP_CERTIFICATE_DOC_IDS.filter((id) => uploaded[id]).map((id) => ({
    id,
    title: 'Registration Certificate (added at sign-up)',
    docType: 'registration_certificate',
    fileName: '',
    expiry: '',
    isUploaded: false,
    isVerified: false,
  }))
  return [...signupCerts, ...OPTIONAL_DOCS].map((d) => {
    const u = uploaded[d.id]
    if (!u) return d
    const when = new Date(u.uploadedAt).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
    return { ...d, fileName: u.fileName, expiry: `Uploaded ${when} · awaiting ALLCURO review`, isUploaded: true, isVerified: false }
  })
}

/** Police background-check consent, saved on the partner row (also asked in the sign-up wizard). */
export const hasPoliceConsent = (s: PartnerSession) => s.signup.policeConsent === true || s.signup.backgroundConsent === true

export const givePoliceConsent = () => saveSignup({ policeConsent: true })

export interface SetupProgress {
  profileDone: boolean
  docsDone: boolean
  medicalDone: boolean
  bankDone: boolean
  skillsDone: boolean
  policeDone: boolean
  completed: number
  total: number
  canSubmit: boolean
}

/** Same rules as PartnerOnboardingState's nurse getters. */
export function setupProgress(a: AvailabilityState, s: PartnerSession): SetupProgress {
  const docs = nurseDocs(s)
  const profileDone = true // finished in the sign-up wizard
  const docsDone = docs.some((d) => CERTIFICATE_DOC_IDS.includes(d.id) && d.isUploaded)
  const medicalDone = docs.some((d) => d.id === MEDICAL_DOC_ID && d.isUploaded)
  const bankDone = s.bank != null && !!s.bank.account && !!s.bank.ifsc && !!s.bank.holder
  const skillsDone = effectiveSkills(a, s).length > 0
  const policeDone = hasPoliceConsent(s)
  const flags = [profileDone, docsDone, medicalDone, bankDone, skillsDone, policeDone]
  return {
    profileDone,
    docsDone,
    medicalDone,
    bankDone,
    skillsDone,
    policeDone,
    completed: flags.filter(Boolean).length,
    total: flags.length,
    // Only bank details are required; documents, skills and the police check are optional.
    canSubmit: profileDone && bankDone,
  }
}

// ---------------------------------------------------------------- training

export const coursesStore = persistedStore<Course[]>('partner.nurse.v2.courses', TRAINING_MODULES)

/** "Continue" bumps progress by 25% like the app (no real course player). */
export const continueCourse = (index: number) =>
  coursesStore.set((list) => list.map((c, i) => (i === index ? { ...c, progress: Math.min(100, c.progress + 25) } : c)))

// ---------------------------------------------------------------- formatting helpers

export const formatTimer = (seconds: number) => {
  const s = Math.max(0, Math.floor(seconds))
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${pad(Math.floor(s / 3600))}:${pad(Math.floor((s % 3600) / 60))}:${pad(s % 60)}`
}

/** "08 hrs 15 mins" */
export const formatDuration = (ms: number) => {
  const mins = Math.max(0, Math.round(ms / 60000))
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${pad(Math.floor(mins / 60))} hrs ${pad(mins % 60)} mins`
}

export const formatIsoDate = (iso: string) =>
  new Date(`${iso}T00:00:00`).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })

export const todayIso = () => {
  const d = new Date()
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

export const maskedAadhaar = (last4: string) => `XXXX XXXX ${last4}`

export const greeting = (hour = new Date().getHours()) =>
  hour < 12 ? 'Good morning,' : hour < 17 ? 'Good afternoon,' : 'Good evening,'

export const telUrl = (phone: string) => `tel:${phone.replace(/[^\d+]/g, '')}`
