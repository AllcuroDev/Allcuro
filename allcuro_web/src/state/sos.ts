import { useEffect } from 'react'
import { memoryStore } from '../lib/store'
import { supabase } from '../lib/supabase'

// Customer SOS during a home visit: public.sos_alerts via raise_sos()
// (supabase/features.sql). The care desk acknowledges / resolves it from the
// admin panel; the status reaches the customer over Realtime. SOS never
// replaces a phone call — the dialog always offers 112 and the care desk.

export type SosStatus = 'open' | 'acknowledged' | 'resolved'

export interface SosAlert {
  id: string
  order_id: string | null
  status: SosStatus
  note: string
  resolution_note: string
  created_at: string
  acknowledged_at: string | null
  resolved_at: string | null
}

export const sosAvailable = !!supabase

const COLUMNS = 'id, order_id, status, note, resolution_note, created_at, acknowledged_at, resolved_at'

/** Latest alert per order id (raised by this customer). */
const alerts = memoryStore<Record<string, SosAlert>>({})

const keep = (a: SosAlert) => {
  if (!a.order_id) return
  const key = a.order_id
  alerts.set((s) => (s[key] && s[key].created_at > a.created_at ? s : { ...s, [key]: a }))
}

/** The device's position, only if location access is already allowed — never waits on a prompt. */
async function devicePosition(): Promise<{ lat: number; lng: number } | null> {
  if (!('geolocation' in navigator)) return null
  try {
    const perm = await navigator.permissions?.query({ name: 'geolocation' })
    if (perm && perm.state !== 'granted') return null
  } catch {
    // No Permissions API: try anyway, bounded by the timeout below.
  }
  return new Promise((resolve) => {
    const timer = setTimeout(() => resolve(null), 4000)
    navigator.geolocation.getCurrentPosition(
      (p) => {
        clearTimeout(timer)
        resolve({ lat: p.coords.latitude, lng: p.coords.longitude })
      },
      () => {
        clearTimeout(timer)
        resolve(null)
      },
      { enableHighAccuracy: true, timeout: 4000, maximumAge: 60000 },
    )
  })
}

/** Raises an SOS for this booking (with the device location when allowed). */
export async function raiseSos(orderId: string, note: string) {
  if (!supabase) throw new Error('SOS alerts aren’t available in this build. Please call instead.')
  const at = await devicePosition()
  const { data, error } = await supabase.rpc('raise_sos', {
    p_order: orderId,
    p_lat: at?.lat ?? null,
    p_lng: at?.lng ?? null,
    p_note: note.trim(),
  })
  if (error) throw new Error(error.message || 'We couldn’t send the alert. Please call the care desk.')
  const row = (Array.isArray(data) ? data[0] : data) as SosAlert | null
  if (row) keep(row)
  return { alert: row, located: !!at }
}

let users = 0
let live = false
let stopLive: (() => void) | null = null

async function startLive() {
  if (!supabase || live) return
  live = true
  const db = supabase
  const { data } = await db.auth.getSession()
  const uid = data.session?.user.id
  if (!uid || users === 0) {
    live = false
    return
  }
  const channel = db
    .channel(`customer-sos:${uid}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'sos_alerts', filter: `raised_by=eq.${uid}` }, (p) => {
      if (p.eventType !== 'DELETE') keep(p.new as SosAlert)
    })
    .subscribe()
  stopLive = () => void db.removeChannel(channel)
}

async function fetchLatest(orderId: string) {
  if (!supabase) return
  const { data } = await supabase
    .from('sos_alerts')
    .select(COLUMNS)
    .eq('order_id', orderId)
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle<SosAlert>()
  if (data) keep(data)
}

/** This customer's latest SOS for a booking (null if none), kept live. */
export function useSosAlert(orderId: string): SosAlert | null {
  const all = alerts.use()
  useEffect(() => {
    if (!supabase) return
    users++
    void fetchLatest(orderId)
    void startLive()
    // Catch up after the tab was in the background (Realtime may have dropped).
    const onVisible = () => document.visibilityState === 'visible' && void fetchLatest(orderId)
    document.addEventListener('visibilitychange', onVisible)
    return () => {
      document.removeEventListener('visibilitychange', onVisible)
      if (--users === 0) {
        stopLive?.()
        stopLive = null
        live = false
      }
    }
  }, [orderId])
  return all[orderId] ?? null
}

export const sosStatusText: Record<SosStatus, string> = {
  open: 'Alert sent · the care desk has been notified',
  acknowledged: 'The care desk is on it',
  resolved: 'Resolved',
}
