const express = require('express');
const pool = require('../config/db');
const { authenticateRequest, requireRoles } = require('../middleware/auth');
const { CACHE_KEYS, cacheGet, cacheSet, cacheDel } = require('../utils/cache');
const { validateMoneyInput, MAX_MONEY_ETB } = require('../utils/money');

const router = express.Router();

// Supabase exposes "semester_amounts" as a view; the real backing table is
// "_semester_amounts_data". We detect which one to use at startup.
// For reads we always use the view (it works fine); for writes we use the
// raw table when the view is detected.
let _writeTable = null;   // resolved once, then cached
let _schemaPromise = null; // schema introspection cached for process lifetime

async function resolveWriteTable() {
  if (_writeTable) return _writeTable;

  try {
    // 1. Try hu_semester_amounts first (Master Schema foundation)
    const huCheck = await pool.query(
      `SELECT 1 FROM pg_class c
       JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname = 'hu_semester_amounts' AND c.relkind = 'r'`
    );
    if (huCheck.rows.length > 0) {
      _writeTable = 'hu_semester_amounts';
      return _writeTable;
    }

    // 2. Try _semester_amounts_data (Legacy Supabase backing table)
    const legacyCheck = await pool.query(
      `SELECT 1 FROM pg_class c
       JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname = '_semester_amounts_data' AND c.relkind = 'r'`
    );
    if (legacyCheck.rows.length > 0) {
      _writeTable = '_semester_amounts_data';
      return _writeTable;
    }

    // 3. Last resort: check if semester_amounts itself is a table or view
    const baseCheck = await pool.query(`
      SELECT relkind FROM pg_class
      JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
      WHERE pg_namespace.nspname = 'public'
        AND pg_class.relname = 'semester_amounts'
    `);

    const relkind = baseCheck.rows[0]?.relkind;
    // 'v' = view, 'r' = ordinary table
    _writeTable = relkind === 'v' ? '_semester_amounts_data' : 'semester_amounts';
    return _writeTable;
  } catch (err) {
    console.error('Table resolution failed in Semester Amounts:', err.message);
    return 'semester_amounts';
  }
}



async function getSchema() {
  if (!_schemaPromise) {
    _schemaPromise = pool
      .query(
        `SELECT column_name, data_type
         FROM information_schema.columns
         WHERE table_schema = 'public'
           AND table_name = 'semester_amounts'`
      )
      .then((result) => {
        const columns = new Set(result.rows.map((r) => r.column_name));
        const ayRow = result.rows.find((r) => r.column_name === 'academic_year');
        const academicYearIsInt = ayRow
          ? ['integer', 'smallint', 'bigint'].includes(ayRow.data_type)
          : false;

        return {
          columns,
          academicYearIsInt,
          idColumn: columns.has('id') ? 'id' : columns.has('amount_id') ? 'amount_id' : null,
          programTypeColumn: columns.has('program_type')
            ? 'program_type'
            : columns.has('program')
            ? 'program'
            : null,
          hasStudentId:          columns.has('student_id'),
          hasSemester:           columns.has('semester'),
          hasTuitionSharePercent: columns.has('tuition_share_percent'),
          hasTuitionPerSemester: columns.has('tuition_cost_per_semester'),
          hasBoardingPerSemester: columns.has('boarding_cost_per_semester'),
          hasFoodPerSemester:    columns.has('food_cost_per_semester'),
          hasEffectiveFrom:      columns.has('effective_from'),
          hasCreatedAt:          columns.has('created_at'),
          hasUpdatedAt:          columns.has('updated_at'),
          hasHealthInsuranceFee: columns.has('health_insurance_fee'),
          hasOtherFees:          columns.has('other_fees'),
          hasDeletedAt:          columns.has('deleted_at'),
        };
      })
      .catch((err) => {
        _schemaPromise = null;
        throw err;
      });
  }
  return _schemaPromise;
}

