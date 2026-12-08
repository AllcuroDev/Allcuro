import { useEffect } from 'react'
import { memoryStore } from '../lib/store'
import { supabase } from '../lib/supabase'
import { toast } from '../lib/toast'
import { PR } from './routes'
import { usePartnerSession, usesNurseShell, type ProviderRole } from './session'

// The partner inbox — public.notifications rows with audience = 'partner'
// (supabase/FEATURES_API.md). Read-only to the partner except "mark read"
// (mark_notifications_read). New rows arrive over realtime (INSERT filtered
// by user_id) and pop a toast.

export type NotificationKind = 'order' | 'visit' | 'payment' | 'account' | 'sos' | 'payout' | 'general'

export interface PartnerNotification {
  id: string
  audience: 'customer' | 'partner' | 'admin'
  kind: NotificationKind
  title: string
  body: string
  order_id: string | null
  link: string
  read_at: string | null
  created_at: string
}

const COLS = 'id, audience, kind, title, body, order_id, link, read_at, created_at'

export interface InboxState {
  userId: string | null
  phase: 'idle' | 'loading' | 'ready' | 'error' | 'offline'
  items: PartnerNotification[]
}

export const inboxStore = memoryStore<InboxState>({ userId: null, phase: 'idle', items: [] })
export const useInbox = () => inboxStore.use()

export const unreadCount = (items: PartnerNotification[]) => items.filter((n) => !n.read_at).length

async function load(userId: string) {
  if (!supabase) return
  const { data, error } = await supabase
    .from('notifications')
    .select(COLS)
    .eq('user_id', userId)
    .eq('audience', 'partner')
    .order('created_at', { ascending: false })
    .limit(50)
  if (inboxStore.get().userId !== userId) return
  if (error) {
    inboxStore.set((s) => ({ ...s, phase: s.phase === 'ready' ? 'ready' : 'error' }))
    return
  }
  inboxStore.set({ userId, phase: 'ready', items: (data ?? []) as PartnerNotification[] })
}

function startSync(loggedIn: boolean): () => void {
  if (!supabase) {
    inboxStore.set({ userId: null, phase: 'offline', items: [] })
    return () => {}
  }
  if (!loggedIn) {
    inboxStore.set({ userId: null, phase: 'idle', items: [] })
    return () => {}
  }
  const db = supabase
  let stop: () => void = () => {}
  let cancelled = false
  void (async () => {
    const { data } = await db.auth.getSession()
    const userId = data.session?.user.id ?? null
    if (cancelled) return
    if (!userId) {
      inboxStore.set({ userId: null, phase: 'idle', items: [] })
      return
    }
    inboxStore.set((s) => (s.userId === userId ? s : { userId, phase: 'loading', items: [] }))
    void load(userId)
    const channel = db
      .channel(`partner-inbox-${userId}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notifications', filter: `user_id=eq.${userId}` }, (payload) => {
        const row = payload.new as PartnerNotification
        if (!row?.id || row.audience !== 'partner') return
        inboxStore.set((s) => (s.items.some((n) => n.id === row.id) ? s : { ...s, items: [row, ...s.items].slice(0, 50) }))
        toast(row.body ? `${row.title} — ${row.body}` : row.title, row.kind === 'sos' ? 'danger' : 'info')
      })
      .subscribe()
    const onVisible = () => document.visibilityState === 'visible' && void load(userId)
    document.addEventListener('visibilitychange', onVisible)
    stop = () => {
      document.removeEventListener('visibilitychange', onVisible)
      void db.removeChannel(channel)
    }
  })()
  return () => {
    cancelled = true
    stop()
  }
}

/** Mounted once by PartnerApp. */
export function NotificationsSync() {
  const loggedIn = usePartnerSession().isLoggedIn
  useEffect(() => startSync(loggedIn), [loggedIn])
  return null
}

/** Marks these (or, with no ids, all) notifications read — locally at once, then on the server. */
export async function markRead(ids?: string[]) {
  const now = new Date().toISOString()
  const before = inboxStore.get().items
  const targets = ids ?? before.filter((n) => !n.read_at).map((n) => n.id)
  if (!targets.length) return
  inboxStore.set((s) => ({ ...s, items: s.items.map((n) => (!n.read_at && targets.includes(n.id) ? { ...n, read_at: now } : n)) }))
  if (!supabase) return
  // Always explicit ids: null would also mark this account's customer-site notifications read.
  const { error } = await supabase.rpc('mark_notifications_read', { p_ids: targets })
  if (error) {
    console.warn('Notifications not marked read:', error.message)
    inboxStore.set((s) => ({ ...s, items: before }))
  }
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

/** Where tapping a notification goes in the portal (null = nowhere). */
export function notificationTarget(n: PartnerNotification, role: ProviderRole | null): string | null {
  const nurse = usesNurseShell(role)
  // The apps' link format: '/nurse/visits/<order id>'.
  const visit = n.link.match(/^\/nurse\/visits?\/([^/?#]+)/)
  if (visit && UUID.test(visit[1])) return nurse ? PR.nurseVisit(visit[1]) : null
  if (n.link.startsWith('/partner/')) return n.link
  // A new paid admission (supabase/centre_admissions.sql links '/centre/requests').
  if (n.link.startsWith('/centre/requests')) return nurse ? null : PR.centreRequests
  if (n.kind === 'payout') return nurse ? PR.nurseEarnings : PR.centreRevenue
  if (n.kind === 'visit' && n.order_id && nurse) return PR.nurseVisit(n.order_id)
  if (n.kind === 'account') return PR.profile
  return null
}
