/**
 * Activity notifications — in-app + push for major system events.
 * All routes should use these helpers so every role sees relevant updates.
 */

const pool = require('../config/db');
const {
  sendPaymentNotification,
  sendRoleNotification,
  sendDepartmentHeadNotification,
} = require('./notifications');

const ACTIVITY_TYPES = {
  USER_CREATED: 'USER_CREATED',
  USER_UPDATED: 'USER_UPDATED',
  USER_DELETED: 'USER_DELETED',
  STUDENT_CREATED: 'STUDENT_CREATED',
  STUDENT_DELETED: 'STUDENT_DELETED',
  WITHDRAWAL_REQUESTED: 'WITHDRAWAL_REQUESTED',
  WITHDRAWAL_CANCELLED: 'WITHDRAWAL_CANCELLED',
  WITHDRAWAL_DEPT_APPROVED: 'WITHDRAWAL_DEPT_APPROVED',
  WITHDRAWAL_DEPT_REJECTED: 'WITHDRAWAL_DEPT_REJECTED',
  WITHDRAWAL_FINANCE_REVIEW: 'WITHDRAWAL_FINANCE_REVIEW',
  WITHDRAWAL_PAYMENT_REMINDER: 'WITHDRAWAL_PAYMENT_REMINDER',
  WITHDRAWAL_FINANCE_APPROVED: 'WITHDRAWAL_FINANCE_APPROVED',
  WITHDRAWAL_REGISTRAR_READY: 'WITHDRAWAL_REGISTRAR_READY',
  WITHDRAWAL_REGISTRAR_PROCESSED: 'WITHDRAWAL_REGISTRAR_PROCESSED',
  PAYMENT_SUBMITTED: 'PAYMENT_SUBMITTED',
  PAYMENT_PENDING_REVIEW: 'PAYMENT_PENDING_REVIEW',
  PAYMENT_APPROVED: 'PAYMENT_APPROVED',
  PAYMENT_REJECTED: 'PAYMENT_REJECTED',
  GRADUATE_PAYMENT_REMINDER: 'GRADUATE_PAYMENT_REMINDER',
};

async function getStudentAccount(studentId) {
  const result = await pool.query(
    `SELECT
       s.user_id,
       COALESCE(s.full_name, s.student_number::text, 'Student') AS display_name,
       s.department
     FROM public.students s
     WHERE s.student_id = $1
     LIMIT 1`,
    [studentId]
  );
  return result.rows[0] || null;
}

async function notifyUser(userId, title, body, data = {}) {
  if (!userId) return { stored: false, reason: 'no_user_id' };
  try {
    return await sendPaymentNotification(userId, title, body, data);
  } catch (error) {
    console.error('notifyUser failed:', error.message);
    return { stored: false, reason: error.message };
  }
}

async function notifyStudent(studentId, title, body, data = {}) {
  const account = await getStudentAccount(studentId);
  if (!account?.user_id) {
    console.warn('notifyStudent skipped — no user for student', studentId);
    return { stored: false, reason: 'no_student_user' };
  }
  return notifyUser(account.user_id, title, body, {
    ...data,
    studentId: String(studentId),
  });
}

async function notifyRoles(roles, title, body, data = {}) {
  try {
    await sendRoleNotification(roles, title, body, data);
  } catch (error) {
    console.error('notifyRoles failed:', error.message);
  }
}

async function notifyDepartment(department, title, body, data = {}) {
  try {
    await sendDepartmentHeadNotification(department, title, body, data);
  } catch (error) {
    console.error('notifyDepartment failed:', error.message);
  }
}

async function notifyAdmins(title, body, data = {}) {
  return notifyRoles(['admin'], title, body, data);
}

/** Student submitted withdrawal — department, finance, admin, and student confirmation. */
async function notifyWithdrawalRequested(studentId) {
  const account = await getStudentAccount(studentId);
  if (!account) return;

  const name = account.display_name;
  const payload = { type: ACTIVITY_TYPES.WITHDRAWAL_REQUESTED, studentId: String(studentId) };

  await notifyStudent(
    studentId,
    'Withdrawal request submitted',
    'Your withdrawal request was sent to your department. You will be notified when it is reviewed.',
    payload
  );

  await notifyDepartment(
    account.department,
    'New withdrawal request',
    `${name} requested withdrawal. Please review credits and academic standing.`,
    payload
  );

  await notifyRoles(
    ['finance', 'admin'],
    'Withdrawal request submitted',
    `${name} submitted a withdrawal request. Awaiting department academic approval.`,
    payload
  );
}

