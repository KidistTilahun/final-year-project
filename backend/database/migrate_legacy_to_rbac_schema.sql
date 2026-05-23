-- Single upgrade migration for legacy dumps -> current RBAC/registrar/department flows.
-- Safe to run multiple times.

BEGIN;

-- -----------------------------------------------------------------------------
-- USERS: RBAC columns and constraints
-- -----------------------------------------------------------------------------
ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS department VARCHAR(100),
  ADD COLUMN IF NOT EXISTS fcm_token TEXT;

-- If role is missing on some legacy tables, add it; otherwise normalize existing values.
ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS role VARCHAR(50) NOT NULL DEFAULT 'STUDENT';

UPDATE public.users
SET role = CASE
  WHEN role IS NULL OR BTRIM(role) = '' THEN 'STUDENT'
  WHEN UPPER(BTRIM(role)) = 'REGISTRAR_ADMIN' THEN 'ADMIN'
  WHEN UPPER(BTRIM(role)) = 'DEPT_HEAD' THEN 'DEPARTMENT_HEAD'
  WHEN UPPER(BTRIM(role)) = 'FINANCE' THEN 'FINANCE_OFFICER'
  WHEN UPPER(BTRIM(role)) IN ('ADMIN', 'FINANCE_OFFICER', 'REGISTRAR', 'DEPARTMENT_HEAD', 'STUDENT') THEN UPPER(BTRIM(role))
  ELSE UPPER(BTRIM(role))
END;

ALTER TABLE public.users
  ALTER COLUMN role SET DEFAULT 'STUDENT';

-- Replace legacy role check with one compatible with old and new role literals.
ALTER TABLE public.users
  DROP CONSTRAINT IF EXISTS users_role_check;

ALTER TABLE public.users
  ADD CONSTRAINT users_role_check CHECK (
    UPPER(role) = ANY (
      ARRAY[
        'STUDENT',
        'FINANCE',
        'FINANCE_OFFICER',
        'REGISTRAR',
        'REGISTRAR_ADMIN',
        'DEPARTMENT_HEAD',
        'DEPT_HEAD',
        'ADMIN',
        'ADMINISTRATOR',
        'SUPER_ADMIN'
      ]
    )
  );

CREATE INDEX IF NOT EXISTS idx_users_role ON public.users (role);
CREATE INDEX IF NOT EXISTS idx_users_department ON public.users (department);

-- -----------------------------------------------------------------------------
-- STUDENTS: columns required by registrar/department/graduate/ERCA routes
-- -----------------------------------------------------------------------------
ALTER TABLE public.students
  ADD COLUMN IF NOT EXISTS full_name VARCHAR(255),
  ADD COLUMN IF NOT EXISTS email VARCHAR(255),
  ADD COLUMN IF NOT EXISTS campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus',
  ADD COLUMN IF NOT EXISTS credit_load NUMERIC(6,2),
  ADD COLUMN IF NOT EXISTS clearance_status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  ADD COLUMN IF NOT EXISTS graduation_date DATE,
  ADD COLUMN IF NOT EXISTS repayment_start_date TIMESTAMP WITHOUT TIME ZONE,
  ADD COLUMN IF NOT EXISTS phone VARCHAR(20),
  ADD COLUMN IF NOT EXISTS tin VARCHAR(50),
  ADD COLUMN IF NOT EXISTS enrollment_year INTEGER,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();

-- Backfill from users when student-level identity fields are missing.
UPDATE public.students s
SET
  full_name = COALESCE(NULLIF(BTRIM(s.full_name), ''), u.full_name),
  email = COALESCE(NULLIF(BTRIM(s.email), ''), u.email)
FROM public.users u
WHERE s.user_id = u.user_id
  AND (
    s.full_name IS NULL OR BTRIM(s.full_name) = ''
    OR s.email IS NULL OR BTRIM(s.email) = ''
  );

-- Sensible defaults for legacy rows.
UPDATE public.students
SET
  clearance_status = COALESCE(NULLIF(UPPER(BTRIM(clearance_status)), ''), 'PENDING'),
  campus = COALESCE(NULLIF(BTRIM(campus), ''), 'Main Campus'),
  updated_at = COALESCE(updated_at, NOW())
WHERE
  clearance_status IS NULL
  OR BTRIM(clearance_status) = ''
  OR campus IS NULL
  OR BTRIM(campus) = ''
  OR updated_at IS NULL;

-- Keep enrollment_year in sync when only batch_year exists.
UPDATE public.students
SET enrollment_year = batch_year
WHERE enrollment_year IS NULL
  AND batch_year IS NOT NULL;

-- Enforce clearance values expected by registrar/admin endpoints.
ALTER TABLE public.students
  DROP CONSTRAINT IF EXISTS students_clearance_status_check;

ALTER TABLE public.students
  ADD CONSTRAINT students_clearance_status_check CHECK (
    UPPER(clearance_status) = ANY (ARRAY['PENDING', 'CLEARED', 'WAIVED'])
  );

CREATE INDEX IF NOT EXISTS idx_students_department ON public.students (department);
CREATE INDEX IF NOT EXISTS idx_students_clearance_status ON public.students (clearance_status);
CREATE INDEX IF NOT EXISTS idx_students_repayment_start_date ON public.students (repayment_start_date);

-- -----------------------------------------------------------------------------
-- CONTRACTS: Ensure table exists with correct schema and trigger
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.contracts (
  contract_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
  CONSTRAINT contracts_student_id_key UNIQUE (student_id),
  university_name VARCHAR(100) NOT NULL DEFAULT 'Hawassa University',
  program VARCHAR(100) NOT NULL,
  academic_year VARCHAR(9) NOT NULL,
  tuition_share_percent NUMERIC(5,2) NOT NULL DEFAULT 15.00,
  boarding_full_cost BOOLEAN NOT NULL DEFAULT TRUE,
  signed_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_contracts_student_id ON public.contracts(student_id);

-- Fix timestamp types if they were created incorrectly
DO $$
BEGIN
  IF EXISTS (SELECT FROM information_schema.columns WHERE table_name = 'contracts' AND table_schema = 'public' AND column_name = 'signed_at' AND data_type = 'timestamp with time zone') THEN
    ALTER TABLE public.contracts ALTER COLUMN signed_at TYPE TIMESTAMP WITHOUT TIME ZONE USING signed_at::timestamp without time zone;
  END IF;
  
  IF EXISTS (SELECT FROM information_schema.columns WHERE table_name = 'contracts' AND table_schema = 'public' AND column_name = 'created_at' AND data_type = 'timestamp with time zone') THEN
    ALTER TABLE public.contracts ALTER COLUMN created_at TYPE TIMESTAMP WITHOUT TIME ZONE USING created_at::timestamp without time zone;
  END IF;
  
  IF EXISTS (SELECT FROM information_schema.columns WHERE table_name = 'contracts' AND table_schema = 'public' AND column_name = 'updated_at' AND data_type = 'timestamp with time zone') THEN
    ALTER TABLE public.contracts ALTER COLUMN updated_at TYPE TIMESTAMP WITHOUT TIME ZONE USING updated_at::timestamp without time zone;
  END IF;
END $$;

-- Create or replace the trigger function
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

-- Drop and recreate the trigger
DROP TRIGGER IF EXISTS trg_create_contract_for_new_student ON public.students;

CREATE TRIGGER trg_create_contract_for_new_student
AFTER INSERT ON public.students
FOR EACH ROW
EXECUTE FUNCTION public.create_contract_for_new_student();

COMMIT;
