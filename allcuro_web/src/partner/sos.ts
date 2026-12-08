import { memoryStore } from '../lib/store'
import { supabase } from '../lib/supabase'
import { toast } from '../lib/toast'

// Emergency SOS — public.raise_sos + sos_alerts (supabase/FEATURES_API.md).
// Raising one alerts every ALLCURO admin (with the device location when the
// browser gives it); the admin acknowledges / resolves it and the status comes
// back here live. It never replaces the phone call — the dialog keeps 112 and
// the care desk one tap away.

export type SosStatus = 'open' | 'acknowledged' | 'resolved'

export interface SosAlert {
  id: string
  order_id: string | null
  lat: number | null
  lng: number | null
  note: string
  status: SosStatus
  acknowledged_at: string | null
  resolved_at: string | null
  resolution_note: string
  created_at: string
}

const COLS = 'id, order_id, lat, lng, note, status, acknowledged_at, resolved_at, resolution_note, created_at'

export interface SosState {
  alert: SosAlert | null
  sending: boolean
}

export const sosStore = memoryStore<SosState>({ alert: null, sending: false })
export const useSos = () => sosStore.use()

export const sosAvailable = () => !!supabase

/** The device position, if the partner allows it (asks once; gives up after ~8 seconds). */
async function currentFix(): Promise<{ lat: number; lng: number } | null> {
  if (typeof navigator === 'undefined' || !navigator.geolocation) return null
  try {
    const p = await navigator.permissions?.query({ name: 'geolocation' as PermissionName })
    if (p?.state === 'denied') return null
  } catch {
    // Permissions API missing (older Safari): just ask.
  }
  return new Promise((resolve) => {
    // The geolocation timeout doesn't run while the permission prompt is open,
    // so cap the whole wait: the alert must go out even if the prompt is ignored.
    const cap = window.setTimeout(() => resolve(null), 8000)
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        window.clearTimeout(cap)
        resolve({ lat: pos.coords.latitude, lng: pos.coords.longitude })
      },
      () => {
        window.clearTimeout(cap)
        resolve(null)
      },
      { enableHighAccuracy: true, timeout: 6000, maximumAge: 60_000 },
    )
  })
}

// ---------------------------------------------------------------- live status

let watching: { id: string; stop: () => void } | null = null

function applyAlert(next: SosAlert) {
  const before = sosStore.get().alert
  sosStore.set((s) => ({ ...s, alert: next }))
  if (before?.id === next.id && before.status !== next.status) {
    if (next.status === 'acknowledged') toast('ALLCURO has your SOS and is calling you.', 'info')
    if (next.status === 'resolved') toast('Your SOS is marked resolved.', 'success')
  }
  if (next.status === 'resolved') unwatch()
  else watch(next.id)
}

function unwatch() {
  watching?.stop()
  watching = null
}

/** Follows one alert until it's resolved: realtime, plus a slow poll in case the socket drops. */
function watch(id: string) {
  if (!supabase || watching?.id === id) return
  unwatch()
  const db = supabase
  const refresh = async () => {
    const { data } = await db.from('sos_alerts').select(COLS).eq('id', id).maybeSingle<SosAlert>()
    if (data) applyAlert(data)
  }
  const channel = db
    .channel(`partner-sos-${id}`)
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'sos_alerts', filter: `id=eq.${id}` }, (payload) => {
      const row = payload.new as Partial<SosAlert>
      const cur = sosStore.get().alert
      if (cur?.id === id) applyAlert({ ...cur, ...row } as SosAlert)
    })
    .subscribe()
  const poll = window.setInterval(() => document.visibilityState === 'visible' && void refresh(), 20_000)
  watching = {
    id,
    stop: () => {
      window.clearInterval(poll)
      void db.removeChannel(channel)
    },
  }
}

/** Picks up an unresolved alert raised in the last 12 hours (e.g. after a reload). */
export async function loadRecentSos() {
  if (!supabase || sosStore.get().alert) return
  const { data: auth } = await supabase.auth.getSession()
  const uid = auth.session?.user.id
  if (!uid) return
  const since = new Date(Date.now() - 12 * 3600_000).toISOString()
  const { data } = await supabase
    .from('sos_alerts')
    .select(COLS)
    .eq('raised_by', uid)
    .neq('status', 'resolved')
    .gte('created_at', since)
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle<SosAlert>()
  if (data && !sosStore.get().alert) applyAlert(data)
}

/** Raises an SOS (for a booking, or none), with the device location when allowed. Throws with a message to show. */
export async function raiseSos(orderId: string | null, note = ''): Promise<SosAlert> {
  if (!supabase) throw new Error('SOS alerts aren’t available in this build — call instead.')
  if (sosStore.get().sending) throw new Error('Already sending your alert…')
  sosStore.set((s) => ({ ...s, sending: true }))
  try {
    const fix = await currentFix()
    const order = orderId && /^[0-9a-f-]{36}$/i.test(orderId) ? orderId : null
    const send = (p_order: string | null) =>
      supabase!.rpc('raise_sos', { p_order, p_lat: fix?.lat ?? null, p_lng: fix?.lng ?? null, p_note: note.trim() })
    let { data, error } = await send(order)
    // raise_sos refuses a booking that's no longer this partner's (reassigned
    // meanwhile); an emergency must still get through, so send it without one.
    if (error && order) ({ data, error } = await send(null))
    if (error) throw new Error(error.message || 'Couldn’t send the alert. Call instead.')
    const alert = (Array.isArray(data) ? data[0] : data) as SosAlert | null
    if (!alert?.id) throw new Error('Couldn’t send the alert. Call instead.')
    sosStore.set((s) => ({ ...s, alert }))
    watch(alert.id)
    return alert
  } finally {
    sosStore.set((s) => ({ ...s, sending: false }))
  }
}

/** Clears a resolved alert so a new one can be raised from the dialog. */
export const dismissSos = () => {
  unwatch()
  sosStore.set({ alert: null, sending: false })
}
