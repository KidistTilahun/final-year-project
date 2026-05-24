-- =============================================================================
-- apply_schema_patches.sql
-- Run on Supabase after pulling backend/database changes.
-- Safe to re-run (idempotent). Does NOT drop data.
--
-- Supabase uses VIEWS for users/students/debt_records (soft-delete).
-- Always ALTER the *_data backing tables, then refresh views.
-- =============================================================================

BEGIN;

-- ── Helper: resolve physical table (view → _name_data) ─────────────────────
CREATE OR REPLACE FUNCTION public._patch_physical_table(base_name text)
RETURNS text
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
  relkind "char";
  raw_name text := '_' || base_name || '_data';
BEGIN
  SELECT c.relkind INTO relkind
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relname = base_name;

  IF relkind = 'v' THEN
    IF EXISTS (
      SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public' AND c.relname = raw_name
    ) THEN
      RETURN raw_name;
    END IF;
  END IF;

  RETURN base_name;
END;
$$;

-- ── 1. Users (_users_data) ───────────────────────────────────────────────────
DO $$
DECLARE
  t text := public._patch_physical_table('users');
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = t AND column_name = 'departments'
  ) AND NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = t AND column_name = 'department'
  ) THEN
    EXECUTE format('ALTER TABLE public.%I RENAME COLUMN departments TO department', t);
  END IF;

  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS department VARCHAR(100)', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS fcm_token TEXT', t);
END $$;

-- ── 2. Students (_students_data) ─────────────────────────────────────────────
DO $$
DECLARE
  t text := public._patch_physical_table('students');
