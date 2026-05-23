const express = require('express');
const pool = require('../config/db');
const { authenticateRequest, requireRoles } = require('../middleware/auth');
const { auditLog } = require('../utils/auditLog');
const { getColumns } = require('../utils/schemaCache');

const router = express.Router();

// Alias so all existing call-sites keep working unchanged.
const getAvailableColumns = getColumns;

async function ensureDepartmentClearanceColumn() {
  const studentColumns = await getAvailableColumns('students', ['department_clearance']);
  if (studentColumns.has('department_clearance')) {
    return;
  }

  await pool.query(`
    ALTER TABLE public.students
    ADD COLUMN IF NOT EXISTS department_clearance VARCHAR(20) NOT NULL DEFAULT 'PENDING'
  `);
}

router.use(authenticateRequest, requireRoles(['department_head']));

router.get('/students', async (req, res) => {
  try {
    // Check if normalized schema is in use
    const hasNormalizedSchema = (
      await pool.query(`SELECT to_regclass('public.departments') AS table_name`)
    ).rows[0].table_name;

    const department = req.user?.role === 'admin'
      ? String(req.query.department || '').trim()
      : String(req.user?.department || '').trim();

    if (!department) {
      return res.status(400).json({ error: 'No department is configured for this user' });
    }

    let result;
    if (hasNormalizedSchema) {
      // Use normalized schema with joins
      result = await pool.query(
        `SELECT
           s.student_id,
           s.student_number,
           u.full_name,
           u.email,
           d.department_name AS department,
           c.campus_name AS campus,
           sai.credit_load,
           es.status_name AS enrollment_status,
           sw.withdrawal_requested_at,
           sc.department_clearance,
           s.updated_at
         FROM public.students s
         LEFT JOIN public.users u ON s.user_id = u.user_id
         LEFT JOIN public.departments d ON s.department_id = d.department_id
         LEFT JOIN public.campuses c ON s.campus_id = c.campus_id
         LEFT JOIN public.student_academic_info sai ON s.student_id = sai.academic_id
         LEFT JOIN public.enrollment_statuses es ON s.enrollment_status_id = es.status_id
         LEFT JOIN public.student_withdrawal sw ON s.student_id = sw.student_id
         LEFT JOIN public.student_clearance sc ON s.student_id = sc.clearance_id
         WHERE LOWER(d.department_name) = LOWER($1)
         ORDER BY s.student_id DESC`,
        [department]
      );
    } else {
      // Use old schema
      const studentColumns = await getAvailableColumns('students', [
        'student_id',
        'student_number',
        'full_name',
        'email',
        'department',
        'campus',
        'enrollment_status',
        'withdrawal_requested_at',
        'credit_load',
        'department_clearance',
        'updated_at',
      ]);

      if (!studentColumns.has('student_id') || !studentColumns.has('student_number')) {
        return res.status(400).json({ error: 'students schema is missing required columns' });
      }

      const fullNameExpr = studentColumns.has('full_name') ? 's.full_name' : "''::text";
      const emailExpr = studentColumns.has('email') ? 's.email' : "''::text";
      const campusExpr = studentColumns.has('campus') ? 's.campus' : "'Main Campus'::text";
      const enrollmentExpr = studentColumns.has('enrollment_status') ? 's.enrollment_status' : "'ACTIVE'::text";
      const withdrawalRequestedAtExpr = studentColumns.has('withdrawal_requested_at')
        ? 's.withdrawal_requested_at'
        : 'NULL::timestamp';
      const creditLoadExpr = studentColumns.has('credit_load') ? 's.credit_load' : 'NULL::numeric';
      const departmentClearanceExpr = studentColumns.has('department_clearance')
        ? 's.department_clearance'
        : "'PENDING'::text";
      const updatedAtExpr = studentColumns.has('updated_at') ? 's.updated_at' : 'NULL::timestamp';

      result = await pool.query(
        `SELECT
           s.student_id,
           s.student_number,
           ${fullNameExpr} AS full_name,
           ${emailExpr} AS email,
           s.department,
           ${campusExpr} AS campus,
           ${creditLoadExpr} AS credit_load,
           ${enrollmentExpr} AS enrollment_status,
           ${withdrawalRequestedAtExpr} AS withdrawal_requested_at,
           ${departmentClearanceExpr} AS department_clearance,
           ${updatedAtExpr} AS updated_at
         FROM public.students s
         WHERE LOWER(COALESCE(s.department, '')) = LOWER($1)
         ORDER BY s.student_id DESC`,
        [department]
      );
    }

    res.json({
      success: true,
      department,
      students: result.rows,
    });
  } catch (error) {
    console.error('Department students list error:', error);
    res.status(500).json({ error: 'Failed to load department students' });
  }
});

