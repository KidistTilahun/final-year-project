/**
 * Resolve cost-sharing amounts strictly from department-specific configuration.
 * semester_amounts.program_type and cost_shares.program must match the student's department.
 */

const FOOD_MONTHS_PER_YEAR = 10;
const MAX_ACADEMIC_YEAR_DAYS = 300;
const MAX_TUITION_PER_YEAR = 500_000;
const MAX_BOARDING_PER_YEAR = 200_000;
const MAX_FOOD_PER_MONTH = 20_000;
const MAX_ANNUAL_DEBT_ETB = 250_000;

const { safeBalance, roundMoney, SUSPICIOUS_BALANCE_ETB } = require('./money');

function clampCostField(value, max) {
  let n = Number(value || 0);
  if (!Number.isFinite(n) || n < 0) return 0;
  if (n > max) {
    if (n > max * 50 && n % 100 === 0) {
      n = n / 100;
    }
    n = Math.min(n, max);
  }
  return n;
}

function sanitizeCostConfig(config) {
  if (!config) return config;
  return {
    ...config,
    tuitionCostPerYear: clampCostField(config.tuitionCostPerYear, MAX_TUITION_PER_YEAR),
    boardingCostPerYear: clampCostField(config.boardingCostPerYear, MAX_BOARDING_PER_YEAR),
    foodCostPerMonth: clampCostField(config.foodCostPerMonth, MAX_FOOD_PER_MONTH),
    healthInsuranceFee: clampCostField(config.healthInsuranceFee, 50_000),
    otherFees: clampCostField(config.otherFees, 50_000),
  };
}

function normalizeDepartmentKey(value) {
  if (!value) return '';
  return String(value)
    .trim()
    .toLowerCase()
    .replace(/^dept\s+of\s+/g, '')
    .replace(/^department\s+of\s+/g, '')
    .replace(/\s+department$/g, '')
    .replace(/\s+dept$/g, '')
    .replace(/&/g, 'and')
    .replace(/[-\s]+/g, ' ')
    .trim();
}

function normalizeCampus(value) {
  const raw = String(value || '').trim();
  return raw || 'Main Campus';
}

function mapSemesterRow(row) {
  return sanitizeCostConfig({
    tuitionCostPerYear: Number(row.tuition_cost_per_year || 0),
    boardingCostPerYear: Number(row.boarding_cost_per_year || 0),
    foodCostPerMonth: Number(row.food_cost_per_month || 0),
    healthInsuranceFee: Number(row.health_insurance_fee || 0),
    otherFees: Number(row.other_fees || 0),
    academicYear: row.academic_year || null,
    campus: row.campus || null,
    department: row.program_type || null,
  });
}

function mapCostShareRow(row) {
  return sanitizeCostConfig({
    tuitionCostPerYear: Number(row.tuition_cost_per_year || 0),
    boardingCostPerYear: Number(row.boarding_cost_per_year || 0),
    foodCostPerMonth: Number(row.food_cost_per_month || 0),
    healthInsuranceFee: 0,
    otherFees: 0,
    academicYear: row.academic_year || null,
    campus: row.campus || null,
    department: row.program || null,
  });
}

/**
 * Find department cost config from preloaded rows (reconcile batch).
 */