BEGIN
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS credits_registered INTEGER', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS credit_load NUMERIC(6,2)', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS tuition_share_percent NUMERIC(5,2) DEFAULT 15.00', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS withdrawal_requested_at TIMESTAMP WITHOUT TIME ZONE', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS withdrawal_status VARCHAR(50)', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS department_withdrawal_approved BOOLEAN', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS finance_withdrawal_approved BOOLEAN', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS registrar_withdrawal_processed BOOLEAN DEFAULT FALSE', t);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS department_clearance VARCHAR(20) DEFAULT ''PENDING''', t);
END $$;

-- ── 3. Debt records (_debt_records_data) ───────────────────────────────────────
DO $$
DECLARE
  t text := public._patch_physical_table('debt_records');
BEGIN
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS is_final_settlement BOOLEAN NOT NULL DEFAULT FALSE', t);
END $$;

-- ── 4. App notifications ─────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.app_notifications (
  notification_id BIGSERIAL PRIMARY KEY,
  firebase_uid VARCHAR(255),
  user_id INTEGER,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  data JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

ALTER TABLE public.app_notifications ADD COLUMN IF NOT EXISTS user_id INTEGER;

DO $$
BEGIN
  ALTER TABLE public.app_notifications ALTER COLUMN firebase_uid DROP NOT NULL;
EXCEPTION WHEN others THEN
  NULL;
END $$;

-- FK to backing users table (not the view)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'app_notifications_user_id_fkey'
  ) AND EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = '_users_data'
  ) THEN
    ALTER TABLE public.app_notifications
      ADD CONSTRAINT app_notifications_user_id_fkey
      FOREIGN KEY (user_id) REFERENCES public._users_data(user_id) ON DELETE CASCADE;
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_app_notifications_firebase_uid
  ON public.app_notifications (firebase_uid, is_read, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_app_notifications_user_id
  ON public.app_notifications (user_id, is_read, created_at DESC);

-- ── 5. Semester amounts (Supabase backing table) ─────────────────────────────
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = '_semester_amounts_data'
  ) THEN
    ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS campus VARCHAR(100);
    ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS program_type VARCHAR(50);
    ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS tuition_cost_per_year NUMERIC(12,2);
    ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS boarding_cost_per_year NUMERIC(12,2);
    ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS food_cost_per_month NUMERIC(12,2);
    ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS effective_from DATE;

    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = '_semester_amounts_data' AND column_name = 'student_id'
    ) THEN
      ALTER TABLE public._semester_amounts_data ALTER COLUMN student_id DROP NOT NULL;
      ALTER TABLE public._semester_amounts_data ALTER COLUMN semester DROP NOT NULL;
    END IF;
  END IF;
END $$;

-- ── 6. Money integrity (on physical debt_records table) ──────────────────────
DO $$
DECLARE
  debt_t text := public._patch_physical_table('debt_records');
BEGIN
  EXECUTE format(
    'ALTER TABLE public.%I
       ALTER COLUMN initial_amount TYPE NUMERIC(12,2)
         USING LEAST(GREATEST(COALESCE(initial_amount, 0), 0), 99999999.99),
       ALTER COLUMN current_balance TYPE NUMERIC(12,2)
         USING LEAST(GREATEST(COALESCE(current_balance, 0), 0), 99999999.99)',
    debt_t
  );

  EXECUTE format(
    'UPDATE public.%I
     SET current_balance = LEAST(GREATEST(COALESCE(current_balance, 0), 0), 99999999.99),
         initial_amount = LEAST(GREATEST(COALESCE(initial_amount, 0), 0), 99999999.99),
         updated_at = NOW()
     WHERE current_balance < 0 OR initial_amount < 0
        OR current_balance > 99999999.99 OR initial_amount > 99999999.99',
    debt_t
  );

  EXECUTE format('ALTER TABLE public.%I DROP CONSTRAINT IF EXISTS debt_records_initial_amount_range', debt_t);
  EXECUTE format('ALTER TABLE public.%I DROP CONSTRAINT IF EXISTS debt_records_current_balance_range', debt_t);

  BEGIN
    EXECUTE format(
      'ALTER TABLE public.%I
         ADD CONSTRAINT debt_records_initial_amount_range
           CHECK (initial_amount >= 0 AND initial_amount <= 99999999.99),
         ADD CONSTRAINT debt_records_current_balance_range
           CHECK (current_balance >= 0 AND current_balance <= 99999999.99)',
      debt_t
    );
  EXCEPTION WHEN duplicate_object THEN
    NULL;
  END;
END $$;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'payment_history'
      AND c.relkind = 'r'
  ) THEN
    ALTER TABLE public.payment_history
      ALTER COLUMN amount TYPE NUMERIC(12,2)
        USING LEAST(GREATEST(COALESCE(amount, 0), 0), 99999999.99);

    UPDATE public.payment_history
    SET amount = LEAST(GREATEST(COALESCE(amount, 0), 0), 99999999.99)
    WHERE amount < 0 OR amount > 99999999.99;

    ALTER TABLE public.payment_history DROP CONSTRAINT IF EXISTS payment_history_amount_range;

    BEGIN
      ALTER TABLE public.payment_history
        ADD CONSTRAINT payment_history_amount_range
          CHECK (amount >= 0 AND amount <= 99999999.99);
    EXCEPTION WHEN duplicate_object THEN
      NULL;
    END;
  END IF;
END $$;

-- ── 7. Refresh soft-delete views ─────────────────────────────────────────────
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname = 'public' AND c.relname = 'users' AND c.relkind = 'v') THEN
  EXECUTE 'CREATE OR REPLACE VIEW public.users AS SELECT * FROM public._users_data WHERE deleted_at IS NULL';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname = 'public' AND c.relname = 'students' AND c.relkind = 'v') THEN
  EXECUTE 'CREATE OR REPLACE VIEW public.students AS SELECT * FROM public._students_data WHERE deleted_at IS NULL';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname = 'public' AND c.relname = 'debt_records' AND c.relkind = 'v') THEN
  EXECUTE 'CREATE OR REPLACE VIEW public.debt_records AS SELECT * FROM public._debt_records_data WHERE deleted_at IS NULL';
  END IF;
END $$;

DROP FUNCTION IF EXISTS public._patch_physical_table(text);

COMMIT;

-- Done. Re-run after each backend/database update.
