import { useEffect, useState } from 'react'
import { nurses, type AvailabilityWindow, type Centre, type Nurse } from '../data/providers'
import { persistedStore } from '../lib/store'
import { supabase } from '../lib/supabase'
import { useAuth } from './auth'
import { addressCity, useCity, useDetectedPlace, useLocation } from './location'

// Customers only see partners in their own city (public.city_key, which the
// payments function checks too) and freelancers only when they are free.

/** city name → city_key, as public.city_key() returns it. */
const keys = persistedStore<Record<string, string>>('city-keys', {})
const pending = new Set<string>()

const norm = (name: string) => name.trim().toLowerCase()

function lookup(name: string) {
  const n = norm(name)
  if (!n || pending.has(n) || keys.get()[n] !== undefined || !supabase) return
  pending.add(n)
  void supabase.rpc('city_key', { p_city: name }).then(({ data, error }) => {
    pending.delete(n)
    if (!error) keys.set((k) => ({ ...k, [n]: typeof data === 'string' ? data : '' }))
  })
}

/** city_key for a city name: undefined while it is being looked up. */
export function useCityKey(name: string): string | undefined {
  const map = keys.use()
  useEffect(() => lookup(name), [name])
  return name.trim() ? map[norm(name)] : ''
}

/** Last part of "Indiranagar, Bengaluru" (pincode removed). */
export const cityOf = (text: string) =>
  text
    .split(',')
    .map((x) => x.replace(/\b\d{6}\b/, '').trim())
    .filter(Boolean)
    .pop() ?? ''

/**
 * The customer's city: the address they picked for visits, else their profile
 * city, else where the browser says they are, else a city they chose. '' when
 * unknown (ask them).
 */
export function useCustomerCity(): { name: string; key: string | undefined } {
  const { current } = useLocation()
  const { profile } = useAuth()
  const detected = useDetectedPlace()
  const picked = useCity('')
  const fromAddress = current.id !== 'unset' && current.id !== 'gps' ? addressCity(current) : ''
  const fromGps = current.id === 'gps' ? addressCity(current) : ''
  const name = fromAddress || cityOf(profile?.city ?? '') || fromGps || cityOf(detected) || picked
  const key = useCityKey(name)
  return { name, key }
}

/** Free at `at`: duty switch on and, for a freelancer, inside one of their windows. */
export const availableAt = (n: Pick<Nurse, 'available' | 'isFreelance' | 'windows'>, at: Date) =>
  n.available && (!n.isFreelance || n.windows.some((w) => w.start <= at && w.end > at))

/** The window covering `at`, or the next one after it. */
export const nextWindow = (n: Pick<Nurse, 'windows'>, at = new Date()): AvailabilityWindow | undefined =>
  n.windows.find((w) => w.end > at)

/** Listed for a customer: free now, or (freelancer) with a window in the next week. */
export const listable = (n: Nurse, now = new Date()) =>
  n.available && (!n.isFreelance || n.windows.some((w) => w.end > now && w.start.getTime() < now.getTime() + 7 * 864e5))

export const inCity = (p: Pick<Nurse | Centre, 'cityKey'>, key: string | undefined) => !!key && p.cityKey === key

const time = (d: Date) => d.toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' })
const dayName = (d: Date, now = new Date()) => {
  const a = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
  const b = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
  const diff = Math.round((b - a) / 864e5)
  return diff === 0 ? 'Today' : diff === 1 ? 'Tomorrow' : d.toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short' })
}

/** "Today 12:00 pm – 9:00 pm" */
export const windowLabel = (w: AvailabilityWindow) => `${dayName(w.start)} ${time(w.start)} – ${time(w.end)}`

/** Short availability line for cards. */
export function availabilityText(n: Nurse, now = new Date()): string {
  if (!n.available) return 'Not taking visits right now'
  if (!n.isFreelance) return 'Available'
  const w = nextWindow(n, now)
  if (!w) return 'No free times set'
  if (w.start <= now) return `Available now · till ${time(w.end)}`
  return `Available ${windowLabel(w)}`
}

// ---- Booking times ----

export interface SlotOption {
  label: string
  /** null = instant (now). */
  at: Date | null
}

export const INSTANT_LABEL = '⚡ Instant (Arrives in 30–45 mins)'

/** Instant + the next start times (08:00, 11:00, 14:00, 17:00, 20:00) over the next 3 days. */
export function slotOptions(now = new Date()): SlotOption[] {
  const out: SlotOption[] = [{ label: INSTANT_LABEL, at: null }]
  const hours = [8, 11, 14, 17, 20]
  for (let d = 0; d < 3; d++) {
    for (const h of hours) {
      const at = new Date(now.getFullYear(), now.getMonth(), now.getDate() + d, h, 0, 0)
      if (at.getTime() < now.getTime() + 60 * 60_000) continue
      out.push({ label: `${dayName(at, now)} · ${time(at)}`, at })
    }
  }
  return out
}

/** Booking times a partner can take: all for full-time, only inside windows for freelancers. */
export const slotsFor = (n: Nurse | null | undefined, options: SlotOption[]) =>
  n ? options.filter((o) => availableAt(n, o.at ?? new Date())) : options

// ---- Reviews ----

export interface PublicReview {
  rating: number
  review: string
  /** "2026-11" style month, as public.partner_reviews_public gives it. */
  month: string
}

const reviewCache = new Map<string, PublicReview[]>()

/** A partner's published ratings & reviews (no customer names). null while loading. */
export function usePartnerReviews(partnerId: string): PublicReview[] | null {
  const [state, setState] = useState<{ id: string; list: PublicReview[] } | null>(null)
  useEffect(() => {
    if (reviewCache.has(partnerId) || !supabase) return
    let live = true
    void supabase
      .from('partner_reviews_public')
      .select('rating, review, reviewed_month')
      .eq('partner_id', partnerId)
      .order('reviewed_month', { ascending: false })
      .limit(30)
      .then(({ data, error }) => {
        const list = error
          ? []
          : ((data ?? []) as { rating: number; review: string | null; reviewed_month: string | null }[]).map((r) => ({
              rating: Number(r.rating) || 0,
              review: (r.review ?? '').trim(),
              month: r.reviewed_month ?? '',
            }))
        if (!error) reviewCache.set(partnerId, list)
        if (live) setState({ id: partnerId, list })
      })
    return () => {
      live = false
    }
  }, [partnerId])
  if (!supabase) return []
  return reviewCache.get(partnerId) ?? (state?.id === partnerId ? state.list : null)
}

/** "Nov 2026" from "2026-11" / an ISO date. */
export function monthLabel(m: string) {
  const d = new Date(m.length === 7 ? `${m}-01T00:00:00` : m)
  return Number.isNaN(d.getTime()) ? '' : d.toLocaleDateString('en-IN', { month: 'short', year: 'numeric' })
}

/**
 * Professionals a customer may see: approved partners in their own city who
 * are taking visits (a freelancer only with free time coming up).
 */
export function useNearbyNurses(filter: (n: Nurse) => boolean = () => true) {
  const city = useCustomerCity()
  const list = city.key ? nurses.filter((n) => inCity(n, city.key) && listable(n) && filter(n)) : []
  return { city: city.name, loading: !!city.name && city.key === undefined, list }
}
