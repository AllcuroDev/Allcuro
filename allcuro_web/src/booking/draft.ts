// What the customer picked before checkout (service + professional + time, or
// an equipment rental), carried to /checkout. Kept in sessionStorage so a
// reload of the checkout page keeps it; nothing about it goes in the URL.

import type { VisitKind } from '../data/booking'
import { navigate } from '../router'
import { isLoggedIn, requireLogin } from '../state/auth'
import { scheduleDays, timeText } from '../state/visitTime'

/** A picked time: `at` null = as soon as possible. */
export interface SlotPick {
  at: string | null
  label: string
}

export interface VisitDraft {
  type: 'visit'
  /** Catalog service; absent for a professional's own rate not tied to one. */
  serviceId?: string
  subId?: string
  /** The professional's own offering (their rate). */
  offeringId?: string
  /** public.partners id of the chosen professional (none = any available). */
  partnerId?: string
  /** The professional's page slug and details, for the summary. */
  nurseId?: string
  proName: string
  proPhoto?: string
  proCityKey?: string
  /** "Wound Dressing · Cardiologist" */
  title: string
  icon?: string
  imageUrl?: string
  price: number
  kind: VisitKind
  companion?: boolean
  minutes: number
  time: SlotPick
  /** Where "Change" takes the customer back to. */
  back: string
}

export type EquipmentPlan = 'week' | 'month' | 'quarter'

export interface EquipmentDraft {
  type: 'equipment'
  equipmentId: string
  plan: EquipmentPlan
  time: SlotPick
  back: string
}

export type CheckoutDraft = VisitDraft | EquipmentDraft

const KEY = 'allcuro.checkout'

export function loadDraft(): CheckoutDraft | null {
  try {
    const raw = sessionStorage.getItem(KEY)
    return raw ? (JSON.parse(raw) as CheckoutDraft) : null
  } catch {
    return null
  }
}

export function saveDraft(d: CheckoutDraft) {
  try {
    sessionStorage.setItem(KEY, JSON.stringify(d))
  } catch {
    // Private mode: checkout still works until a reload.
  }
}

export function clearDraft() {
  try {
    sessionStorage.removeItem(KEY)
  } catch {
    // ignore
  }
}

let pending: CheckoutDraft | null = null
/** The draft just handed to /checkout (also when sessionStorage isn't available). */
export const currentDraft = () => pending ?? loadDraft()

/**
 * Continue → checkout. A guest logs in first and stays on this page with their
 * choices kept; they press Continue again when they are ready.
 */
export function startCheckout(d: CheckoutDraft, who?: string) {
  if (isLoggedIn()) {
    pending = d
    saveDraft(d)
    navigate('/checkout')
    return
  }
  requireLogin(
    () => {},
    d.type === 'equipment'
      ? { title: 'Login to Rent', subtitle: 'Verify your mobile number to continue your rental order' }
      : { title: 'Quick Login to Continue', subtitle: who ? `Enter your phone number to book ${who}` : 'Enter your phone number to continue your booking' },
  )
}

// ---- Time slots ----

export const ASAP_LABEL = 'As soon as possible'
/** A scheduled visit must be at least this far ahead. */
export const LEAD_MINUTES = 60
export const DAY_START = 7
export const DAY_END = 21

export interface DaySlot {
  at: Date
  label: string
}

const dayStart = (iso: string, hour: number) => {
  const [y, m, d] = iso.split('-').map(Number)
  return new Date(y, m - 1, d, hour, 0, 0, 0)
}

/** Today + the next week, as { value: '2026-12-24', label: 'Today' }. */
export const slotDays = () => scheduleDays()

/** Visit start times of a day, every 30 minutes from 7 AM to 9 PM. */
export function visitSlots(day: string, step = 30): DaySlot[] {
  const out: DaySlot[] = []
  const end = dayStart(day, DAY_END).getTime()
  for (let t = dayStart(day, DAY_START).getTime(); t <= end; t += step * 60_000) out.push({ at: new Date(t), label: timeText(new Date(t)) })
  return out
}

/** Delivery windows of a day (equipment). */
export function deliveryWindows(day: string): (DaySlot & { end: Date })[] {
  return [
    [9, 13],
    [13, 17],
    [17, 21],
  ].map(([a, b]) => {
    const at = dayStart(day, a)
    const end = dayStart(day, b)
    return { at, end, label: `${timeText(at)} – ${timeText(end)}` }
  })
}

/** The day's own range (for partner_open_slots). */
export const dayRange = (day: string) => ({ from: dayStart(day, DAY_START), to: dayStart(day, DAY_END) })

export const dayLabel = (day: string) => slotDays().find((d) => d.value === day)?.label ?? day

export const slotGroup = (d: Date) => (d.getHours() < 12 ? 'Morning' : d.getHours() < 17 ? 'Afternoon' : 'Evening')
