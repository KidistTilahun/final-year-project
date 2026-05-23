const pool = require('../config/db');

/**
 * Utility functions for working with the normalized student schema
 * These functions provide a clean interface to query the normalized tables
 */

/**
 * Get complete student information using normalized tables
 * @param {number} studentId - The student ID
 * @returns {Promise<Object>} - Complete student object with all related data
 */
async function getStudentById(studentId) {
  const result = await pool.query(
    `SELECT 
      s.student_id,
      s.user_id,
      s.student_number,
      s.enrollment_year,
      s.batch_year,
      s.enrollment_date,
      s.preparatory_school,
      s.created_at,
      s.updated_at,
      d.department_id,
      d.department_name AS department,
      d.department_code,
      c.campus_id,
      c.campus_name AS campus,
      c.campus_code,
      es.status_id,
      es.status_name AS enrollment_status,
      es.status_description,
      sci.phone,
      sci.tin,
      la.arrangement_id,
      la.arrangement_name AS living_arrangement,
      sai.credit_load,
      sai.credits_registered,
      sai.graduation_date,
      sai.repayment_start_date,
      sc.clearance_id,
      sc.clearance_status,
      sc.department_clearance,
      sc.cost_sharing_statement_accepted,
      sc.cost_sharing_accepted_date,
      sc.cost_sharing_statement_generated_date,
      sw.withdrawal_id,
      sw.withdrawal_requested_at,
      sw.department_withdrawal_approved,
      sw.finance_withdrawal_approved,
      sw.registrar_withdrawal_processed,
      sw.withdrawal_status,
      spp.preference_id,
      spp.payment_model_id,
      pm.model_name AS payment_model,
      spp.tuition_share_percent,
      spp.pre_payment_amount,
      spp.pre_payment_date,
      spp.pre_payment_clearance,
      u.full_name,
      u.email
    FROM public.students s
    LEFT JOIN public.departments d ON s.department_id = d.department_id
    LEFT JOIN public.campuses c ON s.campus_id = c.campus_id
    LEFT JOIN public.enrollment_statuses es ON s.enrollment_status_id = es.status_id
    LEFT JOIN public.student_contact_info sci ON s.student_id = sci.student_id
    LEFT JOIN public.living_arrangements la ON sci.living_arrangement_id = la.arrangement_id
    LEFT JOIN public.student_academic_info sai ON s.student_id = sai.academic_id
    LEFT JOIN public.student_clearance sc ON s.student_id = sc.clearance_id
    LEFT JOIN public.student_withdrawal sw ON s.student_id = sw.withdrawal_id
    LEFT JOIN public.student_payment_preferences spp ON s.student_id = spp.preference_id
    LEFT JOIN public.payment_models pm ON spp.payment_model_id = pm.model_id
    LEFT JOIN public.users u ON s.user_id = u.user_id
    WHERE s.student_id = $1`,
    [studentId]
  );

  return result.rows[0] || null;
}

/**
 * Get student by user ID
 * @param {number} userId - The user ID
 * @returns {Promise<Object>} - Student object
 */
async function getStudentByUserId(userId) {
  const result = await pool.query(
    `SELECT s.student_id, s.student_number, s.user_id
    FROM public.students s
    WHERE s.user_id = $1`,
    [userId]
  );

  return result.rows[0] || null;
}

/**
 * Get student by Firebase UID
 * @param {string} firebaseUid - The Firebase UID
 * @returns {Promise<Object>} - Student object
 */
async function getStudentByFirebaseUid(firebaseUid) {
  const result = await pool.query(
    `SELECT s.student_id, s.student_number, s.user_id
    FROM public.students s
    JOIN public.users u ON s.user_id = u.user_id
    WHERE u.firebase_uid = $1`,
    [firebaseUid]
  );

  return result.rows[0] || null;
}

/**
 * Get student by email
 * @param {string} email - The email address
 * @returns {Promise<Object>} - Student object
 */
async function getStudentByEmail(email) {
  const result = await pool.query(
    `SELECT s.student_id, s.student_number, s.user_id
    FROM public.students s
    JOIN public.users u ON s.user_id = u.user_id
    WHERE LOWER(TRIM(u.email)) = LOWER(TRIM($1))`,
    [email]
  );

  return result.rows[0] || null;
}

/**
 * Update student withdrawal status
 * @param {number} studentId - The student ID
 * @param {Object} withdrawalData - Withdrawal data to update
 * @returns {Promise<void>}
 */
async function updateWithdrawalStatus(studentId, withdrawalData) {
  const {
    withdrawal_status,
    withdrawal_requested_at,
    department_withdrawal_approved,
    finance_withdrawal_approved,
    registrar_withdrawal_processed,
  } = withdrawalData;

  await pool.query(
    `UPDATE public.student_withdrawal
    SET 
      withdrawal_status = COALESCE($1, withdrawal_status),
      withdrawal_requested_at = COALESCE($2, withdrawal_requested_at),
      department_withdrawal_approved = COALESCE($3, department_withdrawal_approved),
      finance_withdrawal_approved = COALESCE($4, finance_withdrawal_approved),
      registrar_withdrawal_processed = COALESCE($5, registrar_withdrawal_processed),
      updated_at = NOW()
    WHERE student_id = $6`,
    [
      withdrawal_status,
      withdrawal_requested_at,
      department_withdrawal_approved,
      finance_withdrawal_approved,
      registrar_withdrawal_processed,
      studentId,
    ]
  );
}

