// Booking choices and price rules, mirroring the app's booking screens:
//   nurse_quick_booking_screen.dart, service_detail_screen.dart (slot sheet),
//   centre_booking_screen.dart, checkout_repository.dart

export const stayDurations = [
  { days: 7, label: 'Short Stay' },
  { days: 15, label: 'Recovery' },
  { days: 30, label: 'Monthly Care' },
]

export const CENTRE_DEPOSIT = 5000

export const centreFormalities = [
  'Govt Photo ID (Aadhaar / Passport) of patient',
  'Hospital Discharge Summary & Doctor Prescription',
  'Digital Admission Pass & Check-In OTP',
  'Signed Care Agreement & Emergency Contact Consent',
]

export const PLATFORM_FEE = 99
export const GST_RATE = 0.18

export interface BillLine {
  label: string
  amount: number
}

/** Home visits: service + ALLCURO quality & safety fee + 18% GST (nurse_quick_booking_screen.dart). */
export function visitBill(serviceLabel: string, base: number, discount = 0): BillLine[] {
  const fee = PLATFORM_FEE
  const gst = Math.floor((base - discount + fee) * GST_RATE)
  return [
    { label: serviceLabel, amount: base },
    ...(discount ? [{ label: 'Coupon discount', amount: -discount }] : []),
    { label: 'ALLCURO Quality & Safety Fee', amount: fee },
    { label: 'GST (18%)', amount: gst },
  ]
}

export const billTotal = (lines: BillLine[]) => lines.reduce((sum, l) => sum + l.amount, 0)

export type VisitKind = 'nurse' | 'doctor' | 'physiotherapist'

/**
 * A home visit's kind, worked out exactly like the payments function's kindFrom():
 * from the booked partner's kind, or a catalog service's "professional" text +
 * category. Coupons are scoped per visit kind, so the preview must use the same.
 */
export function visitKindFrom(text: string): VisitKind {
  const s = text.toLowerCase()
  if (s.includes('physio')) return 'physiotherapist'
  if (s.includes('doctor') || s.includes('physician') || s.startsWith('dr')) return 'doctor'
  return 'nurse'
}

// Coupons and automatic discounts come from the admin panel: see lib/coupons.ts.

/** What a catalog service costs after the admin's discount (null when unpriced). */
export const servicePrice = (s: { priceFrom?: number; discountPercent?: number }) =>
  s.priceFrom == null ? null : Math.round(s.priceFrom * (1 - (s.discountPercent ?? 0) / 100))

/** A visit's length in minutes from "45–60 min" / "2 hrs" / "12 hr shift" (the payments function's durationMinutes). */
export function visitMinutes(...texts: string[]): number {
  for (const t of texts) {
    const s = (t ?? '').toLowerCase()
    const h = s.match(/(\d+(?:\.\d+)?)\s*(?:-\s*\d+(?:\.\d+)?\s*)?(?:hrs?|hours?|h\b)/)
    if (h) return Math.min(1440, Math.max(15, Math.round(Number(h[1]) * 60)))
    const m = s.match(/(\d+)\s*(?:-\s*\d+\s*)?(?:mins?|minutes?)/)
    if (m) return Math.min(1440, Math.max(15, Number(m[1])))
    if (/24\s*x\s*7|full\s*day|live-?in/.test(s)) return 1440
  }
  return 60
}
