const express = require("express");
const pool = require("../config/db");
const firebaseAdmin = require("../config/firebaseAdmin");
const { verifyBearerIdentity } = require("../utils/firebaseIdentity");
const { hasColumn, getColumns } = require("../utils/schemaCache");
const {
  notifyWithdrawalRequested,
  notifyWithdrawalCancelled,
} = require("../utils/activityNotifications");
const {
  fetchDepartmentCostConfig,
  fetchLatestDepartmentCostConfig,
  calculateAnnualStudentDebt,
  buildPayableLineItems,
  normalizeTuitionSharePercent,
} = require("../utils/costSharingConfig");

const router = express.Router();

// Alias so all existing call-sites keep working unchanged.
const getAvailableColumns = getColumns;

async function authenticateToken(req, res, next) {
  try {
    let firebaseUid = null;
    let email = null;

    try {
      const identity = await verifyBearerIdentity(req);
      firebaseUid = identity.uid;
      email = identity.email;
    } catch (error) {
      return res.status(error.statusCode || 401).json({
        error: error.message || "Authentication required",
        code: "UNAUTHORIZED",
      });
    }

    if (!firebaseUid && !email) {
      return res.status(401).json({
        error: "Authentication required",
        code: "UNAUTHORIZED",
      });
    }

    const userResult = await pool.query(
      `SELECT s.student_id
       FROM public.users u
       JOIN public.students s ON s.user_id = u.user_id
       WHERE ($1::text IS NOT NULL AND u.firebase_uid = $1)
          OR ($2::text IS NOT NULL AND LOWER(TRIM(u.email)) = LOWER(TRIM($2)))
       ORDER BY CASE WHEN $1::text IS NOT NULL AND u.firebase_uid = $1 THEN 0 ELSE 1 END
       LIMIT 1`,
      [firebaseUid, email],
    );

    let studentId =
      userResult.rows.length > 0 ? Number(userResult.rows[0].student_id) : null;

    // Fallback for old rows where students.email exists but linkage is missing.
    if (!studentId && email) {
      const studentHasEmail = await hasColumn("students", "email");

      if (studentHasEmail) {
        const byEmail = await pool.query(
          `SELECT student_id
           FROM public.students
           WHERE LOWER(TRIM(email)) = LOWER(TRIM($1))
           ORDER BY student_id DESC
           LIMIT 1`,
          [email],
        );

        if (byEmail.rows.length > 0) {
          studentId = Number(byEmail.rows[0].student_id);
        }
      }
    }

    if (!studentId) {
      return res.status(401).json({
        error: "Unable to resolve logged-in student",
        code: "UNAUTHORIZED",
      });
    }

    req.user = {
      student_id: studentId,
      firebase_uid: firebaseUid,
      email,
    };

    next();
  } catch (error) {
    console.error("Authentication middleware error:", error);
    return res.status(500).json({ error: "Authentication failed" });
  }
}

