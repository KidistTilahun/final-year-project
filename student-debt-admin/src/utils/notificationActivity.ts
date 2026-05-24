import type { Notification } from '../contexts/NotificationContext'

export type ActivityCategory = 'payment' | 'withdrawal' | 'clearance' | 'system' | 'other'

export function parseNotificationData(data: unknown): Record<string, unknown> {
  if (data == null) return {}
  if (typeof data === 'object' && !Array.isArray(data)) {
    return data as Record<string, unknown>
  }
  if (typeof data === 'string') {
    try {
      const parsed = JSON.parse(data)
      return typeof parsed === 'object' && parsed != null ? parsed : {}
    } catch {
      return {}
    }
  }
  return {}
}

export function getActivityCategory(notification: Notification): ActivityCategory {
  const data = parseNotificationData(notification.data)
  const type = String(data.type ?? '').toUpperCase()
  const haystack = `${type} ${notification.title} ${notification.body}`.toUpperCase()

  if (type.includes('PAYMENT') || haystack.includes('PAYMENT') || haystack.includes('CHAPA')) {
    return 'payment'
  }
  if (type.includes('WITHDRAWAL') || haystack.includes('WITHDRAWAL')) {
    return 'withdrawal'
  }
  if (type.includes('CLEARANCE') || haystack.includes('CLEARANCE') || haystack.includes('GRADUAT')) {
    return 'clearance'
  }
  if (
    type.includes('USER_') ||
    type.includes('STUDENT_CREATED') ||
    type.includes('STUDENT_DELETED') ||
    haystack.includes('ACCOUNT') ||
    haystack.includes('SYSTEM')
  ) {
    return 'system'
  }
  return 'other'
}

export const categoryLabels: Record<ActivityCategory, string> = {
  payment: 'Payments',
  withdrawal: 'Withdrawals',
  clearance: 'Clearance',
  system: 'System',
  other: 'Other',
}

export function formatTimeAgo(dateInput: string | Date): string {
  const date = typeof dateInput === 'string' ? new Date(dateInput) : dateInput
  const seconds = Math.floor((Date.now() - date.getTime()) / 1000)

  let interval = seconds / 31536000
  if (interval > 1) return `${Math.floor(interval)} years ago`
  interval = seconds / 2592000
  if (interval > 1) return `${Math.floor(interval)} months ago`
  interval = seconds / 86400
  if (interval > 1) return `${Math.floor(interval)} days ago`
  interval = seconds / 3600
  if (interval > 1) return `${Math.floor(interval)} hours ago`
  interval = seconds / 60
  if (interval > 1) return `${Math.floor(interval)} minutes ago`
  return 'just now'
}

export function formatFullDate(dateInput: string | Date): string {
  const date = typeof dateInput === 'string' ? new Date(dateInput) : dateInput
  return date.toLocaleString(undefined, {
    weekday: 'short',
    month: 'short',
    day: 'numeric',
    year: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  })
}

function startOfDay(d: Date): Date {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate())
}

export function getDateGroupLabel(dateInput: string | Date): string {
  const date = typeof dateInput === 'string' ? new Date(dateInput) : dateInput
  const today = startOfDay(new Date())
  const target = startOfDay(date)
  const diffDays = Math.round((today.getTime() - target.getTime()) / 86400000)

  if (diffDays === 0) return 'Today'
  if (diffDays === 1) return 'Yesterday'
  if (diffDays < 7) return 'This week'
  return 'Earlier'
}

export function groupNotificationsByDate(notifications: Notification[]): Array<{ label: string; items: Notification[] }> {
  const groups = new Map<string, Notification[]>()
  const order = ['Today', 'Yesterday', 'This week', 'Earlier']

  for (const notification of notifications) {
    const label = getDateGroupLabel(notification.created_at)
    if (!groups.has(label)) groups.set(label, [])
    groups.get(label)!.push(notification)
  }

  return order
    .filter((label) => groups.has(label))
    .map((label) => ({ label, items: groups.get(label)! }))
}
