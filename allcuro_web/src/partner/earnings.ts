import { useEffect } from 'react'
import { memoryStore } from '../lib/store'
import { supabase } from '../lib/supabase'

// Earnings & payouts — public.partner_earnings / partner_payouts
// (supabase/FEATURES_API.md). The database writes an earning when an order the
// partner served completes; ALLCURO bundles pending earnings into a payout and
// marks it paid with the bank reference. Partners only read their own rows.

export type EarningStatus = 'pending' | 'processing' | 'paid' | 'on_hold'
export type PayoutStatus = 'processing' | 'paid' | 'failed'

export interface Earning {
  id: string
  order_id: string
  order_code: string
  title: string
  gross: number
  commission_percent: number
  commission: number
  amount: number
  status: EarningStatus
  payout_id: string | null
  earned_at: string
}

export interface Payout {
  id: string
  amount: number
  earnings_count: number
  period_start: string | null
  period_end: string | null
  method: string
  reference: string
  status: PayoutStatus
  note: string
  created_at: string
  paid_at: string | null
}

export interface EarningsData {
  /** offline = built without Supabase; none = no partner row for this role yet. */
  phase: 'loading' | 'ready' | 'error' | 'offline' | 'none'
  earnings: Earning[]
  payouts: Payout[]
  error: string | null
}

const n = (v: unknown) => (typeof v === 'number' ? v : Number(v) || 0)

const earningFrom = (r: Record<string, unknown>): Earning => ({
  ...(r as unknown as Earning),
  gross: n(r.gross),
  commission_percent: n(r.commission_percent),
  commission: n(r.commission),
  amount: n(r.amount),
})

const payoutFrom = (r: Record<string, unknown>): Payout => ({ ...(r as unknown as Payout), amount: n(r.amount), earnings_count: n(r.earnings_count) })

const EARNING_COLS = 'id, order_id, order_code, title, gross, commission_percent, commission, amount, status, payout_id, earned_at'
const PAYOUT_COLS = 'id, amount, earnings_count, period_start, period_end, method, reference, status, note, created_at, paid_at'

const earningsStore = memoryStore<EarningsData & { partnerId: string | null }>({
  partnerId: null,
  phase: 'loading',
  earnings: [],
  payouts: [],
  error: null,
})

function startSync(partnerId: string | null): () => void {
  if (!supabase || !partnerId) {
    earningsStore.set({ partnerId, phase: !supabase ? 'offline' : 'none', earnings: [], payouts: [], error: null })
    return () => {}
  }
  const db = supabase
  let alive = true
  const load = async () => {
    const [e, p] = await Promise.all([
      db.from('partner_earnings').select(EARNING_COLS).eq('partner_id', partnerId).order('earned_at', { ascending: false }).limit(500),
      db.from('partner_payouts').select(PAYOUT_COLS).eq('partner_id', partnerId).order('created_at', { ascending: false }).limit(200),
    ])
    if (!alive) return
    const error = e.error ?? p.error
    if (error) {
      earningsStore.set((d) => ({ ...d, phase: d.phase === 'ready' ? 'ready' : 'error', error: error.message }))
      return
    }
    earningsStore.set({
      partnerId,
      phase: 'ready',
      earnings: ((e.data ?? []) as Record<string, unknown>[]).map(earningFrom),
      payouts: ((p.data ?? []) as Record<string, unknown>[]).map(payoutFrom),
      error: null,
    })
  }
  const cached = earningsStore.get()
  if (cached.partnerId !== partnerId) earningsStore.set({ partnerId, phase: 'loading', earnings: [], payouts: [], error: null })
  void load()

  // Any change (new earning, payout created / settled) → reload both, since a
  // payout moves several earnings at once.
  let timer = 0
  const reload = () => {
    window.clearTimeout(timer)
    timer = window.setTimeout(() => void load(), 250)
  }
  const channel = db
    .channel(`partner-earnings-${partnerId}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'partner_earnings', filter: `partner_id=eq.${partnerId}` }, reload)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'partner_payouts', filter: `partner_id=eq.${partnerId}` }, reload)
    .subscribe()
  const onVisible = () => document.visibilityState === 'visible' && reload()
  document.addEventListener('visibilitychange', onVisible)
  return () => {
    alive = false
    window.clearTimeout(timer)
    document.removeEventListener('visibilitychange', onVisible)
    void db.removeChannel(channel)
  }
}

/** Loads the partner's earnings and payouts and keeps them live (realtime on both tables) while mounted. */
export function useEarnings(partnerId: string | null | undefined): EarningsData {
  const id = partnerId ?? null
  useEffect(() => startSync(id), [id])
  const data = earningsStore.use()
  // Until the effect runs for a new id, don't show another partner's rows.
  return data.partnerId === id ? data : { phase: !supabase ? 'offline' : id ? 'loading' : 'none', earnings: [], payouts: [], error: null }
}

/** Totals for the summary tiles. "This month" = earned since the 1st (local time), any status except on hold. */
export function earningTotals(earnings: Earning[]) {
  const start = new Date()
  start.setDate(1)
  start.setHours(0, 0, 0, 0)
  const sum = (f: (e: Earning) => boolean) => earnings.filter(f).reduce((t, e) => t + e.amount, 0)
  return {
    pending: sum((e) => e.status === 'pending'),
    processing: sum((e) => e.status === 'processing'),
    paid: sum((e) => e.status === 'paid'),
    onHold: sum((e) => e.status === 'on_hold'),
    thisMonth: sum((e) => e.status !== 'on_hold' && new Date(e.earned_at) >= start),
  }
}

/** The commission rate(s) in the partner's rows: one value, a range, or null when there are none yet. */
export function commissionText(earnings: Earning[], plural = 'visits'): string | null {
  if (!earnings.length) return null
  const rates = [...new Set(earnings.map((e) => e.commission_percent))].sort((a, b) => a - b)
  const fmt = (x: number) => `${Number.isInteger(x) ? x : x.toFixed(1)}%`
  // The newest earning carries the current rate.
  return rates.length === 1 ? fmt(rates[0]) : `${fmt(earnings[0].commission_percent)} (earlier ${plural} ${rates.filter((r) => r !== earnings[0].commission_percent).map(fmt).join(', ')})`
}

export const EARNING_STATUS: Record<EarningStatus, { label: string; tone: 'ok' | 'warn' | 'info' | 'danger' }> = {
  pending: { label: 'Pending', tone: 'warn' },
  processing: { label: 'Processing', tone: 'info' },
  paid: { label: 'Paid', tone: 'ok' },
  on_hold: { label: 'On hold', tone: 'danger' },
}

export const PAYOUT_STATUS: Record<PayoutStatus, { label: string; tone: 'ok' | 'info' | 'danger' }> = {
  processing: { label: 'Processing', tone: 'info' },
  paid: { label: 'Paid', tone: 'ok' },
  failed: { label: 'Failed', tone: 'danger' },
}

export const shortDate = (iso: string | null) =>
  iso ? new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : '—'