/**
 * Convert "2026/2027" → 2026 when the DB column is INTEGER,
 * otherwise return the trimmed string as-is.
 */
function normalizeAcademicYear(value, isInt) {
  const str = String(value || '').trim();
  if (!isInt) return str;
  const year = parseInt(str.split('/')[0], 10);
  if (Number.isNaN(year)) {
    throw new Error(
      `Invalid academic_year value: "${value}". Expected a year like "2026" or "2026/2027".`
    );
  }
  return year;
}

/** Department templates use student_id IS NULL on Supabase legacy schema. */
function departmentTemplateWhere(schema) {
  const parts = [];
  if (schema.hasDeletedAt) parts.push('deleted_at IS NULL');
  if (schema.hasStudentId) parts.push('student_id IS NULL');
  return parts.length ? `WHERE ${parts.join(' AND ')}` : '';
}

/**
 * Supabase _semester_amounts_data mixes per-student rows with department templates.
 * Fill legacy NOT NULL per-semester columns from yearly/monthly admin inputs.
 */
function appendLegacySemesterColumns(schema, cols, vals, fees) {
  const { tuitionCost, boardingCost, foodCost } = fees;
  if (schema.hasStudentId) {
    cols.push('student_id');
    vals.push(null);
  }
  if (schema.hasSemester) {
    cols.push('semester');
    vals.push(null);
  }
  if (schema.hasTuitionPerSemester) {
    cols.push('tuition_cost_per_semester');
    vals.push(tuitionCost / 2);
  }
  if (schema.hasBoardingPerSemester) {
    cols.push('boarding_cost_per_semester');
    vals.push(boardingCost / 2);
  }
  if (schema.hasFoodPerSemester) {
    cols.push('food_cost_per_semester');
    vals.push(foodCost * 4);
  }
}

router.use(authenticateRequest);

// ── GET / ─────────────────────────────────────────────────────────────────────
router.get('/', requireRoles(['admin', 'finance', 'department_head']), async (req, res) => {
  try {
    const cached = await cacheGet(CACHE_KEYS.semesterAmountsAll);
    if (cached) return res.json(cached);

    const schema = await getSchema();
    const idExpr          = schema.idColumn          ? schema.idColumn          : 'NULL::integer';
    const programTypeExpr = schema.programTypeColumn ? schema.programTypeColumn : "'Unknown'::text";
    const effectiveFromExpr = schema.hasEffectiveFrom ? 'effective_from'        : 'NULL::date';
    const createdAtExpr   = schema.hasCreatedAt      ? 'created_at'             : 'NULL::timestamp';
    const updatedAtExpr   = schema.hasUpdatedAt      ? 'updated_at'             : 'NULL::timestamp';
    const healthExpr      = schema.hasHealthInsuranceFee
      ? 'health_insurance_fee'
      : '0.00::numeric AS health_insurance_fee';
    const otherFeesExpr   = schema.hasOtherFees
      ? 'other_fees'
      : '0.00::numeric AS other_fees';

    // Always read from the view — it works fine for SELECTs
    const result = await pool.query(
      `SELECT
         ${idExpr} AS id,
         academic_year,
         campus,
         ${programTypeExpr} AS program_type,
         tuition_cost_per_year,
         boarding_cost_per_year,
         food_cost_per_month,
         ${healthExpr},
         ${otherFeesExpr},
         ${effectiveFromExpr} AS effective_from,
         ${createdAtExpr} AS created_at,
         ${updatedAtExpr} AS updated_at
       FROM public.semester_amounts
       ${departmentTemplateWhere(schema)}
       ORDER BY academic_year DESC, campus ASC, program_type ASC`
    );

    const payload = { success: true, amounts: result.rows };
    await cacheSet(CACHE_KEYS.semesterAmountsAll, payload, 120);
    return res.json(payload);
  } catch (error) {
    console.error('Semester amounts fetch error:', error);
    return res.status(500).json({ error: 'Failed to load semester amounts' });
  }
});

