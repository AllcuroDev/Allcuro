import type { RealtimeChannel } from '@supabase/supabase-js'
import { memoryStore } from '../lib/store'
import { supabase } from '../lib/supabase'
import { toast } from '../lib/toast'

// The signed-in customer's inbox: public.notifications (supabase/features.sql),
// rows with audience = 'customer', newest first, kept live over Realtime.
// Without Supabase keys there is no inbox (and no bell).

export interface AppNotification {
  id: string
  kind: 'order' | 'visit' | 'payment' | 'account' | 'sos' | 'payout' | 'general'
  title: string
  body: string
  order_id: string | null
  link: string
  read_at: string | null
  created_at: string
  audience?: string
}

interface InboxState {
  uid: string | null
  status: 'idle' | 'loading' | 'ready' | 'error'
  items: AppNotification[]
}

export const notificationsAvailable = !!supabase

const inbox = memoryStore<InboxState>({ uid: null, status: 'idle', items: [] })

const COLUMNS = 'id, kind, title, body, order_id, link, read_at, created_at, audience'
const byNewest = (a: AppNotification, b: AppNotification) => b.created_at.localeCompare(a.created_at)

let channel: RealtimeChannel | null = null

function stop() {
  if (channel && supabase) void supabase.removeChannel(channel)
  channel = null
}

async function start(uid: string) {
  if (!supabase) return
  const db = supabase
  if (inbox.get().uid === uid && channel) return
  stop()
  inbox.set({ uid, status: 'loading', items: [] })
  channel = db
    .channel(`customer-notifications:${uid}`)
    .on(
      'postgres_changes',
      { event: 'INSERT', schema: 'public', table: 'notifications', filter: `user_id=eq.${uid}` },
      (p) => {
        const row = p.new as AppNotification
        if (row.audience && row.audience !== 'customer') return
        if (inbox.get().items.some((n) => n.id === row.id)) return
        inbox.set((s) => ({ ...s, items: [row, ...s.items].sort(byNewest) }))
        toast(`🔔 ${row.title}`, 'info')
      },
    )
    .on(
      'postgres_changes',
      { event: 'UPDATE', schema: 'public', table: 'notifications', filter: `user_id=eq.${uid}` },
      // Read in another tab or app: keep the badge in step.
      (p) => {
        const row = p.new as AppNotification
        inbox.set((s) => ({ ...s, items: s.items.map((n) => (n.id === row.id ? { ...n, read_at: row.read_at } : n)) }))
      },
    )
    .subscribe()
  const { data, error } = await db
    .from('notifications')
    .select(COLUMNS)
    .eq('user_id', uid)
    .eq('audience', 'customer')
    .order('created_at', { ascending: false })
    .limit(50)
  if (inbox.get().uid !== uid) return
  if (error) inbox.set((s) => ({ ...s, status: 'error' }))
  else
    inbox.set((s) => {
      const fetched = (data ?? []) as AppNotification[]
      // Keep anything Realtime delivered while the query was in flight.
      const extra = s.items.filter((n) => !fetched.some((f) => f.id === n.id))
      return { ...s, status: 'ready', items: [...extra, ...fetched].sort(byNewest) }
    })
}

if (supabase) {
  supabase.auth.onAuthStateChange((event, session) => {
    const uid = session?.user.id ?? null
    if (!uid) {
      stop()
      inbox.set({ uid: null, status: 'idle', items: [] })
    } else if (event === 'INITIAL_SESSION' || event === 'SIGNED_IN') {
      // Defer: auth callbacks must not await other Supabase calls.
      setTimeout(() => void start(uid), 0)
    }
  })
}

export function useNotifications() {
  const state = inbox.use()
  return { ...state, unread: state.items.filter((n) => !n.read_at).length }
}

/** Marks these notifications read (all when no ids are given). */
export async function markNotificationsRead(ids?: string[]) {
  if (!supabase) return
  const stamp = new Date().toISOString()
  const hit = (n: AppNotification) => !n.read_at && (!ids || ids.includes(n.id))
  const changed = new Set(inbox.get().items.filter(hit).map((n) => n.id))
  if (!changed.size) return
  inbox.set((s) => ({ ...s, items: s.items.map((n) => (changed.has(n.id) ? { ...n, read_at: stamp } : n)) }))
  // Always the explicit ids: p_ids = null would also clear this account's partner-portal notifications.
  const { error } = await supabase.rpc('mark_notifications_read', { p_ids: [...changed] })
  // Put the badge back if the server didn't take it.
  if (error) inbox.set((s) => ({ ...s, items: s.items.map((n) => (changed.has(n.id) ? { ...n, read_at: null } : n)) }))
}

/** Where a notification leads on this site ('' when it has nowhere to go). */
export function notificationPath(n: AppNotification) {
  if (n.link.startsWith('/') && !n.link.startsWith('//')) return n.link
  return n.order_id ? `/bookings/${n.order_id}` : ''
}
