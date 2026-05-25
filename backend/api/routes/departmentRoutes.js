const express = require("express");
const pool = require("../config/db");
const { authenticateRequest, requireRoles } = require("../middleware/auth");
const { auditLog } = require("../utils/auditLog");
const { getColumns } = require("../utils/schemaCache");
const {
  notifyWithdrawalDepartmentDecision,
} = require("../utils/activityNotifications");

const router = express.Router();

// Alias so all existing call-sites keep working unchanged.
const getAvailableColumns = getColumns;

/** Tuition share % tiers used by registrar import and department credit updates. */
function tuitionShareFromCredits(credits) {
  if (!Number.isFinite(credits)) return null;
  if (credits >= 15) return 15.0;
  if (credits >= 12) return 11.25;
  if (credits >= 8) return 7.5;
  if (credits >= 1) return 3.75;
  return 0.0;
}

function resolveDepartmentScope(req, bodyDepartment = "") {
  if (req.user?.role === "admin") {
    return String(bodyDepartment || req.query?.department || "").trim() || null;
  }
  return String(req.user?.department || "").trim() || null;
}

async function ensureDepartmentClearanceColumn() {
  const studentColumns = await getAvailableColumns("students", [
    "department_clearance",
  ]);
  if (studentColumns.has("department_clearance")) {
    return;
  }

  await pool.query(`
    ALTER TABLE public.students
    ADD COLUMN IF NOT EXISTS department_clearance VARCHAR(20) NOT NULL DEFAULT 'PENDING'
  `);
}

router.use(authenticateRequest, requireRoles(["department_head"]));

router.get("/students", async (req, res) => {
  try {
    const studentColumns = await getAvailableColumns("students", [
      "student_id",
      "student_number",
      "full_name",
      "email",
      "department",
      "campus",
      "enrollment_status",
      "withdrawal_requested_at",
      "withdrawal_status",
      "department_withdrawal_approved",
      "credit_load",
      "credits_registered",
      "tuition_share_percent",
      "department_clearance",
      "updated_at",
    ]);

    if (
      !studentColumns.has("student_id") ||
      !studentColumns.has("student_number")
    ) {
      return res
        .status(400)
        .json({ error: "students schema is missing required columns" });
    }

    // Allow admins to query by department parameter
    // For department heads, use their configured department or allow override
    let department;
    if (req.user?.role === "admin") {
      department = String(req.query.department || "").trim();
    } else {
      department = String(
        req.query.department || req.user?.department || "",
      ).trim();
    }

    if (!department) {
      return res.status(400).json({
        error:
          "No department specified. Please provide a department query parameter or ensure your user account has a department configured.",
        userDepartment: req.user?.department,
        userRole: req.user?.role,
      });
    }

    const fullNameExpr = studentColumns.has("full_name")
      ? "s.full_name"
      : "''::text";
    const emailExpr = studentColumns.has("email") ? "s.email" : "''::text";
    const campusExpr = studentColumns.has("campus")
      ? "s.campus"
      : "'Main Campus'::text";
    const enrollmentExpr = studentColumns.has("enrollment_status")
      ? "s.enrollment_status"
      : "'ACTIVE'::text";
    const withdrawalRequestedAtExpr = studentColumns.has(
      "withdrawal_requested_at",
    )
      ? "s.withdrawal_requested_at"
      : "NULL::timestamp";
    const creditsRegisteredExpr =
      studentColumns.has("credits_registered") &&
      studentColumns.has("credit_load")
        ? "COALESCE(s.credits_registered, s.credit_load::integer) AS credits_registered"
        : studentColumns.has("credits_registered")
          ? "s.credits_registered"
          : studentColumns.has("credit_load")
            ? "s.credit_load::integer AS credits_registered"
            : "NULL::integer AS credits_registered";
    const withdrawalStatusExpr = studentColumns.has("withdrawal_status")
      ? "s.withdrawal_status"
      : "NULL::text";
    const departmentWithdrawalApprovedExpr = studentColumns.has(
      "department_withdrawal_approved",
    )
      ? "s.department_withdrawal_approved"
      : "NULL::boolean";
    const departmentClearanceExpr = studentColumns.has("department_clearance")
      ? "s.department_clearance"
      : "'PENDING'::text";
    const updatedAtExpr = studentColumns.has("updated_at")
      ? "s.updated_at"
      : "NULL::timestamp";

    const result = await pool.query(
      `SELECT
         s.student_id,
         s.student_number,
         ${fullNameExpr} AS full_name,
         ${emailExpr} AS email,
         s.department,
         ${campusExpr} AS campus,
         ${creditsRegisteredExpr},
         ${enrollmentExpr} AS enrollment_status,
         ${withdrawalRequestedAtExpr} AS withdrawal_requested_at,
         ${withdrawalStatusExpr} AS withdrawal_status,
         ${departmentWithdrawalApprovedExpr} AS department_withdrawal_approved,
         ${departmentClearanceExpr} AS department_clearance,
         ${updatedAtExpr} AS updated_at
       FROM public.students s
       WHERE LOWER(COALESCE(s.department, '')) = LOWER($1)
       ORDER BY s.student_id DESC`,
      [department],
    );

    res.json({
      success: true,
      department,
      students: result.rows,
    });
  } catch (error) {
    console.error("Department students list error:", error);
    res.status(500).json({ error: "Failed to load department students" });
  }
});