function resolveDepartmentCostConfig({
  department,
  program,
  campus,
  academicYear,
  semesterAmountRows = [],
  costShareRows = [],
}) {
  const deptKey = normalizeDepartmentKey(department || program);
  const campusKey = normalizeCampus(campus).toLowerCase();
  const yearKey = String(academicYear || '').trim().toLowerCase();

  if (!deptKey) {
    return { config: null, source: null, reason: 'missing_department' };
  }
  if (!yearKey) {
    return { config: null, source: null, reason: 'missing_academic_year' };
  }

  const semesterMatch =
    semesterAmountRows.find(
      (row) =>
        String(row.academic_year || '').trim().toLowerCase() === yearKey
        && normalizeCampus(row.campus).toLowerCase() === campusKey
        && normalizeDepartmentKey(row.program_type) === deptKey
    )
    || semesterAmountRows.find(
      (row) =>
        String(row.academic_year || '').trim().toLowerCase() === yearKey
        && normalizeDepartmentKey(row.program_type) === deptKey
    );

  if (semesterMatch) {
    return {
      config: mapSemesterRow(semesterMatch),
      source: 'semester_amounts',
      department: deptKey,
    };
  }

  const costShareMatch =
    costShareRows.find(
      (row) =>
        String(row.academic_year || '').trim().toLowerCase() === yearKey
        && normalizeCampus(row.campus).toLowerCase() === campusKey
        && normalizeDepartmentKey(row.program) === deptKey
    )
    || costShareRows.find(
      (row) =>
        String(row.academic_year || '').trim().toLowerCase() === yearKey
        && normalizeDepartmentKey(row.program) === deptKey
    );

  if (costShareMatch) {
    return {
      config: mapCostShareRow(costShareMatch),
      source: 'cost_shares',
      department: deptKey,
    };
  }

  return { config: null, source: null, reason: 'no_department_config' };
}

/**
 * Load department cost config from DB for a single student context.
 */
async function fetchDepartmentCostConfig(pool, { department, campus, academicYear }) {
  const deptKey = normalizeDepartmentKey(department);
  const campusNorm = normalizeCampus(campus);
  const year = String(academicYear || '').trim();

  if (!deptKey || !year) {
    return { config: null, source: null, reason: 'missing_department_or_year' };
  }

  const hasSemesterTable = (
    await pool.query(`SELECT to_regclass('public.semester_amounts') AS table_name`)
  ).rows[0]?.table_name;

  if (hasSemesterTable) {
    const campusMatch = await pool.query(
      `SELECT academic_year, campus, program_type,
              tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month,
              health_insurance_fee, other_fees
       FROM public.semester_amounts
       WHERE LOWER(TRIM(academic_year::text)) = LOWER(TRIM($1::text))
         AND LOWER(TRIM(COALESCE(campus, 'Main Campus')::text)) = LOWER($2)
         AND LOWER(TRIM(program_type::text)) = $3
       ORDER BY effective_from DESC NULLS LAST, id DESC
       LIMIT 1`,
      [year, campusNorm, deptKey]
    );

    if (campusMatch.rows.length > 0) {
      return {
        config: mapSemesterRow(campusMatch.rows[0]),
        source: 'semester_amounts',
        department: deptKey,
      };
    }

    const deptMatch = await pool.query(
      `SELECT academic_year, campus, program_type,
              tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month,
              health_insurance_fee, other_fees
       FROM public.semester_amounts
       WHERE LOWER(TRIM(academic_year::text)) = LOWER(TRIM($1::text))
         AND LOWER(TRIM(program_type::text)) = $2
       ORDER BY effective_from DESC NULLS LAST, id DESC
       LIMIT 1`,
      [year, deptKey]
    );

    if (deptMatch.rows.length > 0) {
      return {
        config: mapSemesterRow(deptMatch.rows[0]),
        source: 'semester_amounts',
        department: deptKey,
      };
    }
  }

  const hasCostShares = (
    await pool.query(`SELECT to_regclass('public.cost_shares') AS table_name`)
  ).rows[0]?.table_name;

  if (hasCostShares) {
    const campusMatch = await pool.query(
      `SELECT program, academic_year, campus,
              tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month
       FROM public.cost_shares
       WHERE LOWER(TRIM(academic_year::text)) = LOWER(TRIM($1::text))
         AND LOWER(TRIM(COALESCE(campus, 'Main Campus')::text)) = LOWER($2)
         AND LOWER(TRIM(program::text)) = $3
       ORDER BY academic_year DESC
       LIMIT 1`,
      [year, campusNorm, deptKey]
    );

    if (campusMatch.rows.length > 0) {
      return {
        config: mapCostShareRow(campusMatch.rows[0]),
        source: 'cost_shares',
        department: deptKey,
      };
    }

    const deptMatch = await pool.query(
      `SELECT program, academic_year, campus,
              tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month
       FROM public.cost_shares
       WHERE LOWER(TRIM(academic_year::text)) = LOWER(TRIM($1::text))
         AND LOWER(TRIM(program::text)) = $2
       ORDER BY academic_year DESC
       LIMIT 1`,
      [year, deptKey]
    );

    if (deptMatch.rows.length > 0) {
      return {
        config: mapCostShareRow(deptMatch.rows[0]),
        source: 'cost_shares',
        department: deptKey,
      };
    }
  }

  return { config: null, source: null, reason: 'no_department_config' };
}

