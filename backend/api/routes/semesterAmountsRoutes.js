const express = require('express');
const pool = require('../config/db');
const { authenticateRequest, requireRoles } = require('../middleware/auth');
const { CACHE_KEYS, cacheGet, cacheSet, cacheDel } = require('../utils/cache');
const { validateMoneyInput, MAX_MONEY_ETB } = require('../utils/money');

const router = express.Router();

// Supabase exposes "semester_amounts" as a view; the real backing table is
// "_semester_amounts_data". We detect which one to use at startup.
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

    const baseCheck = await pool.query(`
      SELECT relkind FROM pg_class
      JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
      WHERE pg_namespace.nspname = 'public'
        AND pg_class.relname = 'semester_amounts'
    `);

    const relkind = baseCheck.rows[0]?.relkind;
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

function normalizeAcademicYear(value, isInt) {
  const str = String(value || '').trim();
  if (!isInt) return str;
  const year = parseInt(str.split('/')[0], 10);
  if (Number.isNaN(year)) {
    throw new Error(`Invalid academic_year value: "${value}". Expected a year like "2026".`);
  }
  return year;
}

function departmentTemplateWhere(schema) {
  const parts = [];
  if (schema.hasDeletedAt) parts.push('deleted_at IS NULL');
  if (schema.hasStudentId) parts.push('student_id IS NULL');
  return parts.length ? `WHERE ${parts.join(' AND ')}` : '';
}