// ── POST / ────────────────────────────────────────────────────────────────────
router.post('/', requireRoles(['admin', 'finance']), async (req, res) => {
  try {
    const {
      academic_year,
      campus,
      program_type,
      tuition_cost_per_year,
      boarding_cost_per_year,
      food_cost_per_month,
      health_insurance_fee = 0,
      other_fees = 0,
      effective_from,
    } = req.body || {};

    if (!academic_year || !campus || !program_type || !effective_from) {
      return res.status(400).json({
        error: 'academic_year, campus, program_type, and effective_from are required',
      });
    }

    const tuitionCost  = Number(tuition_cost_per_year);
    const boardingCost = Number(boarding_cost_per_year);
    const foodCost     = Number(food_cost_per_month);
    const healthFee    = Number(health_insurance_fee);
    const otherFee     = Number(other_fees);

    if ([tuitionCost, boardingCost, foodCost, healthFee, otherFee].some(
      (v) => Number.isNaN(v) || v < 0 || v > MAX_MONEY_ETB
    )) {
      return res.status(400).json({
        error: `All fee values must be valid non-negative numbers not exceeding ${MAX_MONEY_ETB.toLocaleString('en-ET')} ETB`,
      });
    }

    const [schema, writeTable] = await Promise.all([getSchema(), resolveWriteTable()]);

    if (!schema.programTypeColumn) {
      return res.status(500).json({ error: 'semester_amounts table is missing program_type column' });
    }

    let normalizedYear;
    try {
      normalizedYear = normalizeAcademicYear(academic_year, schema.academicYearIsInt);
    } catch (e) {
      return res.status(400).json({ error: e.message });
    }

    const cols = [
      'academic_year', 'campus', schema.programTypeColumn,
      'tuition_cost_per_year', 'boarding_cost_per_year', 'food_cost_per_month',
    ];
    const vals = [
      normalizedYear, String(campus).trim(), String(program_type).trim(),
      tuitionCost, boardingCost, foodCost,
    ];

    if (schema.hasHealthInsuranceFee) { cols.push('health_insurance_fee'); vals.push(healthFee); }
    if (schema.hasOtherFees)          { cols.push('other_fees');           vals.push(otherFee); }
    if (schema.hasEffectiveFrom)      { cols.push('effective_from');       vals.push(effective_from); }
    appendLegacySemesterColumns(schema, cols, vals, { tuitionCost, boardingCost, foodCost });
    if (schema.hasCreatedAt)          { cols.push('created_at');           vals.push(new Date()); }
    if (schema.hasUpdatedAt)          { cols.push('updated_at');           vals.push(new Date()); }

    const placeholders = vals.map((_, i) => `$${i + 1}`).join(', ');

    const idExpr          = schema.idColumn          ? schema.idColumn          : 'NULL::integer';
    const programTypeExpr = schema.programTypeColumn;
    const effectiveFromExpr = schema.hasEffectiveFrom ? 'effective_from'        : 'NULL::date';
    const createdAtExpr   = schema.hasCreatedAt      ? 'created_at'             : 'NULL::timestamp';
    const updatedAtExpr   = schema.hasUpdatedAt      ? 'updated_at'             : 'NULL::timestamp';
    const healthExpr      = schema.hasHealthInsuranceFee
      ? 'health_insurance_fee'
      : '0.00::numeric AS health_insurance_fee';
    const otherFeesExpr   = schema.hasOtherFees ? 'other_fees' : '0.00::numeric AS other_fees';

    const result = await pool.query(
      `WITH inserted AS (
         INSERT INTO public.${writeTable} (${cols.join(', ')})
         VALUES (${placeholders})
         RETURNING *
       )
       SELECT
         ${idExpr} AS id,
         academic_year,
         campus,
         ${programTypeExpr} AS program_type,
         tuition_cost_per_year,
         boarding_cost_per_year,
         food_cost_per_month,
         ${healthExpr},
         ${otherFeesExpr},
         ${effectiveFromExpr} AS effective_from,
         ${createdAtExpr} AS created_at,
         ${updatedAtExpr} AS updated_at
       FROM inserted`,
      vals
    );

    await cacheDel(CACHE_KEYS.semesterAmountsAll);
    return res.status(201).json({ success: true, amount: result.rows[0] });
  } catch (error) {
    console.error('Semester amount creation error:', error);
    if (error?.code === '23505') {
      return res.status(409).json({
        error: 'Configuration already exists for this academic year, campus, and program type',
      });
    }
    return res.status(500).json({
      error: error?.message || 'Failed to create semester amount',
      code: error?.code || null,
    });
  }
});