/**
 * Update student clearance status
 * @param {number} studentId - The student ID
 * @param {Object} clearanceData - Clearance data to update
 * @returns {Promise<void>}
 */
async function updateClearanceStatus(studentId, clearanceData) {
  const {
    clearance_status,
    department_clearance,
    cost_sharing_statement_accepted,
    cost_sharing_accepted_date,
    cost_sharing_statement_generated_date,
  } = clearanceData;

  await pool.query(
    `UPDATE public.student_clearance
    SET 
      clearance_status = COALESCE($1, clearance_status),
      department_clearance = COALESCE($2, department_clearance),
      cost_sharing_statement_accepted = COALESCE($3, cost_sharing_statement_accepted),
      cost_sharing_accepted_date = COALESCE($4, cost_sharing_accepted_date),
      cost_sharing_statement_generated_date = COALESCE($5, cost_sharing_statement_generated_date),
      updated_at = NOW()
    WHERE student_id = $6`,
    [
      clearance_status,
      department_clearance,
      cost_sharing_statement_accepted,
      cost_sharing_accepted_date,
      cost_sharing_statement_generated_date,
      studentId,
    ]
  );
}

/**
 * Update student payment preferences
 * @param {number} studentId - The student ID
 * @param {Object} paymentData - Payment data to update
 * @returns {Promise<void>}
 */
async function updatePaymentPreferences(studentId, paymentData) {
  const {
    payment_model_id,
    tuition_share_percent,
    pre_payment_amount,
    pre_payment_date,
    pre_payment_clearance,
  } = paymentData;

  await pool.query(
    `UPDATE public.student_payment_preferences
    SET 
      payment_model_id = COALESCE($1, payment_model_id),
      tuition_share_percent = COALESCE($2, tuition_share_percent),
      pre_payment_amount = COALESCE($3, pre_payment_amount),
      pre_payment_date = COALESCE($4, pre_payment_date),
      pre_payment_clearance = COALESCE($5, pre_payment_clearance),
      updated_at = NOW()
    WHERE student_id = $6`,
    [
      payment_model_id,
      tuition_share_percent,
      pre_payment_amount,
      pre_payment_date,
      pre_payment_clearance,
      studentId,
    ]
  );
}

/**
 * Get or create department by name
 * @param {string} departmentName - The department name
 * @returns {Promise<number>} - Department ID
 */
async function getOrCreateDepartment(departmentName) {
  const result = await pool.query(
    `SELECT department_id FROM public.departments WHERE department_name = $1`,
    [departmentName]
  );

  if (result.rows.length > 0) {
    return result.rows[0].department_id;
  }

  const deptCode = departmentName.substring(0, 3).toUpperCase();
  const insertResult = await pool.query(
    `INSERT INTO public.departments (department_name, department_code)
    VALUES ($1, $2)
    RETURNING department_id`,
    [departmentName, deptCode]
  );

  return insertResult.rows[0].department_id;
}

/**
 * Get or create campus by name
 * @param {string} campusName - The campus name
 * @returns {Promise<number>} - Campus ID
 */
async function getOrCreateCampus(campusName) {
  const result = await pool.query(
    `SELECT campus_id FROM public.campuses WHERE campus_name = $1`,
    [campusName]
  );

  if (result.rows.length > 0) {
    return result.rows[0].campus_id;
  }

  const campusCode = campusName.substring(0, 3).toUpperCase();
  const insertResult = await pool.query(
    `INSERT INTO public.campuses (campus_name, campus_code)
    VALUES ($1, $2)
    RETURNING campus_id`,
    [campusName, campusCode]
  );

  return insertResult.rows[0].campus_id;
}

/**
 * Get payment model ID by name
 * @param {string} modelName - The payment model name
 * @returns {Promise<number>} - Payment model ID
 */
async function getPaymentModelId(modelName) {
  const result = await pool.query(
    `SELECT model_id FROM public.payment_models WHERE model_name = $1`,
    [modelName]
  );

  return result.rows[0]?.model_id || null;
}

/**
 * Get enrollment status ID by name
 * @param {string} statusName - The enrollment status name
 * @returns {Promise<number>} - Enrollment status ID
 */
async function getEnrollmentStatusId(statusName) {
  const result = await pool.query(
    `SELECT status_id FROM public.enrollment_statuses WHERE status_name = $1`,
    [statusName]
  );

  return result.rows[0]?.status_id || null;
}

/**
 * Get living arrangement ID by name
 * @param {string} arrangementName - The living arrangement name
 * @returns {Promise<number>} - Living arrangement ID
 */
async function getLivingArrangementId(arrangementName) {
  const result = await pool.query(
    `SELECT arrangement_id FROM public.living_arrangements WHERE arrangement_name = $1`,
    [arrangementName]
  );

  return result.rows[0]?.arrangement_id || null;
}

module.exports = {
  getStudentById,
  getStudentByUserId,
  getStudentByFirebaseUid,
  getStudentByEmail,
  updateWithdrawalStatus,
  updateClearanceStatus,
  updatePaymentPreferences,
  getOrCreateDepartment,
  getOrCreateCampus,
  getPaymentModelId,
  getEnrollmentStatusId,
  getLivingArrangementId,
};
