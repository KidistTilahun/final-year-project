-- =============================================================================
-- apply_schema_patches.sql
-- Run this on Supabase after pulling backend/database changes.
-- Safe to re-run (idempotent). Does NOT drop data.
--
-- Usage (Supabase SQL editor or psql):
--   Paste and execute the full contents of this file.
--
-- When you change complete_schema.sql, add matching IF NOT EXISTS patches here.
-- =============================================================================

BEGIN;

-- ── 1. Users: ensure department column (fix legacy "departments" typo) ───────
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'departments'
  ) AND NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'department'
  ) THEN
    ALTER TABLE public.users RENAME COLUMN departments TO department;
  END IF;
END $$;

ALTER TABLE public.users ADD COLUMN IF NOT EXISTS department VARCHAR(100);
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS fcm_token TEXT;

-- ── 2. Students: withdrawal / credits workflow columns ───────────────────────
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS credits_registered INTEGER;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS credit_load NUMERIC(6,2);
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS tuition_share_percent NUMERIC(5,2) DEFAULT 15.00;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS withdrawal_requested_at TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS withdrawal_status VARCHAR(50);
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS department_withdrawal_approved BOOLEAN;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS finance_withdrawal_approved BOOLEAN;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS registrar_withdrawal_processed BOOLEAN DEFAULT FALSE;
ALTER TABLE public.students ADD COLUMN IF NOT EXISTS department_clearance VARCHAR(20) DEFAULT 'PENDING';

-- ── 3. Debt records: settlement flags ────────────────────────────────────────
ALTER TABLE public.debt_records ADD COLUMN IF NOT EXISTS is_final_settlement BOOLEAN NOT NULL DEFAULT FALSE;

-- ── 4. App notifications (unified in-app feed) ───────────────────────────────
CREATE TABLE IF NOT EXISTS public.app_notifications (
  notification_id BIGSERIAL PRIMARY KEY,
  firebase_uid VARCHAR(255),
  user_id INTEGER REFERENCES public.users(user_id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  data JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

ALTER TABLE public.app_notifications ADD COLUMN IF NOT EXISTS user_id INTEGER;
ALTER TABLE public.app_notifications ALTER COLUMN firebase_uid DROP NOT NULL;

CREATE INDEX IF NOT EXISTS idx_app_notifications_firebase_uid
  ON public.app_notifications (firebase_uid, is_read, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_app_notifications_user_id
  ON public.app_notifications (user_id, is_read, created_at DESC);

-- ── 5. Semester amounts department templates (Supabase backing table) ──────────
ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS campus VARCHAR(100);
ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS program_type VARCHAR(50);
ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS tuition_cost_per_year NUMERIC(12,2);
ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS boarding_cost_per_year NUMERIC(12,2);
ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS food_cost_per_month NUMERIC(12,2);
ALTER TABLE public._semester_amounts_data ADD COLUMN IF NOT EXISTS effective_from DATE;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = '_semester_amounts_data' AND column_name = 'student_id'
  ) THEN
    EXECUTE 'ALTER TABLE public._semester_amounts_data ALTER COLUMN student_id DROP NOT NULL';
    EXECUTE 'ALTER TABLE public._semester_amounts_data ALTER COLUMN semester DROP NOT NULL';
  END IF;
EXCEPTION WHEN undefined_table THEN
  NULL;
END $$;

-- ── 6. Money integrity (repair corrupt balances + CHECK constraints) ───────────
-- (inline so one file is enough; mirrors fix_money_integrity.sql)

ALTER TABLE public.debt_records
  ALTER COLUMN initial_amount TYPE NUMERIC(12,2) USING LEAST(GREATEST(COALESCE(initial_amount, 0), 0), 99999999.99),
  ALTER COLUMN current_balance TYPE NUMERIC(12,2) USING LEAST(GREATEST(COALESCE(current_balance, 0), 0), 99999999.99);

ALTER TABLE public.payment_history
  ALTER COLUMN amount TYPE NUMERIC(12,2) USING LEAST(GREATEST(COALESCE(amount, 0), 0), 99999999.99);

UPDATE public.debt_records
SET
  current_balance = LEAST(GREATEST(COALESCE(current_balance, 0), 0), 99999999.99),
  initial_amount = LEAST(GREATEST(COALESCE(initial_amount, 0), 0), 99999999.99),
  updated_at = NOW()
WHERE current_balance < 0 OR initial_amount < 0
   OR current_balance > 99999999.99 OR initial_amount > 99999999.99;

UPDATE public.payment_history
SET amount = LEAST(GREATEST(COALESCE(amount, 0), 0), 99999999.99)
WHERE amount < 0 OR amount > 99999999.99;

ALTER TABLE public.debt_records DROP CONSTRAINT IF EXISTS debt_records_initial_amount_range;
ALTER TABLE public.debt_records DROP CONSTRAINT IF EXISTS debt_records_current_balance_range;
ALTER TABLE public.payment_history DROP CONSTRAINT IF EXISTS payment_history_amount_range;

ALTER TABLE public.debt_records
  ADD CONSTRAINT debt_records_initial_amount_range
    CHECK (initial_amount >= 0 AND initial_amount <= 99999999.99),
  ADD CONSTRAINT debt_records_current_balance_range
    CHECK (current_balance >= 0 AND current_balance <= 99999999.99);

ALTER TABLE public.payment_history
  ADD CONSTRAINT payment_history_amount_range
    CHECK (amount >= 0 AND amount <= 99999999.99);

COMMIT;

-- Done. Re-run after each backend/database update.