// PUT /api/department/students/:id/credits — record credit hours for withdrawal / tuition share
router.put("/students/:id/credits", async (req, res) => {
  try {
    const studentId = Number(req.params.id);
    const rawCredits = req.body?.credits_registered;

    if (!Number.isFinite(studentId) || studentId <= 0) {
      return res.status(400).json({ error: "Invalid student id" });
    }

    let credits = null;
    if (rawCredits !== null && rawCredits !== undefined && rawCredits !== "") {
      credits = Number.parseInt(String(rawCredits), 10);
      if (!Number.isFinite(credits) || credits < 0) {
        return res
          .status(400)
          .json({ error: "credits_registered must be a non-negative integer" });
      }
    }

    const department = resolveDepartmentScope(req, req.body?.department);
    if (req.user?.role !== "admin" && !department) {
      return res
        .status(400)
        .json({ error: "No department is configured for this user" });
    }

    const studentColumns = await getAvailableColumns("students", [
      "department",
      "credits_registered",
      "credit_load",
      "tuition_share_percent",
      "updated_at",
    ]);

    if (
      !studentColumns.has("credits_registered") &&
      !studentColumns.has("credit_load")
    ) {
      return res.status(400).json({
        error:
          "students table is missing credits_registered. Run add_credit_load_adjustment.sql migration first.",
      });
    }

    const setParts = [];
    const vals = [];
    const addSet = (col, val) => {
      setParts.push(`${col} = $${vals.length + 1}`);
      vals.push(val);
    };

    if (studentColumns.has("credits_registered")) {
      addSet("credits_registered", credits);
    }
    if (studentColumns.has("credit_load")) {
      addSet("credit_load", credits);
    }
    if (studentColumns.has("tuition_share_percent")) {
      const share = tuitionShareFromCredits(credits);
      if (share !== null) {
        addSet("tuition_share_percent", share);
      }
    }
    if (studentColumns.has("updated_at")) {
      setParts.push("updated_at = NOW()");
    }

    if (setParts.length === 0) {
      return res
        .status(400)
        .json({ error: "No credit columns available to update" });
    }

    vals.push(studentId);
    const studentIdParam = vals.length;
    vals.push(department);

    const result = await pool.query(
      `UPDATE public.students
       SET ${setParts.join(", ")}
       WHERE student_id = $${studentIdParam}
         AND ($${studentIdParam + 1}::text IS NULL OR LOWER(COALESCE(department, '')) = LOWER($${studentIdParam + 1}))
       RETURNING student_id,
         department,
         ${studentColumns.has("credits_registered") ? "credits_registered" : "NULL::integer AS credits_registered"},
         ${studentColumns.has("tuition_share_percent") ? "tuition_share_percent" : "NULL::numeric AS tuition_share_percent"},
         ${studentColumns.has("updated_at") ? "updated_at" : "NOW()::timestamp AS updated_at"}`,
      vals,
    );

    if (result.rows.length === 0) {
      return res
        .status(404)
        .json({ error: "Student not found in your department" });
    }

    await auditLog(
      req,
      "student.credits_update",
      { type: "student", id: studentId },
      null,
      result.rows[0],
      {
        credits_registered: credits,
        department: department || null,
      },
    );

    return res.json({
      success: true,
      message: "Credits updated",
      student: result.rows[0],
    });
  } catch (error) {
    console.error("Department credits update error:", error);
    return res.status(500).json({ error: "Failed to update credits" });
  }
});

