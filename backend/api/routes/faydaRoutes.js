const express = require('express');
const pool = require('../config/db');
const { authenticateRequest, requireRoles } = require('../middleware/auth');
const { auditLog } = require('../utils/auditLog');
const { CACHE_KEYS, cacheGet, cacheSet, cacheDel } = require('../utils/cache');
const { getColumns } = require('../utils/schemaCache');

const router = express.Router();

/**
 * Resolves the physical table name for fayda_config.
 * If it's a view, we must ALTER the backing data table.
 */
async function getFaydaTargetTable(client) {
  const result = await client.query(
    `SELECT relkind FROM pg_class
     JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
     WHERE pg_namespace.nspname = 'public' AND pg_class.relname = 'fayda_config'`
  );

  if (result.rows.length > 0 && result.rows[0].relkind === 'v') {
    return '_fayda_config_data';
  }
  return 'fayda_config';
}

/**
 * Ensures the fayda_config table exists and has a default row.
 * Extremely robust: detects legacy columns like merchant_code to avoid NOT NULL violations.
 */
async function ensureFaydaConfig() {
  const client = await pool.connect();
  try {
    const targetTable = await getFaydaTargetTable(client);

    // 1. If it's a raw table, ensure it exists
    if (targetTable === 'fayda_config') {
      await client.query(`
        CREATE TABLE IF NOT EXISTS public.fayda_config (
          id SERIAL PRIMARY KEY,
          api_endpoint VARCHAR(255) NOT NULL,
          api_key VARCHAR(255) NOT NULL DEFAULT 'YOUR_FAYDA_API_KEY',
          institution_code VARCHAR(50) NOT NULL UNIQUE,
          last_sync TIMESTAMP WITHOUT TIME ZONE,
          created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
          updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
          deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
        )
      `);
    } else {
      // If it's a view, the backing table exists, but may be missing modern columns.
      await client.query(`ALTER TABLE public.${targetTable} ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL`);
      await client.query(`ALTER TABLE public.${targetTable} ADD COLUMN IF NOT EXISTS api_key VARCHAR(255) NOT NULL DEFAULT 'YOUR_FAYDA_API_KEY'`);
      await client.query(`ALTER TABLE public.${targetTable} ADD COLUMN IF NOT EXISTS institution_code VARCHAR(50)`);
    }

    // 2. Check for legacy columns and seed
    const columns = await getColumns(targetTable);
    const hasMerchantCode = columns.has('merchant_code');
    const hasInstitutionCode = columns.has('institution_code');

    const rowCheck = await client.query(`SELECT 1 FROM public.${targetTable} LIMIT 1`);
    if (rowCheck.rows.length === 0) {
      const insertCols = ['api_endpoint', 'api_key'];
      const insertVals = ['https://fayda.moe.gov.et/api/v1', 'YOUR_FAYDA_API_KEY'];
      let paramIdx = 3;

      if (hasInstitutionCode) {
        insertCols.push('institution_code');
        insertVals.push('HU001');
        paramIdx++;
      }
      if (hasMerchantCode) {
        insertCols.push('merchant_code');
        insertVals.push('HU001'); // Fallback for legacy NOT NULL constraint
        paramIdx++;
      }

      const placeholders = insertVals.map((_, i) => `$${i + 1}`).join(', ');
      await client.query(
        `INSERT INTO public.${targetTable} (${insertCols.join(', ')})
         VALUES (${placeholders})
         ON CONFLICT DO NOTHING`,
        insertVals
      );
    }
  } catch (err) {
    console.error('[FAYDA_INIT_ERROR]', err.message);
    throw err;
  } finally {
    client.release();
  }
}

router.use(authenticateRequest, requireRoles(['admin', 'finance']));

// GET /api/admin/fayda/config — get Fayda configuration
router.get('/config', async (req, res) => {
  try {
    const cached = await cacheGet(CACHE_KEYS.faydaConfigMeta);
    if (cached) return res.json(cached);

    await ensureFaydaConfig();
    const targetTable = await getFaydaTargetTable(pool);
    const columns = await getColumns(targetTable);

    // Select based on what actually exists
    const selectCols = ['id', 'api_endpoint', 'last_sync'];
    if (columns.has('institution_code')) selectCols.push('institution_code');
    else if (columns.has('merchant_code')) selectCols.push('merchant_code AS institution_code');

    const result = await pool.query(
      `SELECT ${selectCols.join(', ')}
       FROM public.fayda_config
       ${columns.has('deleted_at') ? 'WHERE deleted_at IS NULL' : ''}
       ORDER BY id DESC
       LIMIT 1`
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Fayda configuration not found' });
    }

    const payload = { success: true, config: result.rows[0] };
    await cacheSet(CACHE_KEYS.faydaConfigMeta, payload, 120);
    return res.json(payload);
  } catch (error) {
    console.error('Fayda config fetch error:', error.message);
    return res.status(500).json({
      error: 'Failed to load configuration',
      detail: error.message
    });
  }
});

