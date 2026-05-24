const express = require('express');
const pool = require('../config/db');
const { authenticateRequest, requireRoles } = require('../middleware/auth');
const { auditLog } = require('../utils/auditLog');
const { CACHE_KEYS, cacheGet, cacheSet, cacheDel } = require('../utils/cache');

const router = express.Router();

// Supabase may expose fayda_config as a view backed by _fayda_config_data.
// Detect once per process lifetime and route writes to the raw table.
let _faydaWriteTable = null;

async function resolveFaydaWriteTable() {
  if (_faydaWriteTable) return _faydaWriteTable;
  const result = await pool.query(
    `SELECT relkind FROM pg_class
     JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
     WHERE pg_namespace.nspname = 'public' AND pg_class.relname = 'fayda_config'`
  );
  _faydaWriteTable = result.rows[0]?.relkind === 'v' ? '_fayda_config_data' : 'fayda_config';
  return _faydaWriteTable;
}

async function ensureFaydaConfigTable(client) {
  // Create the table only when fayda_config is a real table (not a Supabase view)
  const writeTable = await resolveFaydaWriteTable();

  if (writeTable === 'fayda_config') {
    await client.query(`
      CREATE TABLE IF NOT EXISTS public.fayda_config (
        id SERIAL PRIMARY KEY,
        api_endpoint VARCHAR(255) NOT NULL,
        api_key VARCHAR(255) NOT NULL DEFAULT 'YOUR_FAYDA_API_KEY',
        institution_code VARCHAR(50) NOT NULL,
        last_sync TIMESTAMP,
        created_at TIMESTAMP DEFAULT NOW(),
        updated_at TIMESTAMP DEFAULT NOW(),
        CONSTRAINT uq_fayda_config_institution_code UNIQUE (institution_code)
      )
    `);
  }

  // Seed a default row if none exists — use the write table directly
  await client.query(
    `INSERT INTO public.${writeTable} (api_endpoint, api_key, institution_code)
     VALUES ($1, $2, $3)
     ON CONFLICT (institution_code) DO NOTHING`,
    ['https://fayda.moe.gov.et/api/v1', 'YOUR_FAYDA_API_KEY', 'HU001']
  );
}

router.use(authenticateRequest, requireRoles(['admin', 'finance']));

// GET /api/admin/fayda/config — get Fayda configuration
router.get('/config', async (req, res) => {
  try {
    const cached = await cacheGet(CACHE_KEYS.faydaConfigMeta);
    if (cached) {
      return res.json(cached);
    }

    const client = await pool.connect();
    try {
      await ensureFaydaConfigTable(client);

      const result = await client.query(
        `SELECT id, api_endpoint, institution_code, last_sync
         FROM public.fayda_config
         ORDER BY id DESC
         LIMIT 1`
      );

      if (result.rows.length === 0) {
        return res.status(404).json({ error: 'Fayda configuration not found' });
      }

      const payload = { success: true, config: result.rows[0] };
      await cacheSet(CACHE_KEYS.faydaConfigMeta, payload, 120);
      return res.json(payload);
    } finally {
      client.release();
    }
  } catch (error) {
    console.error('Fayda config fetch error:', error);
    return res.status(500).json({ error: 'Failed to load configuration' });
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

    const client = await pool.connect();
    try {
      await ensureFaydaConfigTable(client);
      const writeTable = await resolveFaydaWriteTable();

      const result = await client.query(
        `UPDATE public.${writeTable}
         SET api_endpoint = $1,
             institution_code = $2,
             updated_at = NOW()
         WHERE id = (
           SELECT id FROM public.${writeTable}
           ORDER BY id DESC
           LIMIT 1
         )
         RETURNING id, api_endpoint, institution_code, last_sync`,
        [apiEndpoint, institutionCode]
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
    } finally {
      client.release();
    }
  } catch (error) {
    console.error('Fayda config update error:', error);
    return res.status(500).json({ error: 'Failed to update configuration' });
  }
});

// POST /api/admin/fayda/sync — trigger manual sync
router.post('/sync', async (req, res) => {
  try {
    const client = await pool.connect();
    try {
      await ensureFaydaConfigTable(client);
      const writeTable = await resolveFaydaWriteTable();

      const configResult = await client.query(
        `SELECT api_endpoint, api_key, institution_code FROM public.${writeTable} ORDER BY id DESC LIMIT 1`
      );

      if (configResult.rows.length === 0) {
        return res.status(400).json({ error: 'Fayda configuration not set up' });
      }

      const studentCountRes = await client.query('SELECT COUNT(*)::int AS count FROM public.students');
      const debtCountRes = await client.query('SELECT COUNT(*)::int AS count FROM public.debt_records');
      const paymentCountRes = await client.query('SELECT COUNT(*)::int AS count FROM public.payment_history');

      const now = new Date();
      await client.query(
        `UPDATE public.${writeTable}
         SET last_sync = $1,
             updated_at = NOW()
         WHERE id = (
           SELECT id FROM public.${writeTable}
           ORDER BY id DESC
           LIMIT 1
         )`,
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
        message: `students=${studentCountRes.rows[0].count}, debts=${debtCountRes.rows[0].count}, payments=${paymentCountRes.rows[0].count}`,
        details,
      });
    } finally {
      client.release();
    }
  } catch (error) {
    console.error('Fayda sync error:', error);
    return res.status(500).json({ error: 'Failed to synchronize with Fayda' });
  }
});

module.exports = router;
