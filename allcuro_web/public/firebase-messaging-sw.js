/* ALLCURO push service worker (src/lib/push.ts registers it; PUSH_SETUP.md).
 *
 * FCM delivers a Web Push whose data is JSON: { notification: { title, body },
 * data: { notification_id, audience, kind, link, order_id }, ... } (sent by the
 * `push` Edge Function). No Firebase SDK is needed here: this worker shows the
 * notification and, on click, opens the matching page of the site.
 */

self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()))

self.addEventListener('push', (event) => {
  let payload = {}
  try {
    payload = event.data ? event.data.json() : {}
  } catch {
    return
  }
  const note = payload.notification || {}
  const data = payload.data || {}
  const title = note.title || data.title
  if (!title) return

  event.waitUntil(
    (async () => {
      // A visible ALLCURO tab already shows it (in-page toast via Realtime).
      const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
      if (windows.some((w) => w.visibilityState === 'visible' && w.focused)) return
      await self.registration.showNotification(title, {
        body: note.body || data.body || '',
        icon: '/icon-192.png',
        badge: '/icon-192.png',
        tag: data.notification_id || undefined,
        data,
      })
    })(),
  )
})

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

// Same mapping as the site's bells (src/state/notifications.ts notificationPath,
// src/partner/notifications.ts notificationTarget).
function pathFor(data) {
  const link = typeof data.link === 'string' ? data.link : ''
  const safe = link.startsWith('/') && !link.startsWith('//')
  if (data.audience === 'partner') {
    const visit = link.match(/^\/nurse\/visits?\/([^/?#]+)/)
    if (visit && UUID.test(visit[1])) return '/partner/nurse/visit/' + visit[1]
    if (link.startsWith('/partner/')) return link
    if (link.startsWith('/centre/requests')) return '/partner/centre/requests'
    if (data.kind === 'account') return '/partner/profile'
    return '/partner'
  }
  if (safe) return link
  if (data.order_id && UUID.test(data.order_id)) return '/bookings/' + data.order_id
  return '/'
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close()
  const url = new URL(pathFor(event.notification.data || {}), self.location.origin).href
  event.waitUntil(
    (async () => {
      const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
      const tab = windows.find((w) => new URL(w.url).origin === self.location.origin)
      if (tab) {
        await tab.focus()
        if ('navigate' in tab) return tab.navigate(url)
        return
      }
      return self.clients.openWindow(url)
    })(),
  )
})
