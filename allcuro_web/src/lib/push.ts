import { useSyncExternalStore } from 'react'
import { supabase } from './supabase'

// Browser push notifications through Firebase Cloud Messaging (PUSH_SETUP.md).
//
// Off — every function here is a no-op — until the FIREBASE_* variables are set
// (vite.config.ts), and in browsers without service workers / Push API (e.g.
// iOS Safari outside a home-screen app). The in-page inbox (Realtime) works
// either way. The Firebase SDK is only downloaded once push is actually used.
//
// The browser's FCM token is stored with `register_push_token` (supabase/push.sql)
// for the customer site ('customer') or the partner portal ('partner'); a
// browser holds one token, so it belongs to whichever part of the site last
// turned push on. Every notification for that account and app is then pushed
// by the `push` Edge Function and shown by public/firebase-messaging-sw.js.

export type PushApp = 'customer' | 'partner'

const config = {
  apiKey: import.meta.env.FIREBASE_API_KEY as string,
  authDomain: import.meta.env.FIREBASE_AUTH_DOMAIN as string,
  projectId: import.meta.env.FIREBASE_PROJECT_ID as string,
  messagingSenderId: import.meta.env.FIREBASE_MESSAGING_SENDER_ID as string,
  appId: import.meta.env.FIREBASE_APP_ID as string,
}
const vapidKey = import.meta.env.FIREBASE_VAPID_KEY as string

const TOKEN_KEY = 'allcuro.pushToken'
const SW_URL = '/firebase-messaging-sw.js'

/** True when this build has Firebase keys and the browser can receive pushes. */
export const pushSupported =
  !!supabase &&
  !!(config.apiKey && config.projectId && config.messagingSenderId && config.appId && vapidKey) &&
  typeof window !== 'undefined' &&
  'serviceWorker' in navigator &&
  'PushManager' in window &&
  'Notification' in window

type Permission = NotificationPermission | 'unsupported'

// The permission, as a tiny store so the "Turn on" button updates after a click.
let permissionListeners: (() => void)[] = []
const readPermission = (): Permission => (pushSupported ? Notification.permission : 'unsupported')
const notifyPermission = () => permissionListeners.forEach((l) => l())

export function usePushPermission(): Permission {
  return useSyncExternalStore(
    (l) => {
      permissionListeners.push(l)
      return () => {
        permissionListeners = permissionListeners.filter((x) => x !== l)
      }
    },
    readPermission,
    () => 'unsupported' as Permission,
  )
}

async function messaging() {
  const [{ initializeApp, getApps }, m] = await Promise.all([import('firebase/app'), import('firebase/messaging')])
  if (!(await m.isSupported())) return null
  const app = getApps()[0] ?? initializeApp(config)
  return { m, messaging: m.getMessaging(app) }
}

async function register(app: PushApp): Promise<boolean> {
  if (!supabase) return false
  const fb = await messaging()
  if (!fb) return false
  const registration = await navigator.serviceWorker.register(SW_URL)
  const token = await fb.m.getToken(fb.messaging, { vapidKey, serviceWorkerRegistration: registration })
  if (!token) return false
  const { error } = await supabase.rpc('register_push_token', { p_token: token, p_platform: 'web', p_app: app })
  if (error) {
    console.warn('Push token not saved:', error.message)
    return false
  }
  localStorage.setItem(TOKEN_KEY, token)
  return true
}

/**
 * Asks the browser for permission (call it from a click) and registers this
 * browser for [app]. Resolves false when push is off, denied or failed.
 */
export async function enablePush(app: PushApp): Promise<boolean> {
  if (!pushSupported) return false
  try {
    const result = await Notification.requestPermission()
    notifyPermission()
    if (result !== 'granted') return false
    return await register(app)
  } catch (e) {
    console.warn('Push not enabled:', e)
    return false
  }
}

/**
 * Re-registers silently when permission was already granted (e.g. after
 * signing in again, or when FCM rotated the token). Never prompts.
 */
export async function syncPush(app: PushApp): Promise<void> {
  if (!pushSupported || Notification.permission !== 'granted') return
  try {
    await register(app)
  } catch (e) {
    console.warn('Push not synced:', e)
  }
}

/** Removes this browser's token from the account. Call BEFORE signing out. */
export async function disablePush(): Promise<void> {
  const token = localStorage.getItem(TOKEN_KEY)
  if (!token || !pushSupported) return
  localStorage.removeItem(TOKEN_KEY)
  try {
    await supabase?.rpc('unregister_push_token', { p_token: token })
  } catch {
    // Offline: the token is deleted below, so FCM rejects it and the server drops it.
  }
  try {
    const fb = await messaging()
    if (fb) await fb.m.deleteToken(fb.messaging)
  } catch {
    // Nothing more to do.
  }
}
