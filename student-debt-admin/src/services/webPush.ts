import type { User } from 'firebase/auth'
import api from './api'

export type WebPushStatus = 'unsupported' | 'granted' | 'denied' | 'default'

export function getWebPushPermission(): WebPushStatus {
  if (typeof window === 'undefined' || !('Notification' in window)) {
    return 'unsupported'
  }
  return Notification.permission as WebPushStatus
}

async function postFcmToken(firebaseUser: User, fcmToken: string) {
  const idToken = await firebaseUser.getIdToken()
  await api.post(
    '/api/user/fcm-token',
    { fcmToken },
    { headers: { Authorization: `Bearer ${idToken}` } }
  )
}

/** Sync FCM token only when permission was already granted (safe outside click handlers). */
export async function syncWebFcmTokenIfGranted(firebaseUser: User): Promise<boolean> {
  try {
    if (getWebPushPermission() !== 'granted') return false

    const { getMessaging, getToken, isSupported } = await import('firebase/messaging')
    if (!(await isSupported())) return false

    const messaging = getMessaging()
    const vapidKey = import.meta.env.VITE_FIREBASE_VAPID_KEY as string | undefined
    const fcmToken = vapidKey
      ? await getToken(messaging, { vapidKey })
      : await getToken(messaging).catch(() => null)

    if (!fcmToken) return false

    await postFcmToken(firebaseUser, fcmToken)
    return true
  } catch {
    return false
  }
}

/** Request browser notification permission — must run from a user click/tap handler. */
export async function requestWebPushAndSync(firebaseUser: User): Promise<WebPushStatus> {
  try {
    const { getMessaging, getToken, isSupported } = await import('firebase/messaging')
    if (!(await isSupported())) return 'unsupported'

    if (typeof window === 'undefined' || !('Notification' in window)) {
      return 'unsupported'
    }

    let permission = Notification.permission
    if (permission === 'default') {
      permission = await Notification.requestPermission()
    }

    if (permission !== 'granted') {
      return permission === 'denied' ? 'denied' : 'default'
    }

    const messaging = getMessaging()
    const vapidKey = import.meta.env.VITE_FIREBASE_VAPID_KEY as string | undefined
    const fcmToken = vapidKey
      ? await getToken(messaging, { vapidKey })
      : await getToken(messaging).catch(() => null)

    if (fcmToken) {
      await postFcmToken(firebaseUser, fcmToken)
    }

    return 'granted'
  } catch {
    return getWebPushPermission()
  }
}
