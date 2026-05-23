-- Migration: rename semester_amounts → hu_semester_amounts
-- Reason: Supabase uses "semester_amounts" as an internal view name,
-- causing INSERT conflicts. Our app table is renamed to avoid the collision.

BEGIN;

-- Rename the table if it exists and is a real table (not a view)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_class
    JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
    WHERE pg_namespace.nspname = 'public'
      AND pg_class.relname = 'semester_amounts'
      AND pg_class.relkind = 'r'   -- 'r' = ordinary table
  ) THEN
    ALTER TABLE public.semester_amounts RENAME TO hu_semester_amounts;
    RAISE NOTICE 'Renamed semester_amounts → hu_semester_amounts';
  ELSIF EXISTS (
    SELECT 1 FROM pg_class
    JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
    WHERE pg_namespace.nspname = 'public'
      AND pg_class.relname = 'hu_semester_amounts'
      AND pg_class.relkind = 'r'
  ) THEN
    RAISE NOTICE 'hu_semester_amounts already exists, skipping rename';
  ELSE
    -- Neither exists — create fresh
    CREATE TABLE public.hu_semester_amounts (
      id                    SERIAL PRIMARY KEY,
      academic_year         VARCHAR(9)    NOT NULL,
      campus                VARCHAR(100)  NOT NULL,
      program_type          VARCHAR(50)   NOT NULL,
      tuition_cost_per_year NUMERIC(12,2) NOT NULL,
      boarding_cost_per_year NUMERIC(12,2) NOT NULL,
      food_cost_per_month   NUMERIC(10,2) NOT NULL DEFAULT 3000.00,
      health_insurance_fee  NUMERIC(10,2) NOT NULL DEFAULT 0.00,
      other_fees            NUMERIC(10,2) NOT NULL DEFAULT 0.00,
      effective_from        DATE,
      created_at            TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
      updated_at            TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
      deleted_at            TIMESTAMP WITH TIME ZONE DEFAULT NULL,
      UNIQUE (academic_year, campus, program_type)
    );
    RAISE NOTICE 'Created hu_semester_amounts from scratch';
  END IF;
END $$;

-- Recreate index under new name (safe if already exists)
CREATE INDEX IF NOT EXISTS idx_hu_semester_amounts_year_campus_program
  ON public.hu_semester_amounts (academic_year, campus, program_type);

COMMIT;
