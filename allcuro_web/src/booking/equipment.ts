import { GST_RATE, PLATFORM_FEE, type BillLine } from '../data/booking'
import type { Equipment } from '../data/providers'
import type { EquipmentPlan } from './draft'

/** Rental plans the payments function accepts. */
export const PLANS: { id: EquipmentPlan; label: string; days: number }[] = [
  { id: 'week', label: '1 week', days: 7 },
  { id: 'month', label: '1 month', days: 30 },
  { id: 'quarter', label: '3 months', days: 90 },
]

/**
 * Rent for `days`, as the payments function prices it: the monthly rate beats
 * the daily one beyond a few weeks; a monthly rate of 0 means daily rate only.
 */
export const equipmentRent = (e: Equipment, days: number) =>
  !(e.perMonth > 0) ? e.perDay * days : days >= 30 ? e.perMonth * Math.round(days / 30) : Math.min(e.perDay * days, e.perMonth)

/** Rent, coupon, delivery & setup, GST and the refundable deposit. */
export function equipmentBill(e: Equipment, planLabel: string, rent: number, discount: number): BillLine[] {
  const gst = Math.round((rent - discount + PLATFORM_FEE) * GST_RATE)
  return [
    { label: `${e.name} · ${planLabel} rent`, amount: rent },
    ...(discount ? [{ label: 'Coupon discount', amount: -discount }] : []),
    { label: 'Delivery, setup & sanitisation', amount: PLATFORM_FEE },
    { label: 'GST (18%)', amount: gst },
    { label: 'Refundable security deposit', amount: e.deposit },
  ]
}
