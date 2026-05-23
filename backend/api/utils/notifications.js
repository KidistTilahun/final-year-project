const admin = require('../config/firebaseAdmin');
const pool = require('../config/db');
const { normalizeRole } = require('./roles');

let notificationsTableReady = false;
let usersFcmColumnReady = false;
let legacyMigrationDone = false;

// Supabase ships a built-in VIEW called "notifications" for its realtime system.
// We use a different name to avoid the collision.
const NOTIFICATIONS_TABLE = 'app_notifications';

function normalizeFcmData(data = {}) {
  const out = { click_action: 'FLUTTER_NOTIFICATION_CLICK' };
  for (const [key, value] of Object.entries(data)) {
    if (value === undefined || value === null) continue;
    out[key] = typeof value === 'string' ? value : JSON.stringify(value);
  }
  return out;
}

function canonicalRoles(roles) {
  const set = new Set();
  for (const role of roles || []) {
    set.add(normalizeRole(role));
  }
  return [...set];
}

async function ensureUsersFcmTokenColumn() {
  if (usersFcmColumnReady) return;

  await pool.query(
    `ALTER TABLE public.users
     ADD COLUMN IF NOT EXISTS fcm_token TEXT`
  );

  usersFcmColumnReady = true;
}

async function ensureNotificationsTable() {
  if (notificationsTableReady) return;

  await pool.query(`
    CREATE TABLE IF NOT EXISTS public.${NOTIFICATIONS_TABLE} (
      notification_id BIGSERIAL PRIMARY KEY,
      firebase_uid VARCHAR(255) NOT NULL,
      title TEXT NOT NULL,
      body TEXT NOT NULL,
      data JSONB NOT NULL DEFAULT '{}'::jsonb,
      is_read BOOLEAN NOT NULL DEFAULT FALSE,
      created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
    )
  `);

  const relCheck = await pool.query(
    `SELECT relkind FROM pg_class
     JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
     WHERE pg_namespace.nspname = 'public'
       AND pg_class.relname = $1`,
    [NOTIFICATIONS_TABLE]
  );

  if (relCheck.rows.length > 0 && relCheck.rows[0].relkind === 'r') {
    await pool.query(`
      CREATE INDEX IF NOT EXISTS idx_${NOTIFICATIONS_TABLE}_firebase_uid
        ON public.${NOTIFICATIONS_TABLE} (firebase_uid, is_read, created_at DESC)
    `);
  }

  notificationsTableReady = true;
  await migrateLegacyUserIdNotifications();
}

/**
 * One-time best-effort copy from legacy notifications(user_id, type, message) → app_notifications.
 */
async function migrateLegacyUserIdNotifications() {
  if (legacyMigrationDone) return;
  legacyMigrationDone = true;

  try {
    const legacyCols = await pool.query(
      `SELECT column_name
       FROM information_schema.columns
       WHERE table_schema = 'public'
         AND table_name = 'notifications'
         AND column_name IN ('user_id', 'type', 'message')`
    );
    if (legacyCols.rows.length < 3) return;

    await pool.query(`
      INSERT INTO public.${NOTIFICATIONS_TABLE} (firebase_uid, title, body, data, is_read, created_at)
      SELECT
        u.firebase_uid,
        COALESCE(NULLIF(TRIM(n.type), ''), 'Notification'),
        COALESCE(NULLIF(TRIM(n.message), ''), 'You have a new update'),
        COALESCE(n.data::jsonb, '{}'::jsonb),
        COALESCE(n.is_read, FALSE),
        COALESCE(n.created_at, NOW())
      FROM public.notifications n
      INNER JOIN public.users u ON u.user_id = n.user_id
      WHERE u.firebase_uid IS NOT NULL
        AND TRIM(u.firebase_uid) <> ''
        AND NOT EXISTS (
          SELECT 1
          FROM public.${NOTIFICATIONS_TABLE} existing
          WHERE existing.firebase_uid = u.firebase_uid
            AND existing.title = COALESCE(NULLIF(TRIM(n.type), ''), 'Notification')
            AND existing.body = COALESCE(NULLIF(TRIM(n.message), ''), 'You have a new update')
            AND existing.created_at = COALESCE(n.created_at, NOW())
        )
    `);
  } catch (error) {
    console.warn('Legacy notification migration skipped:', error.message);
  }
}

