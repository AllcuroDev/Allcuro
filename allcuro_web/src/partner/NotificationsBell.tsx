import { useEffect, useId, useRef, useState } from 'react'
import { PushPrompt } from '../components/PushPrompt'
import { navigate } from '../router'
import { markRead, notificationTarget, unreadCount, useInbox, type NotificationKind, type PartnerNotification } from './notifications'
import { usePartnerSession } from './session'
import { PIcon, type PIconName } from './ui'

// Header bell + inbox panel (desktop top bar and the phone header).

const KIND_ICON: Record<NotificationKind, PIconName> = {
  order: 'clipboard',
  visit: 'navigate',
  payment: 'rupee',
  account: 'shield',
  sos: 'sos',
  payout: 'wallet',
  general: 'bell',
}

function ago(iso: string) {
  const mins = Math.round((Date.now() - new Date(iso).getTime()) / 60_000)
  if (mins < 1) return 'Just now'
  if (mins < 60) return `${mins} min ago`
  const hrs = Math.round(mins / 60)
  if (hrs < 24) return `${hrs} hr${hrs > 1 ? 's' : ''} ago`
  return new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short' })
}

export function NotificationsBell({ light = false }: { light?: boolean }) {
  const { items, phase } = useInbox()
  const role = usePartnerSession().role
  const [open, setOpen] = useState(false)
  const wrap = useRef<HTMLDivElement>(null)
  const panelId = useId()
  const unread = unreadCount(items)

  useEffect(() => {
    if (!open) return
    const onDown = (e: PointerEvent) => {
      if (wrap.current && !wrap.current.contains(e.target as Node)) setOpen(false)
    }
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    document.addEventListener('pointerdown', onDown)
    document.addEventListener('keydown', onKey)
    return () => {
      document.removeEventListener('pointerdown', onDown)
      document.removeEventListener('keydown', onKey)
    }
  }, [open])

  const tap = (n: PartnerNotification) => {
    if (!n.read_at) void markRead([n.id])
    const to = notificationTarget(n, role)
    if (to) {
      setOpen(false)
      navigate(to)
    }
  }

  return (
    <div className="p-bell" ref={wrap}>
      <button
        type="button"
        className={`p-round ${light ? 'p-round-light' : ''}`}
        aria-label={unread ? `Notifications, ${unread} unread` : 'Notifications'}
        aria-expanded={open}
        aria-controls={panelId}
        onClick={() => setOpen((o) => !o)}
      >
        <PIcon name="bell" size={19} />
        {unread > 0 && <span className="p-dot">{unread > 9 ? '9+' : unread}</span>}
      </button>
      {open && (
        <div className="p-bell-panel" id={panelId} role="region" aria-label="Notifications">
          <div className="p-bell-head">
            <strong>Notifications</strong>
            {unread > 0 && (
              <button type="button" className="p-bell-all" onClick={() => void markRead()}>
                Mark all read
              </button>
            )}
          </div>
          <PushPrompt app="partner" />
          {items.length === 0 ? (
            <p className="p-bell-empty">
              {phase === 'loading' ? 'Loading…' : phase === 'offline' ? 'Notifications aren’t available in this build.' : 'No notifications yet. New visits, approvals and payouts show up here.'}
            </p>
          ) : (
            <ul className="p-bell-list">
              {items.map((n) => (
                <li key={n.id}>
                  <button type="button" className={`p-bell-item ${n.read_at ? '' : 'is-unread'} ${n.kind === 'sos' ? 'is-sos' : ''}`} onClick={() => tap(n)}>
                    <span className="p-bell-icon">
                      <PIcon name={KIND_ICON[n.kind] ?? 'bell'} size={17} />
                    </span>
                    <span className="p-bell-text">
                      <strong>{n.title}</strong>
                      {n.body && <span>{n.body}</span>}
                      <small>{ago(n.created_at)}</small>
                    </span>
                    {!n.read_at && <span className="p-bell-unread" aria-label="Unread" />}
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  )
}
