const express = require('express');
const pool = require('../config/db');
const {
  ensureNotificationsTable,
  NOTIFICATIONS_TABLE,
} = require('../utils/notifications');
const { authenticateRequest } = require('../middleware/auth');

const router = express.Router();

router.use(authenticateRequest);

function getAuthenticatedFirebaseUid(req, res) {
  const uid = req.auth?.uid;
  if (!uid) {
    res.status(401).json({ error: 'Unauthorized' });
    return null;
  }
  return uid;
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

/** Match notifications stored under any firebase_uid linked to this login. */
async function resolveNotificationUids(req) {
  const primaryUid = req.auth?.uid;
  const email = req.auth?.email ? String(req.auth.email).trim().toLowerCase() : null;

  if (!primaryUid) return [];

  const result = await pool.query(
    `SELECT DISTINCT firebase_uid
     FROM public.users
     WHERE firebase_uid IS NOT NULL
       AND TRIM(firebase_uid) <> ''
       AND (
         firebase_uid = $1
         OR ($2::text IS NOT NULL AND LOWER(email) = $2)
       )`,
    [primaryUid, email]
  );

  const uids = result.rows.map((row) => row.firebase_uid).filter(Boolean);
  return uids.length > 0 ? uids : [primaryUid];
}

// Get unread notification count for the logged-in user
router.get('/unread-count', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    await ensureNotificationsTable();
    const uids = await resolveNotificationUids(req);
    const count = await pool.query(
      `SELECT COUNT(*) FROM public.${NOTIFICATIONS_TABLE}
       WHERE firebase_uid = ANY($1::text[]) AND is_read = false`,
      [uids]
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

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    await ensureNotificationsTable();
    const uids = await resolveNotificationUids(req);

    const result = await pool.query(
      `SELECT notification_id, firebase_uid, title, body, data, is_read, created_at, updated_at
       FROM public.${NOTIFICATIONS_TABLE}
       WHERE firebase_uid = ANY($1::text[])
       ORDER BY created_at DESC`,
      [uids]
    );

    const unreadCount = result.rows.filter((row) => !row.is_read).length;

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
    });
    res.status(500).json({ error: 'Failed to fetch notifications' });
  }
});

router.patch('/read-all', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    await ensureNotificationsTable();
    const uids = await resolveNotificationUids(req);

    await pool.query(
      `UPDATE public.${NOTIFICATIONS_TABLE}
       SET is_read = TRUE, updated_at = NOW()
       WHERE firebase_uid = ANY($1::text[]) AND is_read = FALSE`,
      [uids]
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

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    const { notificationId } = req.params;

    await ensureNotificationsTable();
    const uids = await resolveNotificationUids(req);

    const result = await pool.query(
      `UPDATE public.${NOTIFICATIONS_TABLE}
       SET is_read = TRUE, updated_at = NOW()
       WHERE notification_id = $1 AND firebase_uid = ANY($2::text[])
       RETURNING notification_id`,
      [notificationId, uids]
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

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    const { notificationId } = req.params;

    await ensureNotificationsTable();
    const uids = await resolveNotificationUids(req);

    const result = await pool.query(
      `DELETE FROM public.${NOTIFICATIONS_TABLE}
       WHERE notification_id = $1 AND firebase_uid = ANY($2::text[])
       RETURNING notification_id`,
      [notificationId, uids]
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Notification not found' });
    }

    res.json({ success: true, message: 'Notification deleted' });
  } catch (error) {
    console.error('Delete notification error:', error);
    res.status(500).json({ error: 'Failed to delete notification' });
  }
});

router.delete('/', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    await ensureNotificationsTable();
    const uids = await resolveNotificationUids(req);

    await pool.query(
      `DELETE FROM public.${NOTIFICATIONS_TABLE} WHERE firebase_uid = ANY($1::text[])`,
      [uids]
    );

    res.json({ success: true, message: 'Notifications cleared' });
  } catch (error) {
    console.error('Clear notifications error:', error);
    res.status(500).json({ error: 'Failed to clear notifications' });
  }
});

module.exports = router;
