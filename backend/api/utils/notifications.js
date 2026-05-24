const admin = require('../config/firebaseAdmin');
const pool = require('../config/db');
const { RAW_TABLES } = require('../config/db');
const { normalizeRole } = require('./roles');

let notificationsTableReady = false;
let usersFcmColumnReady = false;
let legacyMigrationDone = false;
let hasUserIdColumn = null;

const NOTIFICATIONS_TABLE = 'app_notifications';

/** DB role strings (schema check constraint + legacy rows). */
const ROLE_DB_VARIANTS = {
  student: ['STUDENT', 'student'],
  finance: ['FINANCE', 'FINANCE_OFFICER', 'FINANCE_MANAGER', 'finance'],
  registrar: ['REGISTRAR', 'REGISTRY', 'REGISTRAR_ADMIN', 'registrar'],
  department_head: ['DEPARTMENT_HEAD', 'DEPT_HEAD', 'DEPARTMENT_CHAIR', 'department_head'],
  admin: ['ADMIN', 'ADMINISTRATOR', 'SUPER_ADMIN', 'admin'],
};

function normalizeFcmData(data = {}) {
  const out = { click_action: 'FLUTTER_NOTIFICATION_CLICK' };
  for (const [key, value] of Object.entries(data)) {
    if (value === undefined || value === null) continue;
    out[key] = typeof value === 'string' ? value : JSON.stringify(value);
  }
  return out;
}

function expandRolesForDbQuery(roles) {
  const expanded = new Set();
  for (const role of roles || []) {
    const canonical = normalizeRole(role);
    const variants = ROLE_DB_VARIANTS[canonical] || [canonical, String(canonical).toUpperCase()];
    for (const variant of variants) {
      expanded.add(variant);
    }
  }
  return [...expanded];
}

async function resolvePhysicalTable(logicalName) {
  const raw = RAW_TABLES?.[logicalName];
  if (!raw) return logicalName;

  const result = await pool.query(
    `SELECT c.relkind
     FROM pg_class c
     JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relname = $1`,
    [logicalName]
  );

  return result.rows[0]?.relkind === 'v' ? raw : logicalName;
}

/** Non-null firebase_uid for DB rows that still enforce NOT NULL on firebase_uid. */
function effectiveFirebaseUid(firebaseUid, userId) {
  const trimmed = String(firebaseUid || '').trim();
  if (trimmed) return trimmed;
  if (userId) return `local:${userId}`;
  return null;
}

function isRealFirebaseUid(uid) {
  const s = String(uid || '').trim();
  return s.length > 0 && !s.startsWith('local');
}

async function ensureUsersFcmTokenColumn() {
  if (usersFcmColumnReady) return;
  const usersTable = await resolvePhysicalTable('users');
  await pool.query(`ALTER TABLE public.${usersTable} ADD COLUMN IF NOT EXISTS fcm_token TEXT`);
  usersFcmColumnReady = true;
}

async function detectUserIdColumn() {
  if (hasUserIdColumn !== null) return hasUserIdColumn;
  const result = await pool.query(
    `SELECT 1
     FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = $1
       AND column_name = 'user_id'
     LIMIT 1`,
    [NOTIFICATIONS_TABLE]
  );
  hasUserIdColumn = result.rows.length > 0;
  return hasUserIdColumn;
}

