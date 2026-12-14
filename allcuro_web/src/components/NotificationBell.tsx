import { useEffect, useId, useRef, useState } from 'react'
import { timeAgo, useNow } from '../lib/format'
import { navigate } from '../router'
import { useAuth } from '../state/auth'
import {
  markNotificationsRead,
  notificationPath,
  notificationsAvailable,
  useNotifications,
  type AppNotification,
} from '../state/notifications'
import { BellIcon, CloseIcon } from './Icons'
import { PushPrompt } from './PushPrompt'
import { Spinner } from './ui'

// Header bell for signed-in customers: unread count, and a panel of booking
// updates (newest first). Opening one marks it read and goes to its booking.
export function NotificationBell() {
  const { isLoggedIn } = useAuth()
  if (!notificationsAvailable || !isLoggedIn) return null
  return <Bell />
}

function Bell() {
  const { items, unread, status } = useNotifications()
  const [open, setOpen] = useState(false)
  const wrap = useRef<HTMLDivElement>(null)
  const button = useRef<HTMLButtonElement>(null)
  const panel = useRef<HTMLDivElement>(null)
  const panelId = useId()
  const titleId = useId()
  const now = useNow(60_000)

  const close = (refocus = true) => {
    setOpen(false)
    if (refocus) button.current?.focus()
  }

  useEffect(() => {
    if (!open) return
    // Focus moves into the panel; Escape or a click outside closes it.
    panel.current?.focus()
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault()
        setOpen(false)
        button.current?.focus()
      }
    }
    const onPointer = (e: PointerEvent) => {
      if (!wrap.current?.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('keydown', onKey)
    document.addEventListener('pointerdown', onPointer)
    return () => {
      document.removeEventListener('keydown', onKey)
      document.removeEventListener('pointerdown', onPointer)
    }
  }, [open])

  const openItem = (n: AppNotification) => {
    void markNotificationsRead([n.id])
    const to = notificationPath(n)
    close(!to)
    if (to) navigate(to)
  }

  const label = unread ? `Notifications, ${unread} unread` : 'Notifications'

  return (
    <div
      className="notif"
      ref={wrap}
      onBlur={(e) => {
        // Tabbing out of the panel closes it.
        if (open && !wrap.current?.contains(e.relatedTarget as Node | null) && e.relatedTarget) setOpen(false)
      }}
    >
      <button
        ref={button}
        type="button"
        className="notif-btn"
        aria-label={label}
        aria-expanded={open}
        aria-controls={panelId}
        aria-haspopup="dialog"
        onClick={() => setOpen((o) => !o)}
      >
        <BellIcon />
        {unread > 0 && (
          <span className="notif-count" aria-hidden="true">
            {unread > 9 ? '9+' : unread}
          </span>
        )}
      </button>

      {open && (
        <div ref={panel} id={panelId} className="notif-panel" role="dialog" aria-labelledby={titleId} tabIndex={-1}>
          <div className="notif-head">
            <h2 id={titleId}>Notifications</h2>
            {unread > 0 && (
              <button type="button" className="notif-link" onClick={() => void markNotificationsRead()}>
                Mark all read
              </button>
            )}
            <button type="button" className="notif-close" onClick={() => close()} aria-label="Close notifications">
              <CloseIcon size={18} />
            </button>
          </div>

          <PushPrompt app="customer" />

          {status === 'loading' && !items.length ? (
            <p className="notif-empty">
              <Spinner /> Loading…
            </p>
          ) : status === 'error' && !items.length ? (
            <p className="notif-empty">We couldn’t load your notifications. Please try again later.</p>
          ) : !items.length ? (
            <p className="notif-empty">No notifications yet. Updates about your bookings will appear here.</p>
          ) : (
            <ul className="notif-list">
              {items.map((n) => (
                <li key={n.id}>
                  <button
                    type="button"
                    className={`notif-item ${n.read_at ? '' : 'is-unread'}`}
                    onClick={() => openItem(n)}
                  >
                    {!n.read_at && <span className="notif-dot" aria-hidden="true" />}
                    <span className="notif-text">
                      <strong>
                        {n.title}
                        {!n.read_at && <span className="sr-only"> (unread)</span>}
                      </strong>
                      {n.body && <span>{n.body}</span>}
                      <time dateTime={n.created_at}>{timeAgo(n.created_at, now)}</time>
                    </span>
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