// GET /api/student/cost-breakdown — get student's detailed cost statement
router.get("/cost-breakdown", authenticateToken, async (req, res) => {
  try {
    const studentId = req.user.student_id;

    const studentCols = await getAvailableColumns("students", [
      "full_name",
      "campus",
      "department",
    ]);
    const contractCols = await getAvailableColumns("contracts", [
      "is_active",
      "academic_year",
      "tuition_share_percent",
      "program",
    ]);

    const fullNameExpr = studentCols.has("full_name")
      ? "s.full_name"
      : "u.full_name";
    const studentCampusExpr = studentCols.has("campus")
      ? "s.campus"
      : "'Main Campus'::text";
    const studentDepartmentExpr = studentCols.has("department")
      ? "s.department"
      : "''::text";
    const needsUsersJoin = !studentCols.has("full_name");
    const activeContractClause = contractCols.has("is_active")
      ? "AND c.is_active = true"
      : "";
    const contractProgramExpr = contractCols.has("program")
      ? "c.program"
      : "NULL::text";

    const baseResult = await pool.query(
      `SELECT
         ${fullNameExpr} AS full_name,
         COALESCE(${contractProgramExpr}, ${studentDepartmentExpr}) AS department,
         ${studentCampusExpr} AS campus,
         c.academic_year,
         c.tuition_share_percent
       FROM public.students s
       JOIN public.contracts c ON s.student_id = c.student_id
       ${activeContractClause}
       ${needsUsersJoin ? "LEFT JOIN public.users u ON s.user_id = u.user_id" : ""}
       WHERE s.student_id = $1
       LIMIT 1`,
      [studentId],
    );

    if (baseResult.rows.length === 0) {
      return res.status(404).json({ error: "Student contract not found" });
    }

    const base = baseResult.rows[0];
    let resolved = await fetchDepartmentCostConfig(pool, {
      department: base.department,
      campus: base.campus,
      academicYear: base.academic_year,
    });

    if (!resolved.config) {
      resolved = await fetchLatestDepartmentCostConfig(pool, {
        department: base.department,
        campus: base.campus,
      });
    }

    if (!resolved.config) {
      return res.status(404).json({
        error: "No cost-sharing configuration found for this department",
        department: base.department,
        campus: base.campus,
        academicYear: base.academic_year,
      });
    }

    const tuitionSharePercent = normalizeTuitionSharePercent(
      base.tuition_share_percent,
    );
    const cfg = resolved.config;
    const tuitionShare = cfg.tuitionCostPerYear * (tuitionSharePercent / 100);
    const foodAnnual = cfg.foodCostPerMonth * 10;
    const totalDebt = calculateAnnualStudentDebt(cfg, tuitionSharePercent);
    const payableLineItems = buildPayableLineItems(cfg, tuitionSharePercent);

    const payments = await pool.query(
      `SELECT
         ph.payment_id,
         ph.amount,
         ph.payment_method,
         ph.transaction_ref,
         ph.status,
         ph.payment_date
       FROM public.payment_history ph
       JOIN public.debt_records dr ON dr.debt_id = ph.debt_id
       WHERE dr.student_id = $1
       ORDER BY ph.payment_date DESC`,
      [studentId],
    );

    res.json({
      success: true,
      costBreakdown: {
        fullName: base.full_name,
        program: base.department,
        campus: base.campus,
        academicYear: base.academic_year,
        tuitionFullCost: cfg.tuitionCostPerYear,
        tuitionStudentShare: Number(tuitionShare.toFixed(2)),
        boardingCost: cfg.boardingCostPerYear,
        foodCostMonthly: cfg.foodCostPerMonth,
        foodCostAnnual: Number(foodAnnual.toFixed(2)),
        healthInsuranceFee: Number(cfg.healthInsuranceFee.toFixed(2)),
        otherFees: Number(cfg.otherFees.toFixed(2)),
        totalDebt,
        tuitionSharePercent,
        payableLineItems,
        configSource: resolved.source,
      },
      paymentHistory: payments.rows,
    });
  } catch (error) {
    console.error("Cost breakdown error:", error);
    res.status(500).json({ error: "Failed to load cost breakdown" });
  }
});

// GET /api/student/payments — get student's payment history
router.get("/payments", authenticateToken, async (req, res) => {
  try {
    const studentId = req.user.student_id;

    const result = await pool.query(
      `SELECT
         ph.payment_id,
         ph.amount,
         ph.payment_method,
         ph.transaction_ref,
         ph.status,
         ph.payment_date
       FROM public.payment_history ph
       JOIN public.debt_records dr ON dr.debt_id = ph.debt_id
       WHERE dr.student_id = $1
       ORDER BY ph.payment_date DESC`,
      [studentId],
    );

    res.json({
      success: true,
      payments: result.rows,
    });
  } catch (error) {
    console.error("Student payments error:", error);
    res.status(500).json({ error: "Failed to load payments" });
  }
});

// POST /api/student/withdrawal/request — submit student withdrawal request (Step 1)
router.post("/withdrawal/request", authenticateToken, async (req, res) => {
  try {
    const studentId = req.user.student_id;

    const studentColumns = await getAvailableColumns("students", [
      "withdrawal_status",
      "withdrawal_requested_at",
      "department_withdrawal_approved",
      "registrar_withdrawal_processed",
      "updated_at",
    ]);

    if (
      !studentColumns.has("withdrawal_status") ||
      !studentColumns.has("withdrawal_requested_at")
    ) {
      return res.status(400).json({
        error:
          "students.withdrawal_status or withdrawal_requested_at column is missing. Run withdrawal workflow migration first.",
      });
    }

    const existing = await pool.query(
      `SELECT withdrawal_status FROM public.students WHERE student_id = $1 LIMIT 1`,
      [studentId],
    );
    if (existing.rows.length === 0) {
      return res.status(404).json({ error: "Student not found" });
    }
    if (existing.rows[0].withdrawal_status === "requested") {
      return res.status(409).json({ error: "Withdrawal already requested" });
    }

    const setParts = [
      "withdrawal_status = 'requested'",
      "withdrawal_requested_at = NOW()",
    ];
    if (studentColumns.has("department_withdrawal_approved")) {
      setParts.push("department_withdrawal_approved = NULL");
    }
    if (studentColumns.has("registrar_withdrawal_processed")) {
      setParts.push("registrar_withdrawal_processed = FALSE");
    }
    if (studentColumns.has("updated_at")) {
      setParts.push("updated_at = NOW()");
    }

    await pool.query(
      `UPDATE public.students SET ${setParts.join(", ")} WHERE student_id = $1`,
      [studentId],
    );

    await notifyWithdrawalRequested(studentId);

    return res.json({
      success: true,
      message: "Withdrawal request submitted",
    });
  } catch (error) {
    console.error("Withdrawal request error:", error);
    return res
      .status(500)
      .json({ error: "Failed to submit withdrawal request" });
  }
});