async function ensureNotificationsTable() {
  if (notificationsTableReady) return;

  await pool.query(`
    CREATE TABLE IF NOT EXISTS public.${NOTIFICATIONS_TABLE} (
      notification_id BIGSERIAL PRIMARY KEY,
      firebase_uid VARCHAR(255),
      user_id INTEGER,
      title TEXT NOT NULL,
      body TEXT NOT NULL,
      data JSONB NOT NULL DEFAULT '{}'::jsonb,
      is_read BOOLEAN NOT NULL DEFAULT FALSE,
      created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
    )
  `);

  await pool.query(`
    ALTER TABLE public.${NOTIFICATIONS_TABLE}
    ADD COLUMN IF NOT EXISTS user_id INTEGER
  `);

  await pool.query(`
    ALTER TABLE public.${NOTIFICATIONS_TABLE}
    ALTER COLUMN firebase_uid DROP NOT NULL
  `).catch(() => {});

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
    await pool.query(`
      CREATE INDEX IF NOT EXISTS idx_${NOTIFICATIONS_TABLE}_user_id
        ON public.${NOTIFICATIONS_TABLE} (user_id, is_read, created_at DESC)
    `);
  }

  hasUserIdColumn = true;
  notificationsTableReady = true;
  await migrateLegacyUserIdNotifications();
}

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
      INSERT INTO public.${NOTIFICATIONS_TABLE} (firebase_uid, user_id, title, body, data, is_read, created_at)
      SELECT
        u.firebase_uid,
        u.user_id,
        COALESCE(NULLIF(TRIM(n.type), ''), 'Notification'),
        COALESCE(NULLIF(TRIM(n.message), ''), 'You have a new update'),
        COALESCE(n.data::jsonb, '{}'::jsonb),
        COALESCE(n.is_read, FALSE),
        COALESCE(n.created_at, NOW())
      FROM public.notifications n
      INNER JOIN public.users u ON u.user_id = n.user_id
      WHERE NOT EXISTS (
          SELECT 1
          FROM public.${NOTIFICATIONS_TABLE} existing
          WHERE existing.user_id = u.user_id
            AND existing.title = COALESCE(NULLIF(TRIM(n.type), ''), 'Notification')
            AND existing.body = COALESCE(NULLIF(TRIM(n.message), ''), 'You have a new update')
            AND existing.created_at = COALESCE(n.created_at, NOW())
        )
    `);
  } catch (error) {
    console.warn('Legacy notification migration skipped:', error.message);
  }
}

async function resolveFirebaseUidForUser(row) {
  if (isRealFirebaseUid(row.firebase_uid)) {
    return String(row.firebase_uid).trim();
  }

  if (row.email && admin?.apps?.length > 0) {
    try {
      const firebaseUser = await admin.auth().getUserByEmail(row.email);
      if (firebaseUser?.uid) {
        const usersTable = await resolvePhysicalTable('users');
        await pool.query(
          `UPDATE public.${usersTable} SET firebase_uid = $1 WHERE user_id = $2`,
          [firebaseUser.uid, row.user_id]
        );
        return firebaseUser.uid;
      }
    } catch (lookupError) {
      console.warn(`Firebase UID lookup failed for user ${row.user_id}:`, lookupError.message);
    }
  }

  return effectiveFirebaseUid(row.firebase_uid, row.user_id);
}

async function getRecipientFromDatabase(userId) {
  await ensureUsersFcmTokenColumn();

  const usersTable = await resolvePhysicalTable('users');
  let result = await pool.query(
    `SELECT user_id, firebase_uid, fcm_token, email
     FROM public.${usersTable}
     WHERE user_id = $1
     LIMIT 1`,
    [userId]
  );

  if (result.rows.length === 0 && usersTable !== 'users') {
    result = await pool.query(
      'SELECT user_id, firebase_uid, fcm_token, email FROM public.users WHERE user_id = $1 LIMIT 1',
      [userId]
    );
  }

  if (result.rows.length === 0) return null;

  const row = result.rows[0];
  const firebase_uid = await resolveFirebaseUidForUser(row);

  return {
    user_id: row.user_id,
    firebase_uid,
    fcm_token: row.fcm_token,
    email: row.email,
  };
}

async function insertNotificationRow({ firebaseUid, userId, title, body, data }) {
  const uid = effectiveFirebaseUid(firebaseUid, userId);
  if (!uid && !userId) {
    throw new Error('firebase_uid or user_id is required to store a notification');
  }

  const useUserId = await detectUserIdColumn();

  if (useUserId) {
    await pool.query(
      `INSERT INTO public.${NOTIFICATIONS_TABLE} (firebase_uid, user_id, title, body, data)
       VALUES ($1, $2, $3, $4, $5::jsonb)`,
      [uid, userId || null, title, body, JSON.stringify(data)]
    );
    return;
  }

  if (!uid) {
    throw new Error('firebase_uid is required (user_id column not available)');
  }

  await pool.query(
    `INSERT INTO public.${NOTIFICATIONS_TABLE} (firebase_uid, title, body, data)
     VALUES ($1, $2, $3, $4::jsonb)`,
    [uid, title, body, JSON.stringify(data)]
  );
}

async function storeNotification({ firebaseUid, userId, title, body, data = {} }) {
  await ensureNotificationsTable();

  try {
    await insertNotificationRow({ firebaseUid, userId, title, body, data });
  } catch (error) {
    const msg = error?.message || '';
    if (/null value in column "firebase_uid"|firebase_uid.*not-null/i.test(msg)) {
      await pool.query(
        `ALTER TABLE public.${NOTIFICATIONS_TABLE} ALTER COLUMN firebase_uid DROP NOT NULL`
      ).catch(() => {});
      await insertNotificationRow({
        firebaseUid: effectiveFirebaseUid(firebaseUid, userId),
        userId,
        title,
        body,
        data,
      });
      return;
    }
    throw error;
  }
}

async function sendPushIfPossible(fcmToken, title, body, data = {}) {
  if (!fcmToken || !admin?.apps?.length) return;

  await admin.messaging().send({
    notification: { title, body },
    data: normalizeFcmData(data),
    token: fcmToken,
  });
}

/**
 * Deliver in-app + optional push notification to one user (by users.user_id).
 */
async function sendPaymentNotification(userId, title, body, data = {}) {
  try {
    await ensureUsersFcmTokenColumn();
    await ensureNotificationsTable();

    const recipient = await getRecipientFromDatabase(userId);
    if (!recipient) {
      console.warn('Notification skipped — user not found:', userId);
      return { stored: false, reason: 'user_not_found' };
    }

    await storeNotification({
      firebaseUid: effectiveFirebaseUid(recipient.firebase_uid, recipient.user_id),
      userId: recipient.user_id,
      title,
      body,
      data,
    });

    try {
      await sendPushIfPossible(recipient.fcm_token, title, body, data);
    } catch (pushError) {
      console.warn('FCM push failed (in-app notification saved):', pushError.message);
    }

    return { stored: true, userId: recipient.user_id };
  } catch (error) {
    console.error('Error sending notification to user', userId, {
      message: error.message,
      code: error.code,
      detail: error.detail,
    });
    return {
      stored: false,
      reason: error.detail || error.message,
      code: error.code || null,
    };
  }
}

async function sendRoleNotification(roles, title, body, data = {}) {
  try {
    await ensureNotificationsTable();

    const dbRoles = expandRolesForDbQuery(roles);
    if (dbRoles.length === 0) return;

    const result = await pool.query(
      'SELECT user_id FROM public.users WHERE role = ANY($1::text[])',
      [dbRoles]
    );

    console.log(
      `Role notification "${title}" → ${result.rows.length} recipient(s) for roles [${dbRoles.join(', ')}]`
    );

    for (const row of result.rows) {
      await sendPaymentNotification(row.user_id, title, body, data);
    }
  } catch (error) {
    console.error('Error sending role-based notification:', error.message);
  }
}

async function sendDepartmentHeadNotification(department, title, body, data = {}) {
  try {
    const dept = String(department || '').trim();
    if (!dept) return;

    await ensureNotificationsTable();

    const dbRoles = expandRolesForDbQuery(['department_head']);
    const result = await pool.query(
      `SELECT user_id
       FROM public.users
       WHERE role = ANY($1::text[])
         AND LOWER(TRIM(COALESCE(department, ''))) = LOWER(TRIM($2))`,
      [dbRoles, dept]
    );

    if (result.rows.length === 0) {
      console.warn('No department head for department:', dept);
      return;
    }

    for (const row of result.rows) {
      await sendPaymentNotification(row.user_id, title, body, data);
    }
  } catch (error) {
    console.error('Error sending department-head notification:', error.message);
  }
}

/** Resolve firebase_uid + user_id scope for the authenticated caller. */
async function resolveRecipientScope(authUid, email, userId) {
  await ensureNotificationsTable();

  const uids = new Set();
  if (authUid) uids.add(authUid);

  const userIds = new Set();
  if (userId) userIds.add(Number(userId));

  const result = await pool.query(
    `SELECT user_id, firebase_uid
     FROM public.users
     WHERE ($1::text IS NOT NULL AND firebase_uid = $1)
        OR ($2::text IS NOT NULL AND LOWER(email) = LOWER($2))
        OR ($3::int IS NOT NULL AND user_id = $3)`,
    [authUid || null, email || null, userId || null]
  );

  for (const row of result.rows) {
    const uid = effectiveFirebaseUid(row.firebase_uid, row.user_id);
    if (uid) uids.add(uid);
    if (row.user_id) userIds.add(row.user_id);
  }
  if (authUid) uids.add(authUid);

  return {
    firebaseUids: [...uids],
    userIds: [...userIds],
  };
}

module.exports = {
  NOTIFICATIONS_TABLE,
  ensureUsersFcmTokenColumn,
  ensureNotificationsTable,
  sendPaymentNotification,
  sendRoleNotification,
  sendDepartmentHeadNotification,
  storeNotification,
  resolveRecipientScope,
};
