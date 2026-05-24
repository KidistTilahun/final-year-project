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
       WHERE LOWER(TRIM(academic_year)) = LOWER($1)
         AND LOWER(TRIM(COALESCE(campus, 'Main Campus'))) = LOWER($2)
         AND LOWER(TRIM(program_type)) = $3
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
       WHERE LOWER(TRIM(academic_year)) = LOWER($1)
         AND LOWER(TRIM(program_type)) = $2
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
       WHERE LOWER(TRIM(academic_year)) = LOWER($1)
         AND LOWER(TRIM(COALESCE(campus, 'Main Campus'))) = LOWER($2)
         AND LOWER(TRIM(program)) = $3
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
       WHERE LOWER(TRIM(academic_year)) = LOWER($1)
         AND LOWER(TRIM(program)) = $2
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

module.exports = {
  FOOD_MONTHS_PER_YEAR,
  normalizeCampus,
  normalizeDepartmentKey,
  resolveDepartmentCostConfig,
  fetchDepartmentCostConfig,
  calculateAnnualStudentDebt,
};