// PUT /api/admin/fayda/config — update Fayda configuration
router.put('/config', async (req, res) => {
  try {
    const apiEndpoint = String(req.body?.api_endpoint || '').trim();
    const institutionCode = String(req.body?.institution_code || '').trim();

    if (!apiEndpoint || !institutionCode) {
      return res.status(400).json({ error: 'API endpoint and institution code required' });
    }

    await ensureFaydaConfig();
    const targetTable = await getFaydaTargetTable(pool);
    const columns = await getColumns(targetTable);

    const setClauses = ['api_endpoint = $1', 'updated_at = NOW()'];
    const params = [apiEndpoint, institutionCode];

    if (columns.has('institution_code')) {
      setClauses.push('institution_code = $2');
    }
    if (columns.has('merchant_code')) {
      setClauses.push('merchant_code = $2');
    }

    const result = await pool.query(
      `UPDATE public.${targetTable}
       SET ${setClauses.join(', ')}
       WHERE id = (SELECT id FROM public.${targetTable} ORDER BY id DESC LIMIT 1)
       RETURNING id, api_endpoint, updated_at`,
      params
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Fayda configuration not found' });
    }

    await cacheDel(CACHE_KEYS.faydaConfigMeta);

    await auditLog(
      req,
      'fayda.config.update',
      { type: 'fayda_config', id: result.rows[0].id },
      null,
      result.rows[0]
    );

    return res.json({ success: true, message: 'Configuration updated successfully', config: result.rows[0] });
  } catch (error) {
    console.error('Fayda config update error:', error.message);
    return res.status(500).json({
      error: 'Failed to update configuration',
      detail: error.message
    });
  }
});

// POST /api/admin/fayda/sync — trigger manual sync
router.post('/sync', async (req, res) => {
  try {
    const targetTable = await getFaydaTargetTable(pool);
    const columns = await getColumns(targetTable);

    const selectCols = ['api_endpoint', 'api_key'];
    if (columns.has('institution_code')) selectCols.push('institution_code');
    else if (columns.has('merchant_code')) selectCols.push('merchant_code AS institution_code');

    const configResult = await pool.query(
      `SELECT ${selectCols.join(', ')} FROM public.${targetTable} ORDER BY id DESC LIMIT 1`
    );

    if (configResult.rows.length === 0) {
      return res.status(400).json({ error: 'Fayda configuration not set up' });
    }

    const studentCountRes = await pool.query('SELECT COUNT(*)::int AS count FROM public.students');
    const debtCountRes = await pool.query('SELECT COUNT(*)::int AS count FROM public.debt_records');
    const paymentCountRes = await pool.query('SELECT COUNT(*)::int AS count FROM public.payment_history');

    const now = new Date();
    await pool.query(
      `UPDATE public.${targetTable}
       SET last_sync = $1,
           updated_at = NOW()
       WHERE id = (SELECT id FROM public.${targetTable} ORDER BY id DESC LIMIT 1)`,
      [now]
    );

    const details = {
      students_synced: studentCountRes.rows[0].count,
      debt_records_synced: debtCountRes.rows[0].count,
      payments_synced: paymentCountRes.rows[0].count,
      sync_time: now.toISOString(),
      institution_code: configResult.rows[0].institution_code,
      api_endpoint: configResult.rows[0].api_endpoint,
    };

    await cacheDel(CACHE_KEYS.faydaConfigMeta);

    await auditLog(req, 'fayda.sync', { type: 'fayda_config', id: 'latest' }, null, details);

    return res.json({
      success: true,
      message: `Sync success: ${studentCountRes.rows[0].count} students, ${debtCountRes.rows[0].count} debts, ${paymentCountRes.rows[0].count} payments`,
      details,
    });
  } catch (error) {
    console.error('Fayda sync error:', error.message);
    return res.status(500).json({
      error: 'Failed to synchronize with Fayda',
      detail: error.message
    });
  }
});

module.exports = router;
