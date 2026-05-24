const pool = require('../config/db');
const { sendPaymentNotification, sendRoleNotification } = require('../utils/notifications');
const firebaseAdmin = require('../config/firebaseAdmin');
const { verifyBearerIdentity } = require('../utils/firebaseIdentity');
const { hasColumn, getColumns } = require('../utils/schemaCache');
const { auditLog } = require('../utils/auditLog');
const { validateMoneyInput, safeBalance } = require('../utils/money');

function resolveStatusMode(sampleStatus) {
  const value = String(sampleStatus || '').trim();
  if (!value) {
    return {
      pending: 'PENDING',
    };
  }

  return value === value.toLowerCase()
    ? { pending: 'pending' }
    : { pending: 'PENDING' };
}

async function resolveStudentFromRequest(req) {
  const identity = await verifyBearerIdentity(req);
  const firebaseUid = identity.uid;
  const email = identity.email;

  if (!firebaseUid && !email) {
    return null;
  }

  const userResult = await pool.query(
    `SELECT
       s.student_id,
       s.user_id
     FROM public.users u
     JOIN public.students s ON s.user_id = u.user_id
     WHERE ($1::text IS NOT NULL AND u.firebase_uid = $1)
        OR ($2::text IS NOT NULL AND LOWER(TRIM(u.email)) = LOWER(TRIM($2)))
     ORDER BY CASE WHEN $1::text IS NOT NULL AND u.firebase_uid = $1 THEN 0 ELSE 1 END
     LIMIT 1`,
    [firebaseUid, email]
  );

  if (userResult.rows.length > 0) {
    return {
      studentId: Number(userResult.rows[0].student_id),
      userId: Number(userResult.rows[0].user_id),
    };
  }

  const studentEmailColumn = await hasColumn('students', 'email');

  if (email && studentEmailColumn) {
    const fallbackStudent = await pool.query(
      `SELECT student_id, user_id
       FROM public.students
       WHERE LOWER(TRIM(email)) = LOWER(TRIM($1))
       ORDER BY student_id DESC
       LIMIT 1`,
      [email]
    );

    if (fallbackStudent.rows.length > 0) {

  if (email) {
    const existingUserByEmail = await pool.query(
      `SELECT user_id, firebase_uid, full_name
       FROM public.users
       WHERE LOWER(TRIM(email)) = LOWER(TRIM($1))
       LIMIT 1`,
      [email]
    );

    if (existingUserByEmail.rows.length > 0) {
      const userRow = existingUserByEmail.rows[0];
      const repairedFirebaseUid = firebaseUid || userRow.firebase_uid || `local-${Date.now()}`;

      const repairedStudent = await pool.query(
        `SELECT student_id, user_id
         FROM public.students
         WHERE user_id = $1
         LIMIT 1`,
        [userRow.user_id]
      );

      if (repairedStudent.rows.length > 0) {
        return {
          studentId: Number(repairedStudent.rows[0].student_id),
          userId: Number(userRow.user_id),
        };
      }

      if (studentEmailColumn) {
        const studentByEmail = await pool.query(
          `SELECT student_id, user_id
           FROM public.students
           WHERE LOWER(TRIM(email)) = LOWER(TRIM($1))
           ORDER BY student_id DESC
           LIMIT 1`,
          [email]
        );

        if (studentByEmail.rows.length > 0) {
          const studentRow = studentByEmail.rows[0];
          await pool.query(
            `UPDATE public.users
             SET firebase_uid = COALESCE($1, firebase_uid)
             WHERE user_id = $2`,
            [repairedFirebaseUid, userRow.user_id]
          );

          if (!studentRow.user_id) {
            await pool.query(
              `UPDATE public.students
               SET user_id = $1
               WHERE student_id = $2`,
              [userRow.user_id, studentRow.student_id]
            );
          }

          return {
            studentId: Number(studentRow.student_id),
            userId: Number(userRow.user_id),
          };
        }
      }
    }
  }
      return {
        studentId: Number(fallbackStudent.rows[0].student_id),
        userId: Number(fallbackStudent.rows[0].user_id),
      };
    }
  }

  // Last-resort self-healing: if the student row exists by email but the user link is stale or missing,
  // reconcile public.users and public.students so valid Firebase logins can submit payments.
  if (email && studentEmailColumn) {
    const candidateStudent = await pool.query(
      `SELECT student_id, user_id
       FROM public.students
       WHERE LOWER(TRIM(email)) = LOWER(TRIM($1))
       ORDER BY student_id DESC
       LIMIT 1`,
      [email]
    );

    if (candidateStudent.rows.length > 0) {
      const studentRow = candidateStudent.rows[0];
      let userId = Number(studentRow.user_id || 0);

      if (!userId) {
        const fullName = email.split('@')[0].replace(/[._-]+/g, ' ').trim() || email;
        const upsertUser = await pool.query(
          `INSERT INTO public.users (firebase_uid, email, full_name, role, created_at)
           VALUES ($1, $2, $3, 'STUDENT', NOW())
           ON CONFLICT (email) DO UPDATE
           SET firebase_uid = COALESCE(EXCLUDED.firebase_uid, public.users.firebase_uid),
               full_name = COALESCE(NULLIF(EXCLUDED.full_name, ''), public.users.full_name)
           RETURNING user_id`,
          [firebaseUid || `local-${Date.now()}`, email, fullName]
        );

        userId = Number(upsertUser.rows[0].user_id);

        await pool.query(
          `UPDATE public.students
           SET user_id = $1
           WHERE student_id = $2`,
          [userId, studentRow.student_id]
        );
      } else if (firebaseUid) {
        await pool.query(
          `UPDATE public.users
           SET firebase_uid = COALESCE($1, firebase_uid)
           WHERE user_id = $2`,
          [firebaseUid, userId]
        );
      }

      return {
        studentId: Number(studentRow.student_id),
        userId,
      };
    }
  }

  return null;
}

