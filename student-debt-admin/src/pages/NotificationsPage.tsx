import { useMemo, useState } from 'react'
import {
  Box,
  Button,
  Chip,
  CircularProgress,
  Divider,
  IconButton,
  Paper,
  Stack,
  Tab,
  Tabs,
  Tooltip,
  Typography,
} from '@mui/material'
import {
  AccountBalance as AccountBalanceIcon,
  ClearAll as ClearAllIcon,
  DeleteOutlined as DeleteIcon,
  DoneAll as DoneAllIcon,
  ExitToApp as ExitToAppIcon,
  NotificationsNone as NotificationsNoneIcon,
  Refresh as RefreshIcon,
  School as SchoolIcon,
  Settings as SettingsIcon,
} from '@mui/icons-material'
import { useNotifications, Notification } from '../contexts/NotificationContext'
import {
  ActivityCategory,
  categoryLabels,
  formatFullDate,
  formatTimeAgo,
  getActivityCategory,
  groupNotificationsByDate,
} from '../utils/notificationActivity'

type FilterTab = 'all' | 'unread'

const categoryIcons: Record<ActivityCategory, React.ReactNode> = {
  payment: <AccountBalanceIcon />,
  withdrawal: <ExitToAppIcon />,
  clearance: <SchoolIcon />,
  system: <SettingsIcon />,
  other: <NotificationsNoneIcon />,
}

const categoryColors: Record<ActivityCategory, string> = {
  payment: '#059669',
  withdrawal: '#d97706',
  clearance: '#2563eb',
  system: '#64748b',
  other: '#94a3b8',
}

function ActivityCard({
  notification,
  onMarkRead,
  onDelete,
}: {
  notification: Notification
  onMarkRead: (id: string) => void
  onDelete: (id: string) => void
}) {
  const category = getActivityCategory(notification)
  const color = categoryColors[category]

  return (
    <Paper
      elevation={0}
      onClick={() => !notification.is_read && onMarkRead(notification.notification_id)}
      sx={{
        p: 2,
        borderRadius: 3,
        border: '1px solid',
        borderColor: notification.is_read ? '#e2e8f0' : '#bfdbfe',
        bgcolor: notification.is_read ? '#fff' : 'rgba(59, 130, 246, 0.04)',
        cursor: notification.is_read ? 'default' : 'pointer',
        transition: 'box-shadow 0.15s ease',
        '&:hover': { boxShadow: '0 4px 14px rgba(15, 23, 42, 0.06)' },
      }}
    >
      <Stack direction="row" spacing={2} alignItems="flex-start">
        <Box
          sx={{
            width: 42,
            height: 42,
            borderRadius: 2,
            display: 'grid',
            placeItems: 'center',
            bgcolor: `${color}14`,
            color,
            flexShrink: 0,
          }}
        >
          {categoryIcons[category]}
        </Box>

        <Box sx={{ flex: 1, minWidth: 0 }}>
          <Stack direction="row" spacing={1} alignItems="center" flexWrap="wrap" useFlexGap>
            <Typography variant="subtitle2" fontWeight={notification.is_read ? 600 : 800}>
              {notification.title}
            </Typography>
            {!notification.is_read && (
              <Chip label="New" size="small" color="primary" sx={{ height: 20, fontSize: 11, fontWeight: 700 }} />
            )}
            <Chip
              label={categoryLabels[category]}
              size="small"
              variant="outlined"
              sx={{ height: 20, fontSize: 11, borderColor: `${color}55`, color }}
            />
          </Stack>

          <Typography variant="body2" color="text.primary" sx={{ mt: 0.75, lineHeight: 1.5 }}>
            {notification.body}
          </Typography>

          <Stack direction="row" spacing={1.5} alignItems="center" sx={{ mt: 1 }}>
            <Tooltip title={formatFullDate(notification.created_at)}>
              <Typography variant="caption" color="text.secondary">
                {formatTimeAgo(notification.created_at)}
              </Typography>
            </Tooltip>
          </Stack>
        </Box>

        <Tooltip title="Delete">
          <IconButton
            size="small"
            onClick={(e) => {
              e.stopPropagation()
              onDelete(notification.notification_id)
            }}
            sx={{ color: '#94a3b8' }}
          >
            <DeleteIcon fontSize="small" />
          </IconButton>
        </Tooltip>
      </Stack>
    </Paper>
  )
}

