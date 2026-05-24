/**
 * Resolve cost-sharing amounts strictly from department-specific configuration.
 * semester_amounts.program_type and cost_shares.program must match the student's department.
 */

const FOOD_MONTHS_PER_YEAR = 10;

function normalizeDepartmentKey(value) {
  return String(value || '').trim().toLowerCase();
}

function normalizeCampus(value) {
  const raw = String(value || '').trim();
  return raw || 'Main Campus';
}

function mapSemesterRow(row) {
  return {
    tuitionCostPerYear: Number(row.tuition_cost_per_year || 0),
    boardingCostPerYear: Number(row.boarding_cost_per_year || 0),
    foodCostPerMonth: Number(row.food_cost_per_month || 0),
    healthInsuranceFee: Number(row.health_insurance_fee || 0),
    otherFees: Number(row.other_fees || 0),
    academicYear: row.academic_year || null,
    campus: row.campus || null,
    department: row.program_type || null,
  };
}

function mapCostShareRow(row) {
  return {
    tuitionCostPerYear: Number(row.tuition_cost_per_year || 0),
    boardingCostPerYear: Number(row.boarding_cost_per_year || 0),
    foodCostPerMonth: Number(row.food_cost_per_month || 0),
    healthInsuranceFee: 0,
    otherFees: 0,
    academicYear: row.academic_year || null,
    campus: row.campus || null,
    department: row.program || null,
  };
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

function calculateAnnualStudentDebt(config, tuitionSharePercent, foodMonthsPerYear = FOOD_MONTHS_PER_YEAR) {
  const tuitionDebt = (config.tuitionCostPerYear * Number(tuitionSharePercent || 15)) / 100;
  const foodDebt = config.foodCostPerMonth * foodMonthsPerYear;
  return Number(
    (
      tuitionDebt
      + config.boardingCostPerYear
      + foodDebt
      + config.healthInsuranceFee
      + config.otherFees
    ).toFixed(2)
  );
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

module.exports = {
  FOOD_MONTHS_PER_YEAR,
  normalizeCampus,
  normalizeDepartmentKey,
  resolveDepartmentCostConfig,
  fetchDepartmentCostConfig,
  fetchLatestDepartmentCostConfig,
  resolveAcademicYearForStudent,
  resolveWriteTable,
  calculateAnnualStudentDebt,
};