const paymentHistoryHasStudentId = () => hasColumn('payment_history', 'student_id');

// UC-03: Record new payment
exports.recordPayment = async (req, res) => {
  let client;
  try {
    const { amount, paymentMethod, transactionRef, notes, bankName, proofUrl } = req.body;
    const verifiedBy = null;

    if (!amount || !paymentMethod) {
      return res.status(400).json({
        error: 'Amount and payment method are required',
        code: 'MISSING_FIELDS',
      });
    }

    const validMethods = ['CHAPA', 'RECEIPT', 'BANK_TRANSFER'];
    if (!validMethods.includes(paymentMethod)) {
      return res.status(400).json({
        error: 'Invalid payment method',
        code: 'INVALID_METHOD',
      });
    }

    const amountCheck = validateMoneyInput(amount, { fieldName: 'Amount' });
    if (!amountCheck.ok) {
      return res.status(400).json({
        error: amountCheck.error,
        code: 'INVALID_AMOUNT',
      });
    }
    const normalizedAmount = amountCheck.value;

    const resolvedStudent = await resolveStudentFromRequest(req);
    if (!resolvedStudent) {
      return res.status(401).json({
        error: 'Unable to resolve logged-in student',
        code: 'UNAUTHORIZED',
      });
    }

    client = await pool.connect();
    await client.query('BEGIN');

    // schemaCache: no DB round-trip after first call
    const debtColumns = await getColumns('debt_records', ['debt_id', 'student_id', 'academic_year', 'current_balance']);

    const hasAcademicYear = debtColumns.has('academic_year');
    const hasCurrentBalance = debtColumns.has('current_balance');
    const debtResult = await client.query(
      `SELECT debt_id${hasCurrentBalance ? ', current_balance' : ''}
       FROM public.debt_records
       WHERE student_id = $1
       ORDER BY ${hasAcademicYear ? "SPLIT_PART(academic_year::text, '/', 1) DESC NULLS LAST," : ''} debt_id DESC
       LIMIT 1
       FOR UPDATE`,
      [resolvedStudent.studentId]
    );

    if (debtResult.rows.length === 0) {
      await client.query('ROLLBACK');
      return res.status(404).json({
        error: 'No debt record found for this student',
        code: 'DEBT_NOT_FOUND',
      });
    }

    const debtId = Number(debtResult.rows[0].debt_id);

    if (hasCurrentBalance) {
      const outstanding = safeBalance(debtResult.rows[0].current_balance);
      if (normalizedAmount > outstanding + 0.01) {
        await client.query('ROLLBACK');
        return res.status(400).json({
          error: `Payment amount (${normalizedAmount.toFixed(2)} ETB) exceeds outstanding balance (${outstanding.toFixed(2)} ETB)`,
          code: 'AMOUNT_EXCEEDS_BALANCE',
          outstandingBalance: outstanding,
        });
      }
    }

    const latestStatusResult = await client.query(
      `SELECT status
       FROM public.payment_history
       WHERE debt_id = $1
         AND status IS NOT NULL
       ORDER BY payment_id DESC
       LIMIT 1`,
      [debtId]
    );
    const statusMode = resolveStatusMode(latestStatusResult.rows[0]?.status);

    const hasStudentId = await paymentHistoryHasStudentId();
    const paymentCols = await getColumns('payment_history', ['proof_url']);
    const hasProofUrl = paymentCols.has('proof_url');

    let proof_url = null;
    if (proofUrl) {
      const raw = String(proofUrl).trim();
      const allowed =
        raw.startsWith('http://')
        || raw.startsWith('https://')
        || raw.startsWith('data:image/');
      if (!allowed) {
        await client.query('ROLLBACK');
        return res.status(400).json({
          error: 'Invalid proof format. Upload an image or provide a valid URL.',
          code: 'INVALID_PROOF',
        });
      }
      if (raw.length > 600_000) {
        await client.query('ROLLBACK');
        return res.status(400).json({
          error: 'Proof image is too large (max ~400KB)',
          code: 'PROOF_TOO_LARGE',
        });
      }
      proof_url = raw;
    }

    const noteLines = [];
    if (bankName) noteLines.push(`Bank: ${String(bankName).trim()}`);
    if (notes) noteLines.push(String(notes).trim());
    const combinedNotes = noteLines.length > 0 ? noteLines.join('\n') : null;

    const pendingCheck = hasStudentId
      ? await client.query(
          `SELECT payment_id
           FROM public.payment_history
           WHERE student_id = $1
             AND UPPER(COALESCE(status, '')) = 'PENDING'
           LIMIT 1`,
          [resolvedStudent.studentId]
        )
      : await client.query(
          `SELECT ph.payment_id
           FROM public.payment_history ph
           JOIN public.debt_records dr ON dr.debt_id = ph.debt_id
           WHERE dr.student_id = $1
             AND UPPER(COALESCE(ph.status, '')) = 'PENDING'
           LIMIT 1`,
          [resolvedStudent.studentId]
        );

    if (pendingCheck.rows.length > 0) {
      await client.query('ROLLBACK');
      return res.status(409).json({
        error: 'You already have a pending payment under review',
        code: 'PENDING_PAYMENT_EXISTS',
      });
    }

    const insertColumns = ['debt_id', 'amount', 'payment_method', 'transaction_ref', 'status', 'verified_by', 'notes'];
    const insertValues = [
      debtId,
      normalizedAmount,
      paymentMethod,
      transactionRef || null,
      statusMode.pending,
      verifiedBy,
      combinedNotes,
    ];

    if (hasStudentId) {
      insertColumns.splice(1, 0, 'student_id');
      insertValues.splice(1, 0, resolvedStudent.studentId);
    }
    if (hasProofUrl) {
      insertColumns.push('proof_url');
      insertValues.push(proof_url);
    }

    const placeholders = insertValues.map((_, idx) => `$${idx + 1}`).join(', ');
    const result = await client.query(
      `INSERT INTO public.payment_history (${insertColumns.join(', ')})
       VALUES (${placeholders})
       RETURNING *`,
      insertValues
    );
    const createdPayment = result.rows[0];

    const studentUserResult = await client.query(
      `SELECT u.user_id
       FROM public.debt_records dr
       JOIN public.students s ON dr.student_id = s.student_id
       JOIN public.users u ON s.user_id = u.user_id
       WHERE dr.debt_id = $1
       LIMIT 1`,
      [debtId]
    );

    const financeUsersResult = await client.query(
      `SELECT user_id
       FROM public.users
       WHERE role = 'FINANCE_OFFICER'`
    );

    await client.query('COMMIT');

    const studentUserId = studentUserResult.rows[0]?.user_id;

    if (studentUserId) {
      await sendPaymentNotification(
        studentUserId,
        'Payment Submitted',
        `Your payment of ETB ${normalizedAmount} is pending finance verification.`,
        {
          type: 'PAYMENT_SUBMITTED',
          paymentId: String(createdPayment.payment_id),
          debtId: String(debtId),
          status: statusMode.pending,
        }
      );
    }

    // Notify Finance and Admin
    await sendRoleNotification(
      ['finance', 'admin'],
      'New Payment Needs Review',
      `A ${paymentMethod} payment of ETB ${normalizedAmount} was submitted and is pending verification.`,
      {
        type: 'PAYMENT_PENDING_VERIFICATION',
        paymentId: String(createdPayment.payment_id),
        debtId: String(debtId),
        status: statusMode.pending,
      }
    );

    await auditLog(
      req,
      'payment.record',
      { type: 'payment', id: createdPayment.payment_id },
      null,
      {
        paymentId: createdPayment.payment_id,
        amount: normalizedAmount,
        method: paymentMethod,
        status: statusMode.pending,
      },
      { studentId: resolvedStudent.studentId }
    );

    res.status(201).json({
      success: true,
      message: 'Payment recorded successfully',
      payment: createdPayment,
    });
  } catch (error) {
    if (error.statusCode) {
      return res.status(error.statusCode).json({
        error: error.message,
        code: error.statusCode === 400 ? 'SPOOF_HEADERS_REJECTED' : 'UNAUTHORIZED',
      });
    }

    if (client) {
      await client.query('ROLLBACK');
    }
    console.error('Payment recording error:', {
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
      error: 'Failed to record payment',
      code: 'SERVER_ERROR',
    });
  } finally {
    if (client) {
      client.release();
    }
  }
};

