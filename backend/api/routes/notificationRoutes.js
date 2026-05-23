const express = require('express');
const pool = require('../config/db');
const {
  ensureNotificationsTable,
} = require('../utils/notifications');
const { authenticateRequest } = require('../middleware/auth');

const router = express.Router();

router.use(authenticateRequest);

async function getAuthenticatedUserId(req, res) {
  // First try to get user_id from the authenticated user
  let userId = req.user?.user_id;
  
  // If user_id is null, try to resolve it using Firebase UID
  if (!userId && req.auth?.uid) {
    try {
      const userResult = await pool.query(
        'SELECT user_id FROM public.users WHERE firebase_uid = $1 LIMIT 1',
        [req.auth.uid]
      );
      if (userResult.rows.length > 0) {
        userId = userResult.rows[0].user_id;
        // Update req.user with the resolved user_id
        if (req.user) {
          req.user.user_id = userId;
        }
      }
    } catch (err) {
      console.error('Error resolving user_id from firebase_uid:', err);
    }
  }
  
  if (!userId) {
    res.status(401).json({ error: 'Unauthorized - user not found in database' });
    return null;
  }
  return userId;
}

function rejectClientFirebaseUid(req, res) {
  const clientUid = req.query?.firebaseUid ?? req.body?.firebaseUid;
  if (clientUid != null && clientUid !== '') {
    res.status(400).json({
      error: 'firebaseUid must not be sent by client; use Authorization Bearer token',
    });
    return true;
  }
  return false;
}

// Get unread notification count for the logged-in user
router.get('/unread-count', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const userId = await getAuthenticatedUserId(req, res);
    if (!userId) return;

    await ensureNotificationsTable();
    const count = await pool.query(
      'SELECT COUNT(*) FROM public.notifications WHERE user_id = $1 AND read = false AND deleted_at IS NULL',
      [userId]
    );
    res.json({ count: parseInt(count.rows[0].count, 10) });
  } catch (err) {
    console.error('Failed to load notifications', err);
    res.status(500).json({ error: 'Failed to load notifications' });
  }
});

router.get('/', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const userId = await getAuthenticatedUserId(req, res);
    if (!userId) return;

    await ensureNotificationsTable();

    const result = await pool.query(
      `SELECT notification_id, user_id, title, body, type, data, read, created_at
       FROM public.notifications
       WHERE user_id = $1 AND deleted_at IS NULL
       ORDER BY created_at DESC`,
      [userId]
    );

    const unreadCount = result.rows.filter((row) => !row.read).length;

    res.json({
      success: true,
      notifications: result.rows,
      unreadCount,
    });
  } catch (error) {
    console.error('Fetch notifications error:', {
      message: error.message,
      code: error.code,
      detail: error.detail,
      hint: error.hint,
      table: error.table,
      column: error.column,
      constraint: error.constraint,
      stack: error.stack,
    });
    res.status(500).json({ 
      error: 'Failed to fetch notifications',
      details: error.message,
      code: error.code
    });
  }
});

router.patch('/read-all', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const userId = await getAuthenticatedUserId(req, res);
    if (!userId) return;

    await ensureNotificationsTable();

    await pool.query(
      `UPDATE public.notifications
       SET read = TRUE
       WHERE user_id = $1 AND read = FALSE AND deleted_at IS NULL`,
      [userId]
    );

    res.json({ success: true, message: 'All notifications marked as read' });
  } catch (error) {
    console.error('Mark all notifications read error:', error);
    res.status(500).json({ error: 'Failed to mark notifications as read' });
  }
});

router.patch('/:notificationId/read', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const userId = await getAuthenticatedUserId(req, res);
    if (!userId) return;

    const { notificationId } = req.params;

    await ensureNotificationsTable();

    const result = await pool.query(
      `UPDATE public.notifications
       SET read = TRUE
       WHERE notification_id = $1 AND user_id = $2 AND deleted_at IS NULL
       RETURNING notification_id`,
      [notificationId, userId]
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Notification not found' });
    }

    res.json({ success: true, message: 'Notification marked as read' });
  } catch (error) {
    console.error('Mark notification read error:', error);
    res.status(500).json({ error: 'Failed to mark notification as read' });
  }
});

router.delete('/:notificationId', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const userId = await getAuthenticatedUserId(req, res);
    if (!userId) return;

    const { notificationId } = req.params;

    await ensureNotificationsTable();

    const result = await pool.query(
      `UPDATE public.notifications
       SET deleted_at = NOW()
       WHERE notification_id = $1 AND user_id = $2 AND deleted_at IS NULL
       RETURNING notification_id`,
      [notificationId, userId]
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Notification not found' });
    }

    res.json({ success: true, message: 'Notification soft-deleted' });
  } catch (error) {
    console.error('Delete notification error:', error);
    res.status(500).json({ error: 'Failed to delete notification' });
  }
});

router.delete('/', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const userId = await getAuthenticatedUserId(req, res);
    if (!userId) return;

    await ensureNotificationsTable();

    await pool.query(
      'UPDATE public.notifications SET deleted_at = NOW() WHERE user_id = $1 AND deleted_at IS NULL',
      [userId]
    );

    res.json({ success: true, message: 'Notifications cleared (soft-delete)' });
  } catch (error) {
    console.error('Clear notifications error:', error);
    res.status(500).json({ error: 'Failed to clear notifications' });
  }
});

module.exports = router;