function normalizeTuitionSharePercent(value) {
  let pct = Number(value);
  if (!Number.isFinite(pct)) pct = 15;
  if (pct > 100 && pct <= 10000) pct = pct / 100;
  return Math.min(100, Math.max(0, pct));
}

function calculateAnnualStudentDebt(config, tuitionSharePercent, foodMonthsPerYear = FOOD_MONTHS_PER_YEAR) {
  const cfg = sanitizeCostConfig(config);
  const share = normalizeTuitionSharePercent(tuitionSharePercent);
  const months = Math.min(FOOD_MONTHS_PER_YEAR, Math.max(0, Number(foodMonthsPerYear) || FOOD_MONTHS_PER_YEAR));
  const tuitionDebt = (cfg.tuitionCostPerYear * share) / 100;
  const foodDebt = cfg.foodCostPerMonth * months;
  return Number(
    Math.min(
      MAX_ANNUAL_DEBT_ETB,
      tuitionDebt + cfg.boardingCostPerYear + foodDebt + cfg.healthInsuranceFee + cfg.otherFees
    ).toFixed(2)
  );
}

/**
 * Prorated withdrawal settlement capped to one academic year (prevents multi-million balances).
 */
function calculateProratedWithdrawalDebt(config, tuitionSharePercent, daysEnrolled) {
  const annual = calculateAnnualStudentDebt(config, tuitionSharePercent);
  const cappedDays = Math.min(Math.max(1, Number(daysEnrolled) || 1), MAX_ACADEMIC_YEAR_DAYS);
  const factor = cappedDays / MAX_ACADEMIC_YEAR_DAYS;
  return roundMoney(annual * factor);
}

/**
 * Repair corrupt debt_records using department cost-sharing config.
 * @param {object} pool DB pool
 * @param {number} studentId
 * @param {boolean} force If true, update even if not "suspiciously" corrupt.
 */