// ── PUT /:id ──────────────────────────────────────────────────────────────────
router.put('/:id', requireRoles(['admin', 'finance']), async (req, res) => {
  try {
    const id = String(req.params.id || '').trim();
    if (!id) return res.status(400).json({ error: 'Invalid semester amount id' });

    const {
      academic_year,
      campus,
      program_type,
      tuition_cost_per_year,
      boarding_cost_per_year,
      food_cost_per_month,
      health_insurance_fee = 0,
      other_fees = 0,
      effective_from,
    } = req.body || {};

    if (!academic_year || !campus || !program_type || !effective_from) {
      return res.status(400).json({
        error: 'academic_year, campus, program_type, and effective_from are required',
      });
    }

    const tuitionCost  = Number(tuition_cost_per_year);
    const boardingCost = Number(boarding_cost_per_year);
    const foodCost     = Number(food_cost_per_month);
    const healthFee    = Number(health_insurance_fee);
    const otherFee     = Number(other_fees);

    if ([tuitionCost, boardingCost, foodCost, healthFee, otherFee].some(
      (v) => Number.isNaN(v) || v < 0 || v > MAX_MONEY_ETB
    )) {
      return res.status(400).json({
        error: `All fee values must be valid non-negative numbers not exceeding ${MAX_MONEY_ETB.toLocaleString('en-ET')} ETB`,
      });
    }

    const [schema, writeTable] = await Promise.all([getSchema(), resolveWriteTable()]);

    if (!schema.idColumn || !schema.programTypeColumn) {
      return res.status(500).json({ error: 'semester_amounts table is missing id or program_type column' });
    }

    let normalizedYear;
    try {
      normalizedYear = normalizeAcademicYear(academic_year, schema.academicYearIsInt);
    } catch (e) {
      return res.status(400).json({ error: e.message });
    }

    const setClauses = [
      'academic_year = $1', 'campus = $2', `${schema.programTypeColumn} = $3`,
      'tuition_cost_per_year = $4', 'boarding_cost_per_year = $5', 'food_cost_per_month = $6',
    ];
    const vals = [
      normalizedYear, String(campus).trim(), String(program_type).trim(),
      tuitionCost, boardingCost, foodCost,
    ];

    if (schema.hasHealthInsuranceFee) { setClauses.push(`health_insurance_fee = $${vals.length + 1}`); vals.push(healthFee); }
    if (schema.hasOtherFees)          { setClauses.push(`other_fees = $${vals.length + 1}`);           vals.push(otherFee); }
    if (schema.hasEffectiveFrom)      { setClauses.push(`effective_from = $${vals.length + 1}`);       vals.push(effective_from); }
    if (schema.hasTuitionPerSemester) {
      setClauses.push(`tuition_cost_per_semester = $${vals.length + 1}`);
      vals.push(tuitionCost / 2);
    }
    if (schema.hasBoardingPerSemester) {
      setClauses.push(`boarding_cost_per_semester = $${vals.length + 1}`);
      vals.push(boardingCost / 2);
    }
    if (schema.hasFoodPerSemester) {
      setClauses.push(`food_cost_per_semester = $${vals.length + 1}`);
      vals.push(foodCost * 4);
    }
    if (schema.hasUpdatedAt)          { setClauses.push('updated_at = NOW()'); }

    vals.push(id);

    const templateFilter = schema.hasStudentId ? ' AND student_id IS NULL' : '';
    const idExpr          = schema.idColumn;
    const programTypeExpr = schema.programTypeColumn;
    const effectiveFromExpr = schema.hasEffectiveFrom ? 'effective_from'  : 'NULL::date';
    const createdAtExpr   = schema.hasCreatedAt      ? 'created_at'       : 'NULL::timestamp';
    const updatedAtExpr   = schema.hasUpdatedAt      ? 'updated_at'       : 'NULL::timestamp';
    const healthExpr      = schema.hasHealthInsuranceFee
      ? 'health_insurance_fee'
      : '0.00::numeric AS health_insurance_fee';
    const otherFeesExpr   = schema.hasOtherFees ? 'other_fees' : '0.00::numeric AS other_fees';

    const result = await pool.query(
      `WITH updated AS (
         UPDATE public.${writeTable}
         SET ${setClauses.join(', ')}
         WHERE ${schema.idColumn}::text = $${vals.length}${templateFilter}
         RETURNING *
       )
       SELECT
         ${idExpr} AS id,
         academic_year,
         campus,
         ${programTypeExpr} AS program_type,
         tuition_cost_per_year,
         boarding_cost_per_year,
         food_cost_per_month,
         ${healthExpr},
         ${otherFeesExpr},
         ${effectiveFromExpr} AS effective_from,
         ${createdAtExpr} AS created_at,
         ${updatedAtExpr} AS updated_at
       FROM updated`,
      vals
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Semester amount configuration not found' });
    }

    await cacheDel(CACHE_KEYS.semesterAmountsAll);
    return res.json({ success: true, amount: result.rows[0] });
  } catch (error) {
    console.error('Semester amount update error:', error);
    if (error?.code === '23505') {
      return res.status(409).json({
        error: 'Configuration already exists for this academic year, campus, and program type',
      });
    }
    return res.status(500).json({
      error: error?.message || 'Failed to update semester amount',
      code: error?.code || null,
    });
  }
});