router.put("/students/:id/clearance", async (req, res) => {
  try {
    const studentId = Number(req.params.id);
    const clearanceStatus = String(req.body?.department_clearance || "")
      .trim()
      .toUpperCase();

    if (!Number.isFinite(studentId) || studentId <= 0) {
      return res.status(400).json({ error: "Invalid student id" });
    }

    if (!["PENDING", "APPROVED", "REJECTED"].includes(clearanceStatus)) {
      return res.status(400).json({
        error:
          "department_clearance must be one of: pending, approved, rejected",
      });
    }

    await ensureDepartmentClearanceColumn();

    const studentColumns = await getAvailableColumns("students", [
      "department",
      "department_clearance",
      "updated_at",
    ]);

    const department =
      req.user?.role === "admin"
        ? String(req.body?.department || "").trim()
        : String(req.user?.department || "").trim();

    if (!department) {
      return res
        .status(400)
        .json({ error: "No department is configured for this user" });
    }

    const query = studentColumns.has("updated_at")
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

    const result = await pool.query(query, [
      studentId,
      clearanceStatus,
      department,
    ]);

    if (result.rows.length === 0) {
      return res
        .status(404)
        .json({ error: "Student not found in your department" });
    }

    return res.json({
      success: true,
      message: "Department clearance updated",
      student: result.rows[0],
    });
  } catch (error) {
    console.error("Department clearance update error:", error);
    return res
      .status(500)
      .json({ error: "Failed to update department clearance" });
  }
});

// POST /api/department/students/:id/withdrawal/approve — approve or reject withdrawal request
router.post("/students/:id/withdrawal/approve", async (req, res) => {
  try {
    const studentId = Number(req.params.id);
    const approved = req.body?.approved;

    if (!Number.isFinite(studentId) || studentId <= 0) {
      return res.status(400).json({ error: "Invalid student id" });
    }

    if (typeof approved !== "boolean") {
      return res.status(400).json({ error: "Missing approval decision" });
    }

    const studentColumns = await getAvailableColumns("students", [
      "department",
      "full_name",
      "withdrawal_requested_at",
      "withdrawal_status",
      "department_withdrawal_approved",
      "updated_at",
    ]);

    if (
      !studentColumns.has("withdrawal_requested_at") ||
      !studentColumns.has("department_withdrawal_approved")
    ) {
      return res.status(400).json({
        error:
          "students withdrawal workflow columns are missing. Run withdrawal workflow migration first.",
      });
    }

    const department =
      req.user?.role === "admin"
        ? String(req.body?.department || "").trim()
        : String(req.user?.department || "").trim();

    if (req.user?.role !== "admin" && !department) {
      return res
        .status(400)
        .json({ error: "No department is configured for this user" });
    }

    const statusClause = !studentColumns.has("withdrawal_status")
      ? ""
      : approved
        ? ", withdrawal_status = 'academic_approved'"
        : ", withdrawal_status = 'department_rejected'";

    const returningCols = [
      "student_id",
      "department",
      "department_withdrawal_approved",
      "withdrawal_requested_at",
      studentColumns.has("full_name") ? "full_name" : null,
      studentColumns.has("withdrawal_status") ? "withdrawal_status" : null,
      studentColumns.has("updated_at")
        ? "updated_at"
        : "NOW()::timestamp AS updated_at",
    ].filter(Boolean);

    const query = studentColumns.has("updated_at")
      ? `UPDATE public.students
         SET department_withdrawal_approved = $2${statusClause},
             updated_at = NOW()
         WHERE student_id = $1
           AND withdrawal_requested_at IS NOT NULL
           AND ($3::text IS NULL OR LOWER(COALESCE(department, '')) = LOWER($3))
         RETURNING ${returningCols.join(", ")}`
      : `UPDATE public.students
         SET department_withdrawal_approved = $2${statusClause}
         WHERE student_id = $1
           AND withdrawal_requested_at IS NOT NULL
           AND ($3::text IS NULL OR LOWER(COALESCE(department, '')) = LOWER($3))
         RETURNING ${returningCols.join(", ")}`;

    const result = await pool.query(query, [
      studentId,
      approved,
      department || null,
    ]);

    if (result.rows.length === 0) {
      return res.status(404).json({
        error:
          req.user?.role === "admin"
            ? "Student not found or no withdrawal request exists"
            : "Student not in your department or no withdrawal request exists",
      });
    }

    const action = approved ? "approved" : "rejected";

    await notifyWithdrawalDepartmentDecision(studentId, approved);

    await auditLog(
      req,
      approved ? "withdrawal.approve" : "withdrawal.reject",
      { type: "student", id: studentId },
      null,
      result.rows[0],
      { department: department || null },
    );

    return res.json({
      success: true,
      message: `Withdrawal request ${action} successfully.`,
      student: result.rows[0],
    });
  } catch (error) {
    console.error("Withdrawal approval error:", error);
    return res
      .status(500)
      .json({ error: "Failed to process withdrawal approval" });
  }
});

module.exports = router;