router.put('/students/:id/clearance', async (req, res) => {
  try {
    const studentId = Number(req.params.id);
    const clearanceStatus = String(req.body?.department_clearance || '').trim().toUpperCase();

    if (!Number.isFinite(studentId) || studentId <= 0) {
      return res.status(400).json({ error: 'Invalid student id' });
    }

    if (!['PENDING', 'APPROVED', 'REJECTED'].includes(clearanceStatus)) {
      return res.status(400).json({
        error: 'department_clearance must be one of: pending, approved, rejected',
      });
    }

    // Check if normalized schema is in use
    const hasNormalizedSchema = (
      await pool.query(`SELECT to_regclass('public.student_clearance') AS table_name`)
    ).rows[0].table_name;

    const department = req.user?.role === 'admin'
      ? String(req.body?.department || '').trim()
      : String(req.user?.department || '').trim();

    if (!department) {
      return res.status(400).json({ error: 'No department is configured for this user' });
    }

    let result;
    if (hasNormalizedSchema) {
      // Use normalized schema - update student_clearance table
      result = await pool.query(
        `UPDATE public.student_clearance sc
         SET department_clearance = $2, updated_at = NOW()
         FROM public.students s
         JOIN public.departments d ON s.department_id = d.department_id
         WHERE sc.student_id = $1
           AND LOWER(d.department_name) = LOWER($3)
         RETURNING sc.student_id, d.department_name AS department, sc.department_clearance, sc.updated_at`,
        [studentId, clearanceStatus, department]
      );
    } else {
      // Use old schema
      await ensureDepartmentClearanceColumn();

      const studentColumns = await getAvailableColumns('students', [
        'department',
        'department_clearance',
        'updated_at',
      ]);

      const query = studentColumns.has('updated_at')
        ? `UPDATE public.students
           SET department_clearance = $2,
               updated_at = NOW()
           WHERE student_id = $1
             AND LOWER(COALESCE(department, '')) = LOWER($3)
           RETURNING student_id, department, department_clearance, updated_at`
        : `UPDATE public.students
           SET department_clearance = $2
           WHERE student_id = $1
             AND LOWER(COALESCE(department, '')) = LOWER($3)
           RETURNING student_id, department, department_clearance, NOW()::timestamp AS updated_at`;

      result = await pool.query(query, [studentId, clearanceStatus, department]);
    }

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Student not found in your department' });
    }

    return res.json({
      success: true,
      message: 'Department clearance updated',
      student: result.rows[0],
    });
  } catch (error) {
    console.error('Department clearance update error:', error);
    return res.status(500).json({ error: 'Failed to update department clearance' });
  }
});

// POST /api/department/students/:id/withdrawal/approve — approve or reject withdrawal request
router.post('/students/:id/withdrawal/approve', async (req, res) => {
  try {
    const studentId = Number(req.params.id);
    const approved = req.body?.approved;

    if (!Number.isFinite(studentId) || studentId <= 0) {
      return res.status(400).json({ error: 'Invalid student id' });
    }

    if (typeof approved !== 'boolean') {
      return res.status(400).json({ error: 'Missing approval decision' });
    }

    // Check if normalized schema is in use
    const hasNormalizedSchema = (
      await pool.query(`SELECT to_regclass('public.student_withdrawal') AS table_name`)
    ).rows[0].table_name;

    const department = req.user?.role === 'admin'
      ? String(req.body?.department || '').trim()
      : String(req.user?.department || '').trim();

    if (req.user?.role !== 'admin' && !department) {
      return res.status(400).json({ error: 'No department is configured for this user' });
    }

    let result;
    if (hasNormalizedSchema) {
      // Use normalized schema - update student_withdrawal table
      const query = `UPDATE public.student_withdrawal sw
         SET department_withdrawal_approved = $2, updated_at = NOW()
         FROM public.students s
         JOIN public.departments d ON s.department_id = d.department_id
         WHERE sw.student_id = $1
           AND sw.withdrawal_requested_at IS NOT NULL
           AND ($3::text IS NULL OR LOWER(d.department_name) = LOWER($3))
         RETURNING sw.student_id, d.department_name AS department, sw.department_withdrawal_approved, sw.withdrawal_requested_at, sw.updated_at`;

      result = await pool.query(query, [studentId, approved, department || null]);
    } else {
      // Use old schema
      const studentColumns = await getAvailableColumns('students', [
        'department',
        'withdrawal_requested_at',
        'department_withdrawal_approved',
        'updated_at',
      ]);

      if (!studentColumns.has('withdrawal_requested_at') || !studentColumns.has('department_withdrawal_approved')) {
        return res.status(400).json({
          error: 'students withdrawal workflow columns are missing. Run withdrawal workflow migration first.',
        });
      }

      const query = studentColumns.has('updated_at')
        ? `UPDATE public.students
           SET department_withdrawal_approved = $2,
               updated_at = NOW()
           WHERE student_id = $1
             AND withdrawal_requested_at IS NOT NULL
             AND ($3::text IS NULL OR LOWER(COALESCE(department, '')) = LOWER($3))
           RETURNING student_id, department, department_withdrawal_approved, withdrawal_requested_at, updated_at`
        : `UPDATE public.students
           SET department_withdrawal_approved = $2
           WHERE student_id = $1
             AND withdrawal_requested_at IS NOT NULL
             AND ($3::text IS NULL OR LOWER(COALESCE(department, '')) = LOWER($3))
           RETURNING student_id, department, department_withdrawal_approved, withdrawal_requested_at, NOW()::timestamp AS updated_at`;

      result = await pool.query(query, [studentId, approved, department || null]);
    }

    if (result.rows.length === 0) {
      return res.status(404).json({
        error: req.user?.role === 'admin'
          ? 'Student not found or no withdrawal request exists'
          : 'Student not in your department or no withdrawal request exists',
      });
    }

    const action = approved ? 'approved' : 'rejected';

    await auditLog(
      req,
      approved ? 'withdrawal.approve' : 'withdrawal.reject',
      { type: 'student', id: studentId },
      null,
      result.rows[0],
      { department: department || null }
    );

    return res.json({
      success: true,
      message: `Withdrawal request ${action} successfully.`,
      student: result.rows[0],
    });
  } catch (error) {
    console.error('Withdrawal approval error:', error);
    return res.status(500).json({ error: 'Failed to process withdrawal approval' });
  }
});

module.exports = router;
