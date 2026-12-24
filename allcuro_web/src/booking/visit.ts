// Shared rules for booking a home visit: which professionals can take a
// service, what they charge, and when they're free. Used by the service →
// professionals panel, the professional's own booking sheet and checkout.

import { servicePrice, visitKindFrom, visitMinutes, type VisitKind } from '../data/booking'
import { canServe, coversSub, kindLabel, type Nurse, type PartnerKind } from '../data/providers'
import { isCompanionService } from '../data/categories'
import type { Service, SubService } from '../data/types'
import { supabase } from '../lib/supabase'

/** "Any available professional": the care desk assigns one. */
export const ANY = 'any'

/** Each kind of professional's home category. */
export const KIND_CATEGORY: Record<PartnerKind, string> = {
  nurse: 'Nursing Care',
  doctor: 'Doctor Care',
  physiotherapist: 'Physiotherapy',
  caregiver: 'Caregivers',
}

/** Who a catalog service is booked with, from its category (then its professional). */
export function kindForService(s: Service | undefined): PartnerKind {
  if (!s) return 'nurse'
  const cats = [s.category, ...(s.alsoIn ?? [])]
  const hit = (Object.keys(KIND_CATEGORY) as PartnerKind[]).find((k) => k !== 'nurse' && cats.includes(KIND_CATEGORY[k]))
  return hit ?? visitKindFrom(`${s.professional} ${s.category}`)
}

/** "nurse", "doctor"… for copy like "Any available doctor". */
export const proNoun = (s: Service) => kindLabel[kindForService(s)].toLowerCase()

/** Coupon scope / visit kind of a catalog service, as the payments function works it out. */
export const serviceVisitKind = (s: Pick<Service, 'professional' | 'category'>): VisitKind => visitKindFrom(`${s.professional} ${s.category}`)

/** Visit length in minutes (for the busy checks). */
export const serviceMinutes = (s: Pick<Service, 'duration' | 'name'>) => visitMinutes(s.duration, s.name)

/** Hospital Companion services: the desk assigns a companion, no professional to choose. */
export const choosesPro = (s: Service) => !isCompanionService(s)

export interface Candidate {
  nurse: Nurse
  price: number
  offeringId?: string
}

/** What a professional charges for a catalog service (their own rate first, else the catalog price). */
export function proQuote(n: Nurse, s: Service): { price: number; offeringId?: string } | null {
  const own = n.shifts.find((x) => x.serviceId && x.serviceId === s.id)
  if (own) return { price: own.price, offeringId: own.offeringId }
  const catalog = servicePrice(s)
  return n.serviceIds.length === 0 && catalog != null ? { price: catalog } : null
}

/** Professionals near the customer who take this service (and speciality), with their price. */
export function candidatesFor(list: Nurse[], s: Service, sub: SubService | undefined): Candidate[] {
  return list
    .filter((n) => canServe(n, s) && coversSub(n, s.id, sub?.id))
    .flatMap((n) => {
      const q = proQuote(n, s)
      return q ? [{ nurse: n, ...q }] : []
    })
}

/** Which of these partners can take a visit at `at` for `minutes` (public.partners_free_at). null = couldn't check. */
export async function freeAt(ids: string[], at: Date, minutes: number): Promise<Set<string> | null> {
  if (!supabase || ids.length === 0) return null
  const { data, error } = await supabase.rpc('partners_free_at', { p_ids: ids, p_at: at.toISOString(), p_minutes: minutes })
  if (error) return null
  return new Set(((data ?? []) as unknown[]).map(String))
}

/** A partner's free start times between `from` and `to` (public.partner_open_slots). null = couldn't check. */
export async function openSlots(partnerId: string, from: Date, to: Date, minutes: number, step = 30): Promise<Set<number> | null> {
  if (!supabase) return null
  const { data, error } = await supabase.rpc('partner_open_slots', {
    p_partner: partnerId,
    p_from: from.toISOString(),
    p_to: to.toISOString(),
    p_step: step,
    p_minutes: minutes,
  })
  if (error) return null
  return new Set(((data ?? []) as unknown[]).map((t) => new Date(String(t)).getTime()))
}
