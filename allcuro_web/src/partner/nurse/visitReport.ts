// The ALLCURO "Doctor & Nurse Vital Signs & Visit Report" a partner fills in
// during a home visit, after the patient's start OTP. Mirrors the app's
// features/nurse/data/models/visit_report.dart — keep the two in sync.
//
// Readings are kept as the text the partner typed (never prefilled); the
// helpers below validate them for the completion check.

export type VitalInterval = 'arrival' | 'mid' | 'departure'

export const VITAL_INTERVALS: { key: VitalInterval; title: string; short: string; optional: boolean }[] = [
  { key: 'arrival', title: '1. Arrival baseline', short: 'Arrival', optional: false },
  { key: 'mid', title: '2. Mid-visit check', short: 'Mid-visit', optional: true },
  { key: 'departure', title: '3. Post-checkup / departure', short: 'Departure', optional: false },
]

export type PulseRhythm = 'Regular' | 'Irregular'
export type SugarContext = 'Fasting' | 'Random' | 'Post-meal'
export type TempUnit = 'F' | 'C'

export const PULSE_RHYTHMS: PulseRhythm[] = ['Regular', 'Irregular']
export const SUGAR_CONTEXTS: SugarContext[] = ['Fasting', 'Random', 'Post-meal']

/** One set of readings. Every value is the raw text typed; '' = not taken. */
export interface VitalReading {
  bloodPressure: string
  pulse: string
  pulseRhythm: PulseRhythm
  spo2: string
  bloodSugar: string
  sugarContext: SugarContext
  respiratoryRate: string
  temperature: string
  tempUnit: TempUnit
  pain: string
}

export const EMPTY_READING: VitalReading = {
  bloodPressure: '',
  pulse: '',
  pulseRhythm: 'Regular',
  spo2: '',
  bloodSugar: '',
  sugarContext: 'Random',
  respiratoryRate: '',
  temperature: '',
  tempUnit: 'F',
  pain: '',
}

export type VitalField = 'bloodPressure' | 'pulse' | 'spo2' | 'bloodSugar' | 'respiratoryRate' | 'temperature' | 'pain'

/** Rows of the vitals log, in the report's order. `core` = required at arrival and departure. */
export const VITAL_PARAMS: { key: VitalField; label: string; unit: string; hint: string; mode: 'numeric' | 'decimal' | 'text'; core: boolean }[] = [
  { key: 'bloodPressure', label: 'Blood pressure', unit: 'mmHg', hint: '120/80', mode: 'text', core: true },
  { key: 'pulse', label: 'Heart rate / pulse', unit: 'BPM', hint: '72', mode: 'numeric', core: true },
  { key: 'spo2', label: 'Oxygen saturation', unit: 'SpO2 %', hint: '98', mode: 'numeric', core: true },
  { key: 'bloodSugar', label: 'Blood sugar', unit: 'mg/dL', hint: '110', mode: 'numeric', core: false },
  { key: 'respiratoryRate', label: 'Respiratory rate', unit: 'breaths/min', hint: '16', mode: 'numeric', core: false },
  { key: 'temperature', label: 'Body temp', unit: '°F / °C', hint: '98.6', mode: 'decimal', core: true },
  { key: 'pain', label: 'Pain level', unit: 'scale 0–10', hint: '0–10', mode: 'numeric', core: false },
]

export const SERVICES_RENDERED = [
  'Doctor consultation / physical exam',
  'Medication prescribed / administered',
  'Wound care & dressing',
  'IV / injection / blood sample',
  'Catheter / stoma / tube care',
  'Post-op / elderly care check',
  'Diagnostic assessment / ECG',
  'General health & vitals monitoring',
] as const

/** `alert` rows are highlighted — they need follow-up by ALLCURO. */
export const CONDITIONS: { label: string; alert: boolean }[] = [
  { label: 'Stable & comfortable', alert: false },
  { label: 'Alert & oriented x3', alert: false },
  { label: 'Dizzy / weakness', alert: false },
  { label: 'Lethargic / drowsy', alert: false },
  { label: 'Specialist referral recommended', alert: true },
  { label: 'Emergency contact / family notified', alert: true },
]

export const ACKNOWLEDGMENT =
  'I confirm that the vital signs and clinical services detailed above were accurately recorded during the home visit, and a copy of this report has been provided to the patient/caregiver.'

