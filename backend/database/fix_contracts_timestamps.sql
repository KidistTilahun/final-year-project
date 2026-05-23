-- Fix contracts table timestamp types to match schema
-- This migration updates the contracts table to use TIMESTAMP WITHOUT TIME ZONE
-- instead of TIMESTAMP (which defaults to TIMESTAMP WITH TIME ZONE)

BEGIN;

-- Check if the contracts table exists
DO $$
BEGIN
    IF EXISTS (SELECT FROM information_schema.tables WHERE table_name = 'contracts' AND table_schema = 'public') THEN
        -- Drop the trigger temporarily
        DROP TRIGGER IF EXISTS trg_create_contract_for_new_student ON public.students;
        
        -- Drop the function temporarily
        DROP FUNCTION IF EXISTS public.create_contract_for_new_student();
        
        -- Alter the columns to use TIMESTAMP WITHOUT TIME ZONE
        ALTER TABLE public.contracts 
            ALTER COLUMN signed_at TYPE TIMESTAMP WITHOUT TIME ZONE USING signed_at::timestamp without time zone;
            
        ALTER TABLE public.contracts 
            ALTER COLUMN created_at TYPE TIMESTAMP WITHOUT TIME ZONE USING created_at::timestamp without time zone;
            
        ALTER TABLE public.contracts 
            ALTER COLUMN updated_at TYPE TIMESTAMP WITHOUT TIME ZONE USING updated_at::timestamp without time zone;
        
        -- Recreate the function with correct types
        CREATE OR REPLACE FUNCTION public.create_contract_for_new_student()
        RETURNS trigger
        LANGUAGE plpgsql
        AS $$
        DECLARE
          current_year integer;
          academic_year_text varchar(9);
        BEGIN
          current_year := EXTRACT(YEAR FROM CURRENT_DATE)::integer;
          academic_year_text := current_year::text || '/' || (current_year + 1)::text;

          INSERT INTO public.contracts (
            student_id,
            university_name,
            program,
            academic_year,
            tuition_share_percent,
            boarding_full_cost,
            signed_at,
            is_active,
            created_at,
            updated_at
          ) VALUES (
            NEW.student_id,
            'Hawassa University',
            COALESCE(NEW.department, 'Unknown Program'),
            academic_year_text,
            15.00,
            TRUE,
            NOW(),
            TRUE,
            NOW(),
            NOW()
          )
          ON CONFLICT (student_id) DO NOTHING;

          RETURN NEW;
        END;
        $$;
        
        -- Recreate the trigger
        CREATE TRIGGER trg_create_contract_for_new_student
        AFTER INSERT ON public.students
        FOR EACH ROW
        EXECUTE FUNCTION public.create_contract_for_new_student();
        
        RAISE NOTICE 'Contracts table timestamp types updated successfully';
    ELSE
        RAISE NOTICE 'Contracts table does not exist, no migration needed';
    END IF;
END $$;

COMMIT;
