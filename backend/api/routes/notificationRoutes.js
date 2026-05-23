const express = require('express');
const pool = require('../config/db');
const {
  ensureNotificationsTable,
  NOTIFICATIONS_TABLE,
  resolveRecipientScope,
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

function buildRecipientFilter(scope) {
  const clauses = [];
  const params = [];
  let idx = 1;

  if (scope.firebaseUids.length > 0) {
    clauses.push(`firebase_uid = ANY($${idx}::text[])`);
    params.push(scope.firebaseUids);
    idx += 1;
  }

  if (scope.userIds.length > 0) {
    clauses.push(`user_id = ANY($${idx}::int[])`);
    params.push(scope.userIds);
  }

  if (clauses.length === 0) {
    return { whereSql: 'FALSE', params: [] };
  }

  return { whereSql: `(${clauses.join(' OR ')})`, params };
}

async function getScopeForRequest(req) {
  return resolveRecipientScope(req.auth?.uid, req.auth?.email, req.user?.user_id);
}

router.get('/unread-count', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    await ensureNotificationsTable();
    const scope = await getScopeForRequest(req);
    const { whereSql, params } = buildRecipientFilter(scope);

    const count = await pool.query(
      `SELECT COUNT(*)::int AS count
       FROM public.${NOTIFICATIONS_TABLE}
       WHERE ${whereSql} AND is_read = false`,
      params
    );

    res.json({ count: count.rows[0]?.count ?? 0 });
  } catch (err) {
    console.error('Failed to load notification count', err);
    res.status(500).json({ error: 'Failed to load notifications' });
  }
});

router.get('/', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    await ensureNotificationsTable();
    const scope = await getScopeForRequest(req);
    const { whereSql, params } = buildRecipientFilter(scope);

    const result = await pool.query(
      `SELECT notification_id, firebase_uid, user_id, title, body, data, is_read, created_at, updated_at
       FROM public.${NOTIFICATIONS_TABLE}
       WHERE ${whereSql}
       ORDER BY created_at DESC
       LIMIT 200`,
      params
    );

    const unreadCount = result.rows.filter((row) => !row.is_read).length;

    res.json({
      success: true,
      notifications: result.rows,
      unreadCount,
    });
  } catch (error) {
    console.error('Fetch notifications error:', error);
    res.status(500).json({ error: 'Failed to fetch notifications' });
  }
});

router.patch('/read-all', async (req, res) => {
  try {
    if (rejectClientFirebaseUid(req, res)) return;

    const firebaseUid = getAuthenticatedFirebaseUid(req, res);
    if (!firebaseUid) return;

    await ensureNotificationsTable();
    const scope = await getScopeForRequest(req);
    const { whereSql, params } = buildRecipientFilter(scope);

    await pool.query(
      `UPDATE public.${NOTIFICATIONS_TABLE}
       SET is_read = TRUE, updated_at = NOW()
       WHERE ${whereSql} AND is_read = FALSE`,
      params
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
    const scope = await getScopeForRequest(req);
    const { whereSql, params } = buildRecipientFilter(scope);

    const result = await pool.query(
      `UPDATE public.${NOTIFICATIONS_TABLE}
       SET is_read = TRUE, updated_at = NOW()
       WHERE notification_id = $${params.length + 1} AND ${whereSql}
       RETURNING notification_id`,
      [...params, notificationId]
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
    const scope = await getScopeForRequest(req);
    const { whereSql, params } = buildRecipientFilter(scope);

    const result = await pool.query(
      `DELETE FROM public.${NOTIFICATIONS_TABLE}
       WHERE notification_id = $${params.length + 1} AND ${whereSql}
       RETURNING notification_id`,
      [...params, notificationId]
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
    const scope = await getScopeForRequest(req);
    const { whereSql, params } = buildRecipientFilter(scope);

    await pool.query(
      `DELETE FROM public.${NOTIFICATIONS_TABLE} WHERE ${whereSql}`,
      params
    );

    res.json({ success: true, message: 'Notifications cleared' });
  } catch (error) {
    console.error('Clear notifications error:', error);
    res.status(500).json({ error: 'Failed to clear notifications' });
  }
});

module.exports = router;
