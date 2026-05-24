-- Aggressive cleanup and rule-fix for Semester Amounts
-- This script ensures no old "zombie" records or rigid rules block you from adding configurations.

BEGIN;

DO $$
DECLARE
    physical_table text;
    rec record;
BEGIN
    -- 1. Identify the actual physical table name from your Supabase list
    IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = '_semester_amounts_data' AND c.relkind = 'r') THEN
        physical_table := '_semester_amounts_data';
    ELSIF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = 'hu_semester_amounts' AND c.relkind = 'r') THEN
        physical_table := 'hu_semester_amounts';
    ELSE
        physical_table := 'semester_amounts';
    END IF;

    RAISE NOTICE 'Cleaning up physical table: %', physical_table;

    -- 2. Permanently DELETE any records that are already soft-deleted
    -- This clears out the "zombies" that were causing the "already exists" error.
    EXECUTE format('DELETE FROM public.%I WHERE deleted_at IS NOT NULL', physical_table);

    -- 3. Drop ANY and ALL unique constraints or indexes on (academic_year, campus, program_type)
    -- This removes the rigid rules that were blocking you.
    FOR rec IN (
        SELECT indexname
        FROM pg_indexes
        WHERE tablename = physical_table
          AND schemaname = 'public'
          AND (indexdef LIKE '%academic_year%' AND indexdef LIKE '%campus%')
    ) LOOP
        EXECUTE 'DROP INDEX IF EXISTS public.' || rec.indexname;
        RAISE NOTICE 'Dropped index: %', rec.indexname;
    END LOOP;

    -- 4. Create the SMART rule: Only block duplicates if they are currently ACTIVE (deleted_at is NULL).
    EXECUTE format('
        CREATE UNIQUE INDEX IF NOT EXISTS uq_semester_amounts_active_final
        ON public.%I (academic_year, campus, program_type)
        WHERE (deleted_at IS NULL)', physical_table);

    -- 5. Refresh the Public View to ensure it's pointing to the right place and filtering correctly.
    EXECUTE format('
        CREATE OR REPLACE VIEW public.semester_amounts AS
        SELECT * FROM public.%I
        WHERE deleted_at IS NULL', physical_table);

    RAISE NOTICE 'SUCCESS: Rules updated and zombies removed for %', physical_table;

END $$;

COMMIT;