async function syncStudentDebtFromDepartmentConfig(pool, studentId, force = false) {
  const studentCols = await pool.query(
    `SELECT column_name FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'students'
       AND column_name IN ('campus', 'department')`
  );
  const colSet = new Set(studentCols.rows.map((r) => r.column_name));
  const campusExpr = colSet.has('campus') ? 's.campus' : "'Main Campus'::text";
  const deptExpr = colSet.has('department') ? 'COALESCE(c.program, s.department)' : 'c.program';

  const base = await pool.query(
    `SELECT s.student_id, ${campusExpr} AS campus, ${deptExpr} AS department,
            c.academic_year, c.tuition_share_percent
     FROM public.students s
     LEFT JOIN public.contracts c ON c.student_id = s.student_id AND (c.is_active = true OR c.is_active IS NULL)
     WHERE s.student_id = $1
     ORDER BY c.contract_id DESC NULLS LAST
     LIMIT 1`,
    [studentId]
  );

  if (base.rows.length === 0) {
    return { repaired: false, reason: 'student_not_found' };
  }

  const row = base.rows[0];
  const academicYear = await resolveAcademicYearForStudent(pool, studentId, row.academic_year);
  let resolved = await fetchDepartmentCostConfig(pool, {
    department: row.department,
    campus: row.campus,
    academicYear,
  });

  if (!resolved.config) {
    resolved = await fetchLatestDepartmentCostConfig(pool, {
      department: row.department,
      campus: row.campus,
    });
  }

  if (!resolved.config) {
    return { repaired: false, reason: 'no_department_config' };
  }

  const share = normalizeTuitionSharePercent(row.tuition_share_percent);
  const targetDebt = calculateAnnualStudentDebt(resolved.config, share);

  const debtRes = await pool.query(
    `SELECT debt_id, initial_amount, current_balance
     FROM public.debt_records
     WHERE student_id = $1
     ORDER BY debt_id DESC
     LIMIT 1`,
    [studentId]
  );

  if (debtRes.rows.length === 0) {
    return { repaired: false, reason: 'no_debt_record', targetDebt };
  }

  const debt = debtRes.rows[0];
  const currentBalance = safeBalance(debt.current_balance);
  const initialAmount = safeBalance(debt.initial_amount);

  const paidRes = await pool.query(
    `SELECT COALESCE(SUM(ph.amount), 0) AS paid
     FROM public.payment_history ph
     JOIN public.debt_records dr ON dr.debt_id = ph.debt_id
     WHERE dr.student_id = $1
       AND UPPER(COALESCE(ph.status, '')) IN ('APPROVED', 'SUCCESS')`,
    [studentId]
  );
  const paidTotal = safeBalance(paidRes.rows[0]?.paid);

  const needsRepair =
    force
    || currentBalance > SUSPICIOUS_BALANCE_ETB
    || initialAmount > SUSPICIOUS_BALANCE_ETB
    || currentBalance > targetDebt * 1.25 + 500
    || initialAmount > targetDebt * 1.25 + 500
    || Math.abs(currentBalance - (targetDebt - paidTotal)) > 1.0;

  if (!needsRepair) {
    return { repaired: false, currentBalance, targetDebt };
  }

  const newInitial = targetDebt;
  const newBalance = roundMoney(Math.max(0, targetDebt - paidTotal));

  await pool.query(
    `UPDATE public.debt_records
     SET initial_amount = $1,
         current_balance = $2,
         updated_at = NOW()
     WHERE debt_id = $3`,
    [newInitial, newBalance, debt.debt_id]
  ).catch(async () => {
    await pool.query(
      `UPDATE public.debt_records
       SET initial_amount = $1, current_balance = $2, last_updated = NOW()
       WHERE debt_id = $3`,
      [newInitial, newBalance, debt.debt_id]
    );
  });

  console.warn(
    `Repaired corrupt debt for student ${studentId}: balance ${currentBalance} → ${newBalance} (target ${targetDebt})`
  );

  return {
    repaired: true,
    previousBalance: currentBalance,
    currentBalance: newBalance,
    initialAmount: newInitial,
    targetDebt,
    paidTotal,
  };
}

function currentAcademicYearLabel() {
  const y = new Date().getFullYear();
  return `${y}/${y + 1}`;
}

/**
 * Resolve academic year from contract, latest debt row, or current year label.
 */
async function resolveAcademicYearForStudent(pool, studentId, contractYear) {
  const fromContract = String(contractYear || '').trim();
  if (fromContract) return fromContract;

  try {
    const debtRes = await pool.query(
      `SELECT academic_year
       FROM public.debt_records
       WHERE student_id = $1
         AND academic_year IS NOT NULL
         AND TRIM(academic_year::text) <> ''
       ORDER BY debt_id DESC
       LIMIT 1`,
      [studentId]
    );
    const fromDebt = String(debtRes.rows[0]?.academic_year || '').trim();
    if (fromDebt) return fromDebt;
  } catch {
    // debt_records may be a view without academic_year
  }

  return currentAcademicYearLabel();
}

/**
 * Latest department template when academic year on the student is unknown.
 */
