-- Fix unique constraint on hu_semester_amounts and cost_shares to account for soft-deletion
-- Allows re-adding a configuration for the same year/campus/program after it was deleted.

BEGIN;

-- 1. Fix hu_semester_amounts
DO $$
DECLARE
    constraint_name text;
BEGIN
    SELECT conname INTO constraint_name
    FROM pg_constraint
    WHERE conrelid = 'public.hu_semester_amounts'::regclass
      AND contype = 'u';

    IF constraint_name IS NOT NULL THEN
        EXECUTE 'ALTER TABLE public.hu_semester_amounts DROP CONSTRAINT ' || constraint_name;
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_semester_amounts_active
ON public.hu_semester_amounts (academic_year, campus, program_type)
WHERE (deleted_at IS NULL);

-- 2. Fix cost_shares
DO $$
DECLARE
    constraint_name text;
BEGIN
    SELECT conname INTO constraint_name
    FROM pg_constraint
    WHERE conrelid = 'public.cost_shares'::regclass
      AND contype = 'u';

    IF constraint_name IS NOT NULL THEN
        EXECUTE 'ALTER TABLE public.cost_shares DROP CONSTRAINT ' || constraint_name;
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_cost_shares_active
ON public.cost_shares (program, academic_year)
WHERE (deleted_at IS NULL);

-- 3. Ensure the public view exists and is correctly defined
CREATE OR REPLACE VIEW public.semester_amounts AS
SELECT * FROM public.hu_semester_amounts
WHERE deleted_at IS NULL;

COMMIT;
