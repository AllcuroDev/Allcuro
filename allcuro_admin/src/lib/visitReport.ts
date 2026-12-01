// Read-only view of orders.report — the ALLCURO "Doctor & Nurse Vital Signs &
// Visit Report" a partner fills in during a home visit. Same shape as
// allcuro_web/src/partner/nurse/visitReport.ts (and the app's
// visit_report.dart); keep the labels in sync.

export type VitalInterval = 'arrival' | 'mid' | 'departure';
export type VitalField = 'bloodPressure' | 'pulse' | 'spo2' | 'bloodSugar' | 'respiratoryRate' | 'temperature' | 'pain';

export interface VitalReading {
  bloodPressure: string;
  pulse: string;
  pulseRhythm: string;
  spo2: string;
  bloodSugar: string;
  sugarContext: string;
  respiratoryRate: string;
  temperature: string;
  tempUnit: string;
  pain: string;
}

export interface VisitReport {
  vitals: Record<VitalInterval, VitalReading>;
  services: string[];
  conditions: string[];
  notes: string;
  partnerSignature: string;
  partnerSignedAt: number | string | null;
  patientSignature: string;
  patientSignedAt: number | string | null;
  updatedAt: number | string | null;
}

export const VITAL_INTERVALS: { key: VitalInterval; title: string }[] = [
  { key: 'arrival', title: 'Arrival baseline' },
  { key: 'mid', title: 'Mid-visit check' },
  { key: 'departure', title: 'Post-checkup / departure' },
];

export const VITAL_PARAMS: { key: VitalField; label: string; unit: string }[] = [
  { key: 'bloodPressure', label: 'Blood pressure', unit: 'mmHg' },
  { key: 'pulse', label: 'Heart rate / pulse', unit: 'BPM' },
  { key: 'spo2', label: 'Oxygen saturation', unit: 'SpO2 %' },
  { key: 'bloodSugar', label: 'Blood sugar', unit: 'mg/dL' },
  { key: 'respiratoryRate', label: 'Respiratory rate', unit: 'breaths/min' },
  { key: 'temperature', label: 'Body temp', unit: '°F / °C' },
  { key: 'pain', label: 'Pain level', unit: 'scale 0–10' },
];

export const SERVICES_RENDERED = [
  'Doctor consultation / physical exam',
  'Medication prescribed / administered',
  'Wound care & dressing',
  'IV / injection / blood sample',
  'Catheter / stoma / tube care',
  'Post-op / elderly care check',
  'Diagnostic assessment / ECG',
  'General health & vitals monitoring',
];

/** `alert` rows are highlighted — they need follow-up by ALLCURO. */
export const CONDITIONS: { label: string; alert: boolean }[] = [
  { label: 'Stable & comfortable', alert: false },
  { label: 'Alert & oriented x3', alert: false },
  { label: 'Dizzy / weakness', alert: false },
  { label: 'Lethargic / drowsy', alert: false },
  { label: 'Specialist referral recommended', alert: true },
  { label: 'Emergency contact / family notified', alert: true },
];
export const ALERT_CONDITIONS = CONDITIONS.filter((c) => c.alert).map((c) => c.label);

export const ACKNOWLEDGMENT =
  'I confirm that the vital signs and clinical services detailed above were accurately recorded during the home visit, and a copy of this report has been provided to the patient/caregiver.';

const str = (v: unknown) => (v == null ? '' : String(v));
const strList = (v: unknown) => (Array.isArray(v) ? v.map(str).filter(Boolean) : []);

function reading(v: unknown): VitalReading {
  const r = (v && typeof v === 'object' ? v : {}) as Record<string, unknown>;
  return {
    bloodPressure: str(r.bloodPressure),
    pulse: str(r.pulse),
    pulseRhythm: str(r.pulseRhythm) || 'Regular',
    spo2: str(r.spo2),
    bloodSugar: str(r.bloodSugar),
    sugarContext: str(r.sugarContext) || 'Random',
    respiratoryRate: str(r.respiratoryRate),
    temperature: str(r.temperature),
    tempUnit: str(r.tempUnit) || 'F',
    pain: str(r.pain),
  };
}

const stamp = (v: unknown): number | string | null => (typeof v === 'number' || typeof v === 'string' ? v : null);

/** Tolerant parse of orders.report (partial while the visit is running). */
export function parseReport(raw: unknown): VisitReport | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const vitals = (r.vitals && typeof r.vitals === 'object' ? r.vitals : {}) as Record<string, unknown>;
  return {
    vitals: { arrival: reading(vitals.arrival), mid: reading(vitals.mid), departure: reading(vitals.departure) },
    services: strList(r.services),
    conditions: strList(r.conditions),
    notes: str(r.notes),
    partnerSignature: str(r.partnerSignature),
    partnerSignedAt: stamp(r.partnerSignedAt),
    patientSignature: str(r.patientSignature),
    patientSignedAt: stamp(r.patientSignedAt),
    updatedAt: stamp(r.updatedAt),
  };
}

/** "120/80", "72 • Regular", "98.6 °F"… '—' when not taken. */
export function formatReading(field: VitalField, r: VitalReading): string {
  const v = r[field].trim();
  if (!v) return '—';
  switch (field) {
    case 'pulse':
      return `${v} • ${r.pulseRhythm}`;
    case 'spo2':
      return `${v}%`;
    case 'bloodSugar':
      return `${v} (${r.sugarContext})`;
    case 'temperature':
      return `${v} °${r.tempUnit}`;
    case 'pain':
      return `${v} / 10`;
    default:
      return v;
  }
}

/** Epoch ms or ISO → "1 Dec 2026, 3:40 pm". */
export const fmtStamp = (v: number | string | null) => {
  if (v == null || v === '') return '—';
  const d = new Date(typeof v === 'string' && /^\d+$/.test(v) ? Number(v) : v);
  return Number.isNaN(d.getTime())
    ? '—'
    : d.toLocaleString('en-IN', { day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit' });
};