export interface VisitReport {
  vitals: Record<VitalInterval, VitalReading>
  services: string[]
  conditions: string[]
  notes: string
  /** Typed name of the attending doctor / nurse / physio, and when it was signed (epoch ms). */
  partnerSignature: string
  partnerSignedAt: number | null
  /** Typed name of the patient / caregiver, and when it was signed (epoch ms). */
  patientSignature: string
  patientSignedAt: number | null
  /** epoch ms of the last edit. */
  updatedAt: number | null
}

export const emptyReport = (): VisitReport => ({
  vitals: { arrival: { ...EMPTY_READING }, mid: { ...EMPTY_READING }, departure: { ...EMPTY_READING } },
  services: [],
  conditions: [],
  notes: '',
  partnerSignature: '',
  partnerSignedAt: null,
  patientSignature: '',
  patientSignedAt: null,
  updatedAt: null,
})

// ---------------------------------------------------------------- validation

const num = (s: string) => (/^\d+(\.\d+)?$/.test(s.trim()) ? Number(s.trim()) : NaN)
const between = (v: number, lo: number, hi: number) => Number.isFinite(v) && v >= lo && v <= hi

/** Why `value` isn't a plausible reading for `field`, or null when it's fine (or empty). */
export function vitalError(field: VitalField, value: string, tempUnit: TempUnit = 'F'): string | null {
  const s = value.trim()
  if (!s) return null
  switch (field) {
    case 'bloodPressure': {
      const m = /^(\d{2,3})\s*\/\s*(\d{2,3})$/.exec(s)
      if (!m) return 'Use systolic/diastolic, e.g. 120/80'
      const [sys, dia] = [Number(m[1]), Number(m[2])]
      if (!between(sys, 60, 260) || !between(dia, 30, 160) || sys <= dia) return 'Check the reading'
      return null
    }
    case 'pulse':
      return between(num(s), 30, 220) && Number.isInteger(num(s)) ? null : '30–220 bpm'
    case 'spo2':
      return between(num(s), 50, 100) && Number.isInteger(num(s)) ? null : '50–100 %'
    case 'bloodSugar':
      return between(num(s), 20, 600) && Number.isInteger(num(s)) ? null : '20–600 mg/dL'
    case 'respiratoryRate':
      return between(num(s), 5, 60) && Number.isInteger(num(s)) ? null : '5–60 / min'
    case 'temperature':
      return tempUnit === 'F' ? (between(num(s), 90, 110) ? null : '90–110 °F') : between(num(s), 32, 43.5) ? null : '32–43.5 °C'
    case 'pain':
      return between(num(s), 0, 10) && Number.isInteger(num(s)) ? null : '0–10'
  }
}

/** Every filled-in reading of `r` is plausible. */
export const readingValid = (r: VitalReading) => VITAL_PARAMS.every((p) => vitalError(p.key, r[p.key], r.tempUnit) == null)

/** BP, pulse, SpO2 and temperature are taken (and everything filled is plausible). */
export const readingCoreComplete = (r: VitalReading) =>
  readingValid(r) && VITAL_PARAMS.filter((p) => p.core).every((p) => r[p.key].trim() !== '')

/** What still blocks "Complete visit", in the order the form shows it. Empty = ready. */
export function reportMissing(r: VisitReport): string[] {
  const missing: string[] = []
  if (!readingCoreComplete(r.vitals.arrival)) missing.push('Arrival vitals (BP, pulse, SpO2, temperature)')
  if (!readingValid(r.vitals.mid)) missing.push('Fix the mid-visit readings')
  if (!readingCoreComplete(r.vitals.departure)) missing.push('Departure vitals (BP, pulse, SpO2, temperature)')
  if (r.services.length === 0) missing.push('At least one service rendered')
  if (r.conditions.length === 0) missing.push('Patient condition')
  if (r.partnerSignature.trim().length < 2) missing.push('Your name (attending signature)')
  if (r.patientSignature.trim().length < 2) missing.push('Patient / caregiver name')
  return missing
}

/** "120/80", "72 • Regular", "98.6 °F" … for the read-only report; '—' when not taken. */
export function formatReading(field: VitalField, r: VitalReading): string {
  const v = r[field].trim()
  if (!v) return '—'
  switch (field) {
    case 'pulse':
      return `${v} • ${r.pulseRhythm}`
    case 'spo2':
      return `${v}%`
    case 'bloodSugar':
      return `${v} (${r.sugarContext})`
    case 'temperature':
      return `${v} °${r.tempUnit}`
    case 'pain':
      return `${v} / 10`
    default:
      return v
  }
}