async function fetchLatestDepartmentCostConfig(pool, { department, campus }) {
  const deptKey = normalizeDepartmentKey(department);
  const campusNorm = normalizeCampus(campus);
  if (!deptKey) {
    return { config: null, source: null, reason: 'missing_department' };
  }

  const hasSemesterTable = (
    await pool.query(`SELECT to_regclass('public.semester_amounts') AS table_name`)
  ).rows[0]?.table_name;

  if (hasSemesterTable) {
    const row = await pool.query(
      `SELECT academic_year, campus, program_type,
              tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month,
              health_insurance_fee, other_fees
       FROM public.semester_amounts
       WHERE LOWER(TRIM(program_type::text)) = $1
         AND LOWER(TRIM(COALESCE(campus, 'Main Campus')::text)) = LOWER($2)
       ORDER BY effective_from DESC NULLS LAST, id DESC
       LIMIT 1`,
      [deptKey, campusNorm]
    );
    if (row.rows.length > 0) {
      return { config: mapSemesterRow(row.rows[0]), source: 'semester_amounts' };
    }

    const deptOnly = await pool.query(
      `SELECT academic_year, campus, program_type,
              tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month,
              health_insurance_fee, other_fees
       FROM public.semester_amounts
       WHERE LOWER(TRIM(program_type::text)) = $1
       ORDER BY effective_from DESC NULLS LAST, id DESC
       LIMIT 1`,
      [deptKey]
    );
    if (deptOnly.rows.length > 0) {
      return { config: mapSemesterRow(deptOnly.rows[0]), source: 'semester_amounts' };
    }
  }

  const hasCostShares = (
    await pool.query(`SELECT to_regclass('public.cost_shares') AS table_name`)
  ).rows[0]?.table_name;

  if (hasCostShares) {
    const row = await pool.query(
      `SELECT program, academic_year, campus,
              tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month
       FROM public.cost_shares
       WHERE LOWER(TRIM(program::text)) = $1
       ORDER BY academic_year DESC NULLS LAST
       LIMIT 1`,
      [deptKey]
    );
    if (row.rows.length > 0) {
      return { config: mapCostShareRow(row.rows[0]), source: 'cost_shares' };
    }
  }

  return { config: null, source: null, reason: 'no_department_config' };
}

async function resolveWriteTable(pool, logicalName, rawMap = {}) {
  const raw = rawMap[logicalName];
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

function buildPayableLineItems(cfg, tuitionSharePercent) {
  const config = sanitizeCostConfig(cfg);
  const share = normalizeTuitionSharePercent(tuitionSharePercent);
  const tuitionShare = roundMoney((config.tuitionCostPerYear * share) / 100);
  const foodAnnual = roundMoney(config.foodCostPerMonth * FOOD_MONTHS_PER_YEAR);

  return [
    {
      id: 'tuition_share',
      label: `Tuition share (${share}%)`,
      amount: tuitionShare,
    },
    {
      id: 'boarding',
      label: 'Boarding',
      amount: roundMoney(config.boardingCostPerYear),
    },
    {
      id: 'food',
      label: `Food (${FOOD_MONTHS_PER_YEAR} months)`,
      amount: foodAnnual,
    },
    {
      id: 'health_insurance',
      label: 'Health insurance',
      amount: roundMoney(config.healthInsuranceFee),
    },
    {
      id: 'other_fees',
      label: 'Other fees',
      amount: roundMoney(config.otherFees),
    },
  ].filter((item) => item.amount > 0);
}

module.exports = {
  FOOD_MONTHS_PER_YEAR,
  MAX_ACADEMIC_YEAR_DAYS,
  normalizeCampus,
  normalizeDepartmentKey,
  normalizeTuitionSharePercent,
  resolveDepartmentCostConfig,
  fetchDepartmentCostConfig,
  fetchLatestDepartmentCostConfig,
  resolveAcademicYearForStudent,
  resolveWriteTable,
  calculateAnnualStudentDebt,
  calculateProratedWithdrawalDebt,
  syncStudentDebtFromDepartmentConfig,
  buildPayableLineItems,
};