async function notifyWithdrawalCancelled(studentId) {
  const account = await getStudentAccount(studentId);
  if (!account) return;

  const payload = { type: ACTIVITY_TYPES.WITHDRAWAL_CANCELLED, studentId: String(studentId) };

  await notifyStudent(
    studentId,
    'Withdrawal request cancelled',
    'You cancelled your withdrawal request.',
    payload
  );

  await notifyDepartment(
    account.department,
    'Withdrawal request cancelled',
    `${account.display_name} cancelled their withdrawal request.`,
    payload
  );
}

async function notifyWithdrawalDepartmentDecision(studentId, approved) {
  const account = await getStudentAccount(studentId);
  if (!account) return;

  const name = account.display_name;

  if (approved) {
    const payload = {
      type: ACTIVITY_TYPES.WITHDRAWAL_DEPT_APPROVED,
      studentId: String(studentId),
    };

    await notifyStudent(
      studentId,
      'Department approved withdrawal',
      'Your department approved your withdrawal academically. Finance will review your settlement next.',
      payload
    );

    await notifyRoles(
      ['finance', 'admin'],
      'Withdrawal ready for finance review',
      `${name} was academically approved for withdrawal. Calculate final cost sharing and notify the student.`,
      { type: ACTIVITY_TYPES.WITHDRAWAL_FINANCE_REVIEW, studentId: String(studentId) }
    );
    return;
  }

  await notifyStudent(
    studentId,
    'Withdrawal request rejected',
    'Your department rejected your withdrawal request. Contact your department for details.',
    { type: ACTIVITY_TYPES.WITHDRAWAL_DEPT_REJECTED, studentId: String(studentId) }
  );

  await notifyRoles(
    ['admin'],
    'Withdrawal rejected by department',
    `${name}'s withdrawal request was rejected by the department.`,
    { type: ACTIVITY_TYPES.WITHDRAWAL_DEPT_REJECTED, studentId: String(studentId) }
  );
}

async function notifyAdminUserCreated(userId, email, role) {
  await notifyUser(
    userId,
    'Your account was created',
    `An administrator created your account (${email}) with role ${role}. Check your email for sign-in instructions.`,
    { type: ACTIVITY_TYPES.USER_CREATED, role }
  );
  await notifyAdmins(
    'New staff account created',
    `Account created for ${email} (${role}).`,
    { type: ACTIVITY_TYPES.USER_CREATED, userId: String(userId), role }
  );
}

async function notifyAdminUserUpdated(userId, email, role) {
  await notifyUser(
    userId,
    'Your account was updated',
    `Your account role or department was updated by an administrator (${role}).`,
    { type: ACTIVITY_TYPES.USER_UPDATED, role }
  );
}

async function notifyAdminUserDeleted(userId, email) {
  await notifyUser(
    userId,
    'Account deactivated',
    `Your account (${email}) was deactivated by an administrator.`,
    { type: ACTIVITY_TYPES.USER_DELETED }
  );
  await notifyAdmins(
    'Staff account deactivated',
    `Account ${email} was deactivated.`,
    { type: ACTIVITY_TYPES.USER_DELETED, userId: String(userId) }
  );
}

async function notifyStudentCreated(studentId, email) {
  const account = await getStudentAccount(studentId);
  if (account?.user_id) {
    await notifyUser(
      account.user_id,
      'Welcome to HU Student Debt',
      'Your student account was created. You can sign in to view your cost statement and make payments.',
      { type: ACTIVITY_TYPES.STUDENT_CREATED, studentId: String(studentId) }
    );
  }
  await notifyAdmins(
    'New student registered',
    `${account?.display_name || email || 'A student'} was added to the system.`,
    { type: ACTIVITY_TYPES.STUDENT_CREATED, studentId: String(studentId) }
  );
}

async function notifyStudentDeleted(userId, studentName) {
  if (userId) {
    await notifyUser(
      userId,
      'Student account removed',
      'Your student record was deactivated by an administrator.',
      { type: ACTIVITY_TYPES.STUDENT_DELETED }
    );
  }
  await notifyAdmins(
    'Student record removed',
    `${studentName || 'A student'} was removed from the system.`,
    { type: ACTIVITY_TYPES.STUDENT_DELETED }
  );
}

module.exports = {
  ACTIVITY_TYPES,
  getStudentAccount,
  notifyUser,
  notifyStudent,
  notifyRoles,
  notifyDepartment,
  notifyAdmins,
  notifyWithdrawalRequested,
  notifyWithdrawalCancelled,
  notifyWithdrawalDepartmentDecision,
  notifyAdminUserCreated,
  notifyAdminUserUpdated,
  notifyAdminUserDeleted,
  notifyStudentCreated,
  notifyStudentDeleted,
};