// ── DELETE /:id ───────────────────────────────────────────────────────────────
router.delete('/:id', requireRoles(['admin', 'finance']), async (req, res) => {
  try {
    const id = String(req.params.id || '').trim();
    if (!id) return res.status(400).json({ error: 'Invalid semester amount id' });

    const [schema, writeTable] = await Promise.all([getSchema(), resolveWriteTable()]);

    if (!schema.idColumn) {
      return res.status(500).json({ error: 'semester_amounts table is missing id column' });
    }

    const templateFilter = schema.hasStudentId ? ' AND student_id IS NULL' : '';
    const whereClause = `${schema.idColumn}::text = $1${templateFilter}`;
    let result;

    if (schema.hasDeletedAt) {
      result = await pool.query(
        `UPDATE public.${writeTable}
         SET deleted_at = NOW()${schema.hasUpdatedAt ? ', updated_at = NOW()' : ''}
         WHERE ${whereClause}
         RETURNING ${schema.idColumn} AS id`,
        [id]
      );
    } else {
      result = await pool.query(
        `DELETE FROM public.${writeTable}
         WHERE ${whereClause}
         RETURNING ${schema.idColumn} AS id`,
        [id]
      );
    }

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Semester amount configuration not found' });
    }

    await cacheDel(CACHE_KEYS.semesterAmountsAll);
    return res.json({ success: true, message: 'Semester amount deleted successfully' });
  } catch (error) {
    console.error('Semester amount deletion error:', error);
    return res.status(500).json({
      error: error?.message || 'Failed to delete semester amount',
      code: error?.code || null,
    });
  }
});

module.exports = router;