function appendLegacySemesterColumns(schema, cols, vals, fees) {
  const { tuitionCost, boardingCost, foodCost } = fees;
  if (schema.hasStudentId) { cols.push('student_id'); vals.push(null); }
  if (schema.hasSemester) { cols.push('semester'); vals.push(null); }
  if (schema.hasTuitionPerSemester) { cols.push('tuition_cost_per_semester'); vals.push(tuitionCost / 2); }
  if (schema.hasBoardingPerSemester) { cols.push('boarding_cost_per_semester'); vals.push(boardingCost / 2); }
  if (schema.hasFoodPerSemester) { cols.push('food_cost_per_semester'); vals.push(foodCost * 4); }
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
    const healthExpr      = schema.hasHealthInsuranceFee ? 'health_insurance_fee' : '0.00::numeric';
    const otherFeesExpr   = schema.hasOtherFees ? 'other_fees' : '0.00::numeric';

    const result = await pool.query(
      `SELECT
         ${idExpr} AS id,
         academic_year,
         campus,
         ${programTypeExpr} AS program_type,
         tuition_cost_per_year,
         boarding_cost_per_year,
         food_cost_per_month,
         ${healthExpr} AS health_insurance_fee,
         ${otherFeesExpr} AS other_fees,
         ${effectiveFromExpr} AS effective_from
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

// ── POST / (Insert or Smart Restore) ──────────────────────────────────────────
router.post('/', requireRoles(['admin', 'finance']), async (req, res) => {
  try {
    const {
      academic_year, campus, program_type,
      tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month,
      health_insurance_fee = 0, other_fees = 0, effective_from,
    } = req.body || {};

    if (!academic_year || !campus || !program_type || !effective_from) {
      return res.status(400).json({ error: 'Required fields missing' });
    }

    const costs = {
      tuitionCost: Number(tuition_cost_per_year),
      boardingCost: Number(boarding_cost_per_year),
      foodCost: Number(food_cost_per_month),
      healthFee: Number(health_insurance_fee),
      otherFee: Number(other_fees)
    };

    const [schema, writeTable] = await Promise.all([getSchema(), resolveWriteTable()]);
    const normalizedYear = normalizeAcademicYear(academic_year, schema.academicYearIsInt);

    // ── SMART RESTORE LOGIC ──────────────────────────────────────────────────
    // Check if an existing (potentially deleted) record matches the unique criteria
    const existingRes = await pool.query(
      `SELECT ${schema.idColumn} AS id, deleted_at
       FROM public.${writeTable}
       WHERE academic_year::text = $1::text
         AND campus = $2
         AND ${schema.programTypeColumn} = $3
       LIMIT 1`,
      [normalizedYear, String(campus).trim(), String(program_type).trim()]
    );

    if (existingRes.rows.length > 0) {
      const existing = existingRes.rows[0];

      // Case A: Record is active -> Block duplicate
      if (existing.deleted_at === null) {
        return res.status(409).json({ error: 'Configuration already exists and is active.' });
      }

      // Case B: Record is deleted -> AUTOMATIC RESTORE
      console.log(`Reactivating deleted configuration for ${normalizedYear} / ${campus}`);
      const setClauses = [
        'deleted_at = NULL', 'updated_at = NOW()',
        'tuition_cost_per_year = $2', 'boarding_cost_per_year = $3',
        'food_cost_per_month = $4', 'effective_from = $5'
      ];
      const updateVals = [existing.id, costs.tuitionCost, costs.boardingCost, costs.foodCost, effective_from];

      if (schema.hasHealthInsuranceFee) { setClauses.push(`health_insurance_fee = $${updateVals.length + 1}`); updateVals.push(costs.healthFee); }
      if (schema.hasOtherFees) { setClauses.push(`other_fees = $${updateVals.length + 1}`); updateVals.push(costs.otherFee); }

      await pool.query(
        `UPDATE public.${writeTable} SET ${setClauses.join(', ')} WHERE ${schema.idColumn} = $1`,
        updateVals
      );

      await cacheDel(CACHE_KEYS.semesterAmountsAll);
      return res.status(200).json({ success: true, message: 'Configuration restored from history' });
    }

    // ── NORMAL INSERT ────────────────────────────────────────────────────────
    const cols = [
      'academic_year', 'campus', schema.programTypeColumn,
      'tuition_cost_per_year', 'boarding_cost_per_year', 'food_cost_per_month'
    ];
    const vals = [normalizedYear, String(campus).trim(), String(program_type).trim(), costs.tuitionCost, costs.boardingCost, costs.foodCost];

    if (schema.hasHealthInsuranceFee) { cols.push('health_insurance_fee'); vals.push(costs.healthFee); }
    if (schema.hasOtherFees) { cols.push('other_fees'); vals.push(costs.otherFee); }
    if (schema.hasEffectiveFrom) { cols.push('effective_from'); vals.push(effective_from); }
    appendLegacySemesterColumns(schema, cols, vals, costs);
    if (schema.hasCreatedAt) { cols.push('created_at'); vals.push(new Date()); }
    if (schema.hasUpdatedAt) { cols.push('updated_at'); vals.push(new Date()); }

    const placeholders = vals.map((_, i) => `$${i + 1}`).join(', ');
    await pool.query(`INSERT INTO public.${writeTable} (${cols.join(', ')}) VALUES (${placeholders})`, vals);

    await cacheDel(CACHE_KEYS.semesterAmountsAll);
    return res.status(201).json({ success: true });
  } catch (error) {
    console.error('Creation error:', error.message);
    res.status(500).json({ error: error.message });
  }
});

// ── PUT /:id ──────────────────────────────────────────────────────────────────
router.put('/:id', requireRoles(['admin', 'finance']), async (req, res) => {
  try {
    const id = req.params.id;
    const {
      academic_year, campus, program_type,
      tuition_cost_per_year, boarding_cost_per_year, food_cost_per_month,
      health_insurance_fee = 0, other_fees = 0, effective_from,
    } = req.body || {};

    const [schema, writeTable] = await Promise.all([getSchema(), resolveWriteTable()]);
    const normalizedYear = normalizeAcademicYear(academic_year, schema.academicYearIsInt);

    const setClauses = [
      'academic_year = $1', 'campus = $2', `${schema.programTypeColumn} = $3`,
      'tuition_cost_per_year = $4', 'boarding_cost_per_year = $5', 'food_cost_per_month = $6',
      'effective_from = $7', 'updated_at = NOW()'
    ];
    const vals = [
      normalizedYear, String(campus).trim(), String(program_type).trim(),
      Number(tuition_cost_per_year), Number(boarding_cost_per_year), Number(food_cost_per_month),
      effective_from, id
    ];

    if (schema.hasHealthInsuranceFee) { setClauses.push(`health_insurance_fee = $${vals.length + 1}`); vals.splice(vals.length-1, 0, Number(health_insurance_fee)); }
    if (schema.hasOtherFees) { setClauses.push(`other_fees = $${vals.length + 1}`); vals.splice(vals.length-1, 0, Number(other_fees)); }

    await pool.query(`UPDATE public.${writeTable} SET ${setClauses.join(', ')} WHERE ${schema.idColumn}::text = $${vals.length}`, vals);

    await cacheDel(CACHE_KEYS.semesterAmountsAll);
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// ── DELETE /:id ───────────────────────────────────────────────────────────────
router.delete('/:id', requireRoles(['admin', 'finance']), async (req, res) => {
  try {
    const id = req.params.id;
    const [schema, writeTable] = await Promise.all([getSchema(), resolveWriteTable()]);

    // Perform Soft-Delete
    await pool.query(
      `UPDATE public.${writeTable} SET deleted_at = NOW() WHERE ${schema.idColumn}::text = $1`,
      [id]
    );

    await cacheDel(CACHE_KEYS.semesterAmountsAll);
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