async function getRecipientFromDatabase(userId) {
  await ensureUsersFcmTokenColumn();

  const result = await pool.query(
    'SELECT user_id, firebase_uid, fcm_token, email FROM public.users WHERE user_id = $1 LIMIT 1',
    [userId]
  );

  if (result.rows.length === 0) {
    return null;
  }

  const row = result.rows[0];

  if (row.firebase_uid && String(row.firebase_uid).startsWith('local-') && row.email) {
    try {
      if (admin && admin.apps && admin.apps.length > 0) {
        const firebaseUser = await admin.auth().getUserByEmail(row.email);
        if (firebaseUser?.uid) {
          await pool.query(
            'UPDATE public.users SET firebase_uid = $1 WHERE user_id = $2',
            [firebaseUser.uid, userId]
          );
          return { firebase_uid: firebaseUser.uid, fcm_token: row.fcm_token };
        }
      }
    } catch (lookupError) {
      console.warn(`Could not resolve Firebase UID for user ${userId}:`, lookupError.message);
    }
  }

  return { firebase_uid: row.firebase_uid, fcm_token: row.fcm_token };
}

async function storeNotification(firebaseUid, title, body, data = {}) {
  if (!firebaseUid) {
    throw new Error('firebase_uid is required to store a notification');
  }

  await pool.query(
    `INSERT INTO public.${NOTIFICATIONS_TABLE} (firebase_uid, title, body, data)
     VALUES ($1, $2, $3, $4::jsonb)`,
    [firebaseUid, title, body, JSON.stringify(data)]
  );
}

async function sendPushIfPossible(fcmToken, title, body, data = {}) {
  if (!fcmToken) return;
  if (!admin || !admin.apps || admin.apps.length === 0) return;

  const message = {
    notification: { title, body },
    data: normalizeFcmData(data),
    token: fcmToken,
  };

  await admin.messaging().send(message);
}

async function sendPaymentNotification(userId, title, body, data = {}) {
  try {
    await ensureUsersFcmTokenColumn();
    await ensureNotificationsTable();

    const recipient = await getRecipientFromDatabase(userId);

    if (!recipient?.firebase_uid) {
      console.log('No firebase_uid for user — notification not stored:', userId);
      return;
    }

    await storeNotification(recipient.firebase_uid, title, body, data);

    try {
      await sendPushIfPossible(recipient.fcm_token, title, body, data);
    } catch (pushError) {
      console.warn('FCM push failed (in-app notification still saved):', pushError.message);
    }
  } catch (error) {
    console.error('Error sending notification to user', userId, error.message);
  }
}

/**
 * Notify all users with one of the given roles (admin, finance, registrar, etc.).
 */
async function sendRoleNotification(roles, title, body, data = {}) {
  try {
    await ensureNotificationsTable();

    const rolesCanonical = canonicalRoles(roles);
    if (rolesCanonical.length === 0) return;

    const result = await pool.query(
      'SELECT user_id FROM public.users WHERE role = ANY($1::text[])',
      [rolesCanonical]
    );

    for (const row of result.rows) {
      await sendPaymentNotification(row.user_id, title, body, data);
    }
  } catch (error) {
    console.error('Error sending role-based notification:', error.message);
  }
}

/**
 * Notify department head(s) for a given academic department.
 */
async function sendDepartmentHeadNotification(department, title, body, data = {}) {
  try {
    const dept = String(department || '').trim();
    if (!dept) {
      console.log('sendDepartmentHeadNotification: empty department');
      return;
    }

    await ensureNotificationsTable();

    const result = await pool.query(
      `SELECT user_id
       FROM public.users
       WHERE role = 'department_head'
         AND LOWER(TRIM(COALESCE(department, ''))) = LOWER(TRIM($1))`,
      [dept]
    );

    if (result.rows.length === 0) {
      console.log('No department_head found for department:', dept);
      return;
    }

    for (const row of result.rows) {
      await sendPaymentNotification(row.user_id, title, body, data);
    }
  } catch (error) {
    console.error('Error sending department-head notification:', error.message);
  }
}

module.exports = {
  NOTIFICATIONS_TABLE,
  ensureUsersFcmTokenColumn,
  ensureNotificationsTable,
  sendPaymentNotification,
  sendRoleNotification,
  sendDepartmentHeadNotification,
  storeNotification,
};
