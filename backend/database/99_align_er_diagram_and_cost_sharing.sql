-- Consolidation Migration: ER Diagram Alignment & Cost-Sharing Automation
-- This script combines the alignment with the provided ER diagram and the addition of cost-sharing fields (region, kebele).
-- Preserves existing features and data while introducing the new structure.

BEGIN;

-- 1. Resolve Physical Tables (Handle Supabase views if present)
CREATE OR REPLACE FUNCTION public._patch_physical_table_internal(base_name text)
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

-- 2. Extend Core Tables (users, students, debt_records, notifications)
DO $$
DECLARE
  u_table text := public._patch_physical_table_internal('users');
  s_table text := public._patch_physical_table_internal('students');
  d_table text := public._patch_physical_table_internal('debt_records');
BEGIN
  -- Extend Users
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS location VARCHAR(255)', u_table);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS phone VARCHAR(20)', u_table);

  -- Extend Students (Cost-Sharing + ER Diagram fields)
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS region VARCHAR(100)', s_table);
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS kebele VARCHAR(100)', s_table);

  -- Extend Debt Records (Link to user)
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS user_id INTEGER REFERENCES public.users(user_id) ON DELETE SET NULL', d_table);

  -- Extend Notifications
  ALTER TABLE public.app_notifications ADD COLUMN IF NOT EXISTS type VARCHAR(50);
  ALTER TABLE public.app_notifications ADD COLUMN IF NOT EXISTS delivery_status VARCHAR(50) DEFAULT 'PENDING';

  ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS type VARCHAR(50);
  ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS delivery_status VARCHAR(50) DEFAULT 'PENDING';
END $$;

-- 3. Create Role-Specific Tables
CREATE TABLE IF NOT EXISTS public.department_heads (
    dept_head_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public.users(user_id) ON DELETE CASCADE,
    dept_name VARCHAR(100),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.registrar_admins (
    admin_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public.users(user_id) ON DELETE CASCADE,
    admin_level VARCHAR(50),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.finance_office (
    finance_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public.users(user_id) ON DELETE CASCADE,
    office_location VARCHAR(255),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- 4. Create Student State Tables
CREATE TABLE IF NOT EXISTS public.withdrawn_students (
    withdrawal_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    withdrawal_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    withdrawal_reason TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.graduates (
    graduate_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    graduation_year INTEGER,
    gpa NUMERIC(3,2),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- 5. Payment Workflow Enhancement
CREATE TABLE IF NOT EXISTS public.payment_requests (
    request_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public.users(user_id) ON DELETE CASCADE,
    amount NUMERIC(12,2) NOT NULL,
    request_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    status VARCHAR(30) DEFAULT 'PENDING',
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- Add request_id to payment_history (PAYMENT in diagram)
DO $$
BEGIN
  ALTER TABLE public.payment_history ADD COLUMN IF NOT EXISTS request_id INTEGER REFERENCES public.payment_requests(request_id) ON DELETE SET NULL;
END $$;

CREATE TABLE IF NOT EXISTS public.receipts (
    receipt_id SERIAL PRIMARY KEY,
    payment_id INTEGER NOT NULL REFERENCES public.payment_history(payment_id) ON DELETE CASCADE,
    receipt_no VARCHAR(100),
    image_url TEXT,
    uploaded_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    verified BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- 6. Missing Entities: Reports and Clearance Letters
CREATE TABLE IF NOT EXISTS public.reports (
    report_id SERIAL PRIMARY KEY,
    finance_id INTEGER NOT NULL REFERENCES public.finance_office(finance_id) ON DELETE CASCADE,
    report_type VARCHAR(50),
    generated_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.clearance_letters (
    letter_id SERIAL PRIMARY KEY,
    debt_id INTEGER NOT NULL REFERENCES public.debt_records(debt_id) ON DELETE CASCADE,
    issued_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    content TEXT,
    file_url TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- 6.1 Fix unique constraints for soft-delete (hu_semester_amounts, cost_shares)
DO $$
DECLARE
    constraint_name text;
BEGIN
    -- Fix hu_semester_amounts
    SELECT conname INTO constraint_name
    FROM pg_constraint
    WHERE conrelid = 'public.hu_semester_amounts'::regclass
      AND contype = 'u';

    IF constraint_name IS NOT NULL THEN
        EXECUTE 'ALTER TABLE public.hu_semester_amounts DROP CONSTRAINT ' || constraint_name;
    END IF;

    -- Fix cost_shares
    SELECT conname INTO constraint_name
    FROM pg_constraint
    WHERE conrelid = 'public.cost_shares'::regclass
      AND contype = 'u';

    IF constraint_name IS NOT NULL THEN
        EXECUTE 'ALTER TABLE public.cost_shares DROP CONSTRAINT ' || constraint_name;
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_semester_amounts_active
ON public.hu_semester_amounts (academic_year, campus, program_type)
WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX IF NOT EXISTS uq_cost_shares_active
ON public.cost_shares (program, academic_year)
WHERE (deleted_at IS NULL);

-- 6.2 Ensure public views exist
CREATE OR REPLACE VIEW public.semester_amounts AS
SELECT * FROM public.hu_semester_amounts
WHERE deleted_at IS NULL;


-- 7. Initial Data Migration & Sync

-- Populate roles
INSERT INTO public.department_heads (user_id, dept_name)
SELECT user_id, department FROM public.users
WHERE UPPER(role) IN ('DEPARTMENT_HEAD', 'DEPT_HEAD')
ON CONFLICT DO NOTHING;

INSERT INTO public.registrar_admins (user_id, admin_level)
SELECT user_id, role FROM public.users
WHERE UPPER(role) IN ('REGISTRAR', 'REGISTRAR_ADMIN')
ON CONFLICT DO NOTHING;

INSERT INTO public.finance_office (user_id, office_location)
SELECT user_id, department FROM public.users
WHERE UPPER(role) IN ('FINANCE', 'FINANCE_OFFICER')
ON CONFLICT DO NOTHING;

-- Sync phone in users from students
DO $$
DECLARE
  user_t text := public._patch_physical_table_internal('users');
  student_t text := public._patch_physical_table_internal('students');
BEGIN
  EXECUTE format('UPDATE public.%I u SET phone = s.phone FROM public.%I s WHERE u.user_id = s.user_id AND u.phone IS NULL AND s.phone IS NOT NULL', user_t, student_t);
END $$;

-- Populate state tables
INSERT INTO public.withdrawn_students (student_id, withdrawal_date)
SELECT student_id, COALESCE(withdrawal_requested_at, NOW())
FROM public.students
WHERE UPPER(enrollment_status) = 'WITHDRAWN'
ON CONFLICT DO NOTHING;

INSERT INTO public.graduates (student_id, graduation_year)
SELECT student_id, EXTRACT(YEAR FROM COALESCE(graduation_date, NOW()))::integer
FROM public.students
WHERE UPPER(enrollment_status) = 'GRADUATED'
ON CONFLICT DO NOTHING;

-- Sync user_id in debt_records
DO $$
DECLARE
  debt_t text := public._patch_physical_table_internal('debt_records');
  student_t text := public._patch_physical_table_internal('students');
BEGIN
  EXECUTE format('UPDATE public.%I dr SET user_id = s.user_id FROM public.%I s WHERE dr.student_id = s.student_id AND dr.user_id IS NULL AND s.user_id IS NOT NULL', debt_t, student_t);
END $$;

-- 8. Cleanup Helpers
DROP FUNCTION IF EXISTS public._patch_physical_table_internal(text);

COMMIT;