export default function NotificationsPage() {
  const { notifications, unreadCount, loading, fetchNotifications, markAsRead, markAllAsRead, deleteNotification, clearAll } =
    useNotifications()
  const [filterTab, setFilterTab] = useState<FilterTab>('all')
  const [categoryFilter, setCategoryFilter] = useState<ActivityCategory | 'all'>('all')

  const filtered = useMemo(() => {
    return notifications.filter((n) => {
      if (filterTab === 'unread' && n.is_read) return false
      if (categoryFilter !== 'all' && getActivityCategory(n) !== categoryFilter) return false
      return true
    })
  }, [notifications, filterTab, categoryFilter])

  const grouped = useMemo(() => groupNotificationsByDate(filtered), [filtered])

  const categories = useMemo(() => {
    const set = new Set<ActivityCategory>()
    notifications.forEach((n) => set.add(getActivityCategory(n)))
    return Array.from(set)
  }, [notifications])

  return (
    <Box sx={{ maxWidth: 860, mx: 'auto' }}>
      <Stack direction={{ xs: 'column', sm: 'row' }} justifyContent="space-between" alignItems={{ sm: 'center' }} spacing={2} sx={{ mb: 3 }}>
        <Box>
          <Typography variant="h4" fontWeight={800}>
            My Activity
          </Typography>
          <Typography variant="body2" color="text.secondary" sx={{ mt: 0.5 }}>
            All notifications and updates related to your account
          </Typography>
        </Box>

        <Stack direction="row" spacing={1}>
          <Tooltip title="Refresh">
            <IconButton onClick={() => fetchNotifications()} disabled={loading}>
              {loading ? <CircularProgress size={20} /> : <RefreshIcon />}
            </IconButton>
          </Tooltip>
          {unreadCount > 0 && (
            <Button startIcon={<DoneAllIcon />} variant="outlined" onClick={() => markAllAsRead()} sx={{ textTransform: 'none', fontWeight: 600 }}>
              Mark all read
            </Button>
          )}
          {notifications.length > 0 && (
            <Button startIcon={<ClearAllIcon />} color="inherit" onClick={() => clearAll()} sx={{ textTransform: 'none', color: '#64748b' }}>
              Clear all
            </Button>
          )}
        </Stack>
      </Stack>

      <Paper elevation={0} sx={{ p: 2, mb: 2, borderRadius: 3, border: '1px solid #e2e8f0' }}>
        <Stack direction={{ xs: 'column', sm: 'row' }} spacing={2} alignItems={{ sm: 'center' }} justifyContent="space-between">
          <Tabs value={filterTab} onChange={(_, v) => setFilterTab(v)} sx={{ minHeight: 36 }}>
            <Tab value="all" label={`All (${notifications.length})`} sx={{ textTransform: 'none', fontWeight: 600, minHeight: 36 }} />
            <Tab value="unread" label={`Unread (${unreadCount})`} sx={{ textTransform: 'none', fontWeight: 600, minHeight: 36 }} />
          </Tabs>

          <Stack direction="row" spacing={1} flexWrap="wrap" useFlexGap>
            <Chip
              label="All types"
              size="small"
              clickable
              color={categoryFilter === 'all' ? 'primary' : 'default'}
              variant={categoryFilter === 'all' ? 'filled' : 'outlined'}
              onClick={() => setCategoryFilter('all')}
            />
            {categories.map((cat) => (
              <Chip
                key={cat}
                label={categoryLabels[cat]}
                size="small"
                clickable
                color={categoryFilter === cat ? 'primary' : 'default'}
                variant={categoryFilter === cat ? 'filled' : 'outlined'}
                onClick={() => setCategoryFilter(cat)}
              />
            ))}
          </Stack>
        </Stack>
      </Paper>

      {filtered.length === 0 ? (
        <Paper elevation={0} sx={{ p: 6, textAlign: 'center', borderRadius: 3, border: '1px dashed #cbd5e1' }}>
          <NotificationsNoneIcon sx={{ fontSize: 48, color: '#94a3b8', mb: 1 }} />
          <Typography variant="h6" fontWeight={700}>
            No activity yet
          </Typography>
          <Typography variant="body2" color="text.secondary" sx={{ mt: 0.5 }}>
            {filterTab === 'unread'
              ? 'You have read all your notifications.'
              : 'Updates about payments, withdrawals, and approvals will appear here.'}
          </Typography>
        </Paper>
      ) : (
        <Stack spacing={3}>
          {grouped.map((group) => (
            <Box key={group.label}>
              <Typography variant="overline" color="text.secondary" fontWeight={700} sx={{ letterSpacing: 1.2 }}>
                {group.label}
              </Typography>
              <Divider sx={{ my: 1.5 }} />
              <Stack spacing={1.5}>
                {group.items.map((notification) => (
                  <ActivityCard
                    key={notification.notification_id}
                    notification={notification}
                    onMarkRead={markAsRead}
                    onDelete={deleteNotification}
                  />
                ))}
              </Stack>
            </Box>
          ))}
        </Stack>
      )}
    </Box>
  )
}