exports.getStudentPayments = async (req, res) => {
  try {
    const resolvedStudent = await resolveStudentFromRequest(req);
    if (!resolvedStudent) {
      return res.status(401).json({
        error: 'Unable to resolve logged-in student',
        code: 'UNAUTHORIZED',
      });
    }

    const hasStudentId = await paymentHistoryHasStudentId();
    const result = hasStudentId
      ? await pool.query(
          `SELECT
             payment_id,
             amount,
             status,
             payment_method,
             transaction_ref,
             notes,
             submitted_at,
             payment_date,
             reviewed_at
           FROM public.payment_history
           WHERE student_id = $1
           ORDER BY COALESCE(submitted_at, payment_date) DESC NULLS LAST, payment_id DESC`,
          [resolvedStudent.studentId]
        )
      : await pool.query(
          `SELECT
             ph.payment_id,
             ph.amount,
             ph.status,
             ph.payment_method,
             ph.transaction_ref,
             ph.notes,
             ph.submitted_at,
             ph.payment_date,
             ph.reviewed_at
           FROM public.payment_history ph
           JOIN public.debt_records dr ON dr.debt_id = ph.debt_id
           WHERE dr.student_id = $1
           ORDER BY COALESCE(ph.submitted_at, ph.payment_date) DESC NULLS LAST, ph.payment_id DESC`,
          [resolvedStudent.studentId]
        );

    const hasPending = result.rows.some((row) => String(row.status || '').toUpperCase() === 'PENDING');
    res.json({
      success: true,
      payments: result.rows,
      hasPending,
    });
  } catch (error) {
    if (error.statusCode) {
      return res.status(error.statusCode).json({
        error: error.message,
        code: error.statusCode === 400 ? 'SPOOF_HEADERS_REJECTED' : 'UNAUTHORIZED',
      });
    }

    console.error('Fetch student payments error:', error);
    res.status(500).json({
      error: 'Failed to load payment history',
      code: 'SERVER_ERROR',
    });
  }
};