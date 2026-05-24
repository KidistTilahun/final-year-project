-- Universal Repair for Semester Configuration Constraints (v2 - Fixed)
-- Automatically detects the correct table name and fixes unique constraints.

BEGIN;

DO $$
DECLARE
    physical_table text;
    constraint_record record;
BEGIN
    -- 1. Identify the actual physical table name
    IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = 'hu_semester_amounts' AND c.relkind = 'r') THEN
        physical_table := 'hu_semester_amounts';
    ELSIF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = '_semester_amounts_data' AND c.relkind = 'r') THEN
        physical_table := '_semester_amounts_data';
    ELSE
        physical_table := 'semester_amounts';
    END IF;
Failed to run sql query: ERROR:  42P01: relation "public.hu_semester_amounts" does not exist
LINE 50: SELECT * FROM public.hu_semester_amounts

    RAISE NOTICE 'Targeting physical table: %', physical_table;

    -- 2. Permanently DELETE any records that are already soft-deleted to clear the way
    EXECUTE format('DELETE FROM public.%I WHERE deleted_at IS NOT NULL', physical_table);

    -- 3. Find and DROP all unique constraints on this table
    FOR constraint_record IN (
        SELECT conname
        FROM pg_constraint
        WHERE conrelid = (quote_ident('public') || '.' || quote_ident(physical_table))::regclass
          AND contype = 'u'
    ) LOOP
        EXECUTE format('ALTER TABLE public.%I DROP CONSTRAINT %I', physical_table, constraint_record.conname);
        RAISE NOTICE 'Dropped constraint: %', constraint_record.conname;
    END LOOP;

    -- 4. Create the Partial Unique Index
    EXECUTE format('
        CREATE UNIQUE INDEX IF NOT EXISTS uq_semester_amounts_active_v2
        ON public.%I (academic_year, campus, program_type)
        WHERE (deleted_at IS NULL)', physical_table);

    -- 5. Recreate the Public View dynamically based on the resolved table
    EXECUTE format('
        CREATE OR REPLACE VIEW public.semester_amounts AS
        SELECT * FROM public.%I
        WHERE deleted_at IS NULL', physical_table);

    RAISE NOTICE 'Repaired % and updated view public.semester_amounts', physical_table;

END $$;

COMMIT;