// DELETE /api/student/withdrawal/request — cancel student withdrawal request (Step 1)
router.delete("/withdrawal/request", authenticateToken, async (req, res) => {
  try {
    const studentId = req.user.student_id;

    const studentColumns = await getAvailableColumns("students", [
      "withdrawal_status",
      "withdrawal_requested_at",
      "updated_at",
    ]);

    if (
      !studentColumns.has("withdrawal_status") ||
      !studentColumns.has("withdrawal_requested_at")
    ) {
      return res.status(400).json({
        error:
          "students.withdrawal_status or withdrawal_requested_at column is missing. Run withdrawal workflow migration first.",
      });
    }

    const existing = await pool.query(
      `SELECT withdrawal_status FROM public.students WHERE student_id = $1 LIMIT 1`,
      [studentId],
    );
    if (existing.rows.length === 0) {
      return res.status(404).json({ error: "Student not found" });
    }

    if (existing.rows[0].withdrawal_status !== "requested") {
      return res
        .status(400)
        .json({ error: "Request cannot be cancelled at this stage" });
    }

    const setParts = [
      "withdrawal_status = NULL",
      "withdrawal_requested_at = NULL",
    ];
    if (studentColumns.has("updated_at")) {
      setParts.push("updated_at = NOW()");
    }

    await pool.query(
      `UPDATE public.students SET ${setParts.join(", ")} WHERE student_id = $1`,
      [studentId],
    );

    await notifyWithdrawalCancelled(studentId);

    return res.json({
      success: true,
      message: "Withdrawal request cancelled",
    });
  } catch (error) {
    console.error("Withdrawal cancel error:", error);
    return res
      .status(500)
      .json({ error: "Failed to cancel withdrawal request" });
  }
});

/**
 * POST /api/student/statement/accept
 * Mark the Cost-Sharing Statement as accepted by the student.
 */
router.post("/statement/accept", authenticateToken, async (req, res) => {
  try {
    const studentId = req.user.student_id;

    await pool.query(
      `UPDATE public.students
       SET cost_sharing_statement_accepted = TRUE,
           cost_sharing_accepted_date = NOW(),
           updated_at = NOW()
       WHERE student_id = $1`,
      [studentId],
    );

    res.json({
      success: true,
      message: "Cost-Sharing Statement accepted successfully",
    });
  } catch (error) {
    console.error("Statement accept error:", error);
    res.status(500).json({ error: "Failed to accept statement" });
  }
});

/**
 * POST /api/student/statement/log-download
 * Log a download event for the Cost-Sharing Statement.
 */
router.post("/statement/log-download", authenticateToken, async (req, res) => {
  try {
    const studentId = req.user.student_id;
    const { format = "PDF" } = req.body;

    await pool.query(
      `INSERT INTO public.cost_sharing_statement_audit (
         student_id,
         download_date,
         format,
         ip_address,
         device_info,
         downloaded_by_role
       ) VALUES ($1, NOW(), $2, $3, $4, 'STUDENT')`,
      [studentId, format, req.ip, req.headers["user-agent"] || "Unknown"],
    );

    // Also update the generated date on the student record
    await pool.query(
      `UPDATE public.students
       SET cost_sharing_statement_generated_date = NOW()
       WHERE student_id = $1`,
      [studentId],
    );

    res.json({
      success: true,
      message: "Download logged successfully",
    });
  } catch (error) {
    console.error("Statement audit error:", error);
    res.status(500).json({ error: "Failed to log statement download" });
  }
});

module.exports = router;
