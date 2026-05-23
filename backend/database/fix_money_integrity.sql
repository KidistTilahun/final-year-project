-- Repair corrupt monetary values and enforce sane limits.
-- Safe to re-run. Run via apply_schema_patches.sql after each deploy.

BEGIN;

-- Ensure numeric columns (upgrade INTEGER columns if present on legacy Supabase)
ALTER TABLE public.debt_records
  ALTER COLUMN initial_amount TYPE NUMERIC(12,2) USING LEAST(GREATEST(COALESCE(initial_amount, 0), 0), 99999999.99),
  ALTER COLUMN current_balance TYPE NUMERIC(12,2) USING LEAST(GREATEST(COALESCE(current_balance, 0), 0), 99999999.99);

ALTER TABLE public.payment_history
  ALTER COLUMN amount TYPE NUMERIC(12,2) USING LEAST(GREATEST(COALESCE(amount, 0), 0), 99999999.99);

-- Fix rows corrupted by over-payment / negative balance bugs
UPDATE public.debt_records
SET
  current_balance = LEAST(GREATEST(COALESCE(current_balance, 0), 0), 99999999.99),
  initial_amount = LEAST(GREATEST(COALESCE(initial_amount, 0), 0), 99999999.99),
  updated_at = NOW()
WHERE current_balance < 0
   OR initial_amount < 0
   OR current_balance > 99999999.99
   OR initial_amount > 99999999.99;

UPDATE public.payment_history
SET amount = LEAST(GREATEST(COALESCE(amount, 0), 0), 99999999.99)
WHERE amount < 0 OR amount > 99999999.99;

-- Drop old checks if re-running, then add constraints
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
