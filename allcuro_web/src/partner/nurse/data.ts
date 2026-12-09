// Models and reference lists for the nurse / clinician side of the partner
// portal — the web twin of allcuro_partner/lib/features/nurse/data.
//
// Assigned visits come from public.orders (orders.ts). There is no payouts or
// reviews backend yet, so nothing here is seeded. Only genuine reference
// content lives here (training modules, option lists, document types).

// ---------------------------------------------------------------- training

export interface Course {
  title: string
  duration: string
  progress: number
}

/** The training module list (reference content). Everyone starts at 0%. */
export const TRAINING_MODULES: Course[] = [
  { title: 'Wound care essentials', duration: '45 min', progress: 0 },
  { title: 'Medication administration', duration: '30 min', progress: 0 },
  { title: 'Elderly mobility support', duration: '50 min', progress: 0 },
  { title: 'Infection control basics', duration: '25 min', progress: 0 },
  { title: 'Post-op recovery care', duration: '40 min', progress: 0 },
]

// ---------------------------------------------------------------- availability

export const DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'] as const

export const SHIFT_TIME_OPTIONS = [
  'Morning (08:00 AM – 02:00 PM)',
  'Evening (02:00 PM – 08:00 PM)',
  '12-Hr Day (08:00 AM – 08:00 PM)',
  'Night Shift (08:00 PM – 08:00 AM)',
  '24-Hr Live-in Care',
]

export const DAY_SLOTS = ['Morning', 'Evening', '12-Hr Day', 'Night Shift', '24-Hr'] as const

export const NURSE_SKILL_OPTIONS = [
  'Post-Surgical Care',
  'ICU & Tracheostomy Care',
  'IV Infusion & Injections',
  'Wound & Bed Sore Dressing',
  'Elderly Mobility & Vitals',
  'Catheter & Ryles Tube Care',
  'Palliative Care',
  'Mother & Newborn Care',
  'Dementia Care',
  'Diabetic Care',
]

export const CLINICIAN_SKILL_OPTIONS = [
  'General Physician Home Visit',
  'Post-Surgical Review',
  'Chronic Disease Management',
  'Geriatric Assessment',
  'Orthopaedic Physiotherapy',
  'Neuro Rehabilitation',
  'Cardio-Pulmonary Rehab',
  'Sports Injury Rehab',
  'Palliative Care',
]

// ---------------------------------------------------------------- KYC documents

export interface ComplianceDoc {
  id: string
  title: string
  /** Title shown to doctors / physiotherapists instead. */
  clinicianTitle?: string
  docType: string
  fileName: string
  expiry: string
  isUploaded: boolean
  isVerified: boolean
}

/**
 * Optional documents a practitioner can add after sign-up. Aadhaar and council
 * registration are checked at sign-up; the registration certificate uploaded
 * there is listed with these (see SIGNUP_CERTIFICATE_DOC_IDS).
 */
export const OPTIONAL_DOCS: ComplianceDoc[] = [
  {
    id: 'nd-3',
    title: 'Nursing Degree / GNM Diploma Certificate',
    clinicianTitle: 'Degree Certificate (MBBS / BPT / MPT)',
    docType: 'degree_certificate',
    fileName: '',
    expiry: 'Your final degree or diploma certificate',
    isUploaded: false,
    isVerified: false,
  },
  {
    id: 'nd-med',
    title: 'Medical Fitness & TB Screening Report',
    docType: 'medical_fitness',
    fileName: '',
    expiry: 'Annual health declaration for home care safety',
    isUploaded: false,
    isVerified: false,
  },
]

/** Registration certificates uploaded in the sign-up wizard (auth/data.ts: NURSING_ / PHYSIO_CERTIFICATE_DOC_ID). */
export const SIGNUP_CERTIFICATE_DOC_IDS = ['nursing_registration_certificate', 'physio_registration_certificate']

/** Any of these on file completes the (optional) "Documents & Certificates" step. */
export const CERTIFICATE_DOC_IDS = ['nd-3', ...SIGNUP_CERTIFICATE_DOC_IDS]
export const MEDICAL_DOC_ID = 'nd-med'

// ---------------------------------------------------------------- SOS

export const SOS_PHONE = '+918047189000'
/** Shown in the SOS dialog. We don't read the browser's location, so say so honestly. */
export const SOS_LOCATION_NOTE = 'Share your location with the ALLCURO desk once the call connects.'
