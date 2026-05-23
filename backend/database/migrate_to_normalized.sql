-- Migration Script: Normalize Student Table
-- This script migrates existing data from the old students table to the new normalized structure
-- Run this script in a transaction to ensure data integrity

BEGIN;

-- Step 1: Create backup of old students table
CREATE TABLE IF NOT EXISTS public.students_backup AS
SELECT * FROM public.students;

-- Step 2: Create reference tables and insert default data
-- (These are already in normalized_schema.sql, but we'll ensure they exist)

-- Departments
CREATE TABLE IF NOT EXISTS public.departments (
  department_id SERIAL PRIMARY KEY,
  department_name VARCHAR(100) NOT NULL UNIQUE,
  department_code VARCHAR(20) NOT NULL UNIQUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

INSERT INTO public.departments (department_name, department_code) VALUES
  ('Computer Science', 'CS'),
  ('Information Systems', 'IS'),
  ('Software Engineering', 'SE'),
  ('Electrical Engineering', 'EE'),
  ('Civil Engineering', 'CE'),
  ('Mechanical Engineering', 'ME'),
  ('Architecture', 'ARCH'),
  ('Business Administration', 'BA'),
  ('Economics', 'ECO'),
  ('Unknown', 'UNK')
ON CONFLICT (department_code) DO NOTHING;

-- Campuses
CREATE TABLE IF NOT EXISTS public.campuses (
  campus_id SERIAL PRIMARY KEY,
  campus_name VARCHAR(100) NOT NULL UNIQUE,
  campus_code VARCHAR(20) NOT NULL UNIQUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

INSERT INTO public.campuses (campus_name, campus_code) VALUES
  ('Main Campus', 'MAIN'),
  ('Hossana Campus', 'HOS'),
  ('Wondo Genet Campus', 'WON'),
  ('Awassa Campus', 'AWA')
ON CONFLICT (campus_code) DO NOTHING;

-- Enrollment statuses
CREATE TABLE IF NOT EXISTS public.enrollment_statuses (
  status_id SERIAL PRIMARY KEY,
  status_name VARCHAR(50) NOT NULL UNIQUE,
  status_description TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

INSERT INTO public.enrollment_statuses (status_name, status_description) VALUES
  ('ACTIVE', 'Student is currently enrolled'),
  ('WITHDRAWN', 'Student has withdrawn from the program'),
  ('GRADUATED', 'Student has graduated'),
  ('SUSPENDED', 'Student is temporarily suspended'),
  ('ON_LEAVE', 'Student is on leave of absence')
ON CONFLICT (status_name) DO NOTHING;

-- Payment models
CREATE TABLE IF NOT EXISTS public.payment_models (
  model_id SERIAL PRIMARY KEY,
  model_name VARCHAR(50) NOT NULL UNIQUE,
  model_description TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

INSERT INTO public.payment_models (model_name, model_description) VALUES
  ('pre_payment', 'Full payment before enrollment'),
  ('post_graduation', 'Payment after graduation'),
  ('hybrid', 'Mixed payment model')
ON CONFLICT (model_name) DO NOTHING;

-- Living arrangements
CREATE TABLE IF NOT EXISTS public.living_arrangements (
  arrangement_id SERIAL PRIMARY KEY,
  arrangement_name VARCHAR(50) NOT NULL UNIQUE,
  arrangement_description TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

INSERT INTO public.living_arrangements (arrangement_name, arrangement_description) VALUES
  ('On-Campus', 'Student lives on campus'),
  ('Off-Campus', 'Student lives off campus'),
  ('With Parents', 'Student lives with parents'),
  ('Unknown', 'Living arrangement not specified')
ON CONFLICT (arrangement_name) DO NOTHING;

-- Step 3: Create new normalized student tables

-- Core students table
CREATE TABLE IF NOT EXISTS public.students_new (
  student_id SERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES public.users(user_id) ON DELETE SET NULL,
  student_number VARCHAR(50) UNIQUE NOT NULL,
  department_id INTEGER REFERENCES public.departments(department_id) ON DELETE SET NULL,
  campus_id INTEGER REFERENCES public.campuses(campus_id) ON DELETE SET NULL,
  enrollment_year INTEGER,
  batch_year INTEGER,
  enrollment_date TIMESTAMP WITHOUT TIME ZONE,
  enrollment_status_id INTEGER REFERENCES public.enrollment_statuses(status_id) ON DELETE SET NULL,
  preparatory_school VARCHAR(150),
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_students_new_user_id ON public.students_new (user_id);
CREATE INDEX IF NOT EXISTS idx_students_new_department_id ON public.students_new (department_id);
CREATE INDEX IF NOT EXISTS idx_students_new_campus_id ON public.students_new (campus_id);
CREATE INDEX IF NOT EXISTS idx_students_new_enrollment_status_id ON public.students_new (enrollment_status_id);

-- Student contact info
CREATE TABLE IF NOT EXISTS public.student_contact_info (
  contact_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students_new(student_id) ON DELETE CASCADE,
  phone VARCHAR(20),
  tin VARCHAR(50),
  living_arrangement_id INTEGER REFERENCES public.living_arrangements(arrangement_id) ON DELETE SET NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_contact UNIQUE (student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_contact_info_student_id ON public.student_contact_info (student_id);

-- Student academic info
CREATE TABLE IF NOT EXISTS public.student_academic_info (
  academic_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students_new(student_id) ON DELETE CASCADE,
  credit_load NUMERIC(6,2),
  credits_registered INTEGER,
  graduation_date DATE,
  repayment_start_date TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_academic UNIQUE (student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_academic_info_student_id ON public.student_academic_info (student_id);

-- Student clearance
CREATE TABLE IF NOT EXISTS public.student_clearance (
  clearance_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students_new(student_id) ON DELETE CASCADE,
  clearance_status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  department_clearance VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  cost_sharing_statement_accepted BOOLEAN DEFAULT FALSE,
  cost_sharing_accepted_date TIMESTAMP WITHOUT TIME ZONE,
  cost_sharing_statement_generated_date TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_clearance UNIQUE (student_id),
  CONSTRAINT student_clearance_status_check CHECK (
    UPPER(clearance_status) = ANY (ARRAY['PENDING', 'CLEARED', 'WAIVED'])
  ),
  CONSTRAINT student_department_clearance_check CHECK (
    UPPER(department_clearance) = ANY (ARRAY['PENDING', 'APPROVED', 'REJECTED'])
  )
);

CREATE INDEX IF NOT EXISTS idx_student_clearance_student_id ON public.student_clearance (student_id);

-- Student withdrawal
CREATE TABLE IF NOT EXISTS public.student_withdrawal (
  withdrawal_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students_new(student_id) ON DELETE CASCADE,
  withdrawal_requested_at TIMESTAMP WITHOUT TIME ZONE,
  department_withdrawal_approved BOOLEAN DEFAULT NULL,
  finance_withdrawal_approved BOOLEAN DEFAULT NULL,
  registrar_withdrawal_processed BOOLEAN DEFAULT FALSE,
  withdrawal_status VARCHAR(50) DEFAULT NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_withdrawal UNIQUE (student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_withdrawal_student_id ON public.student_withdrawal (student_id);

-- Student payment preferences
CREATE TABLE IF NOT EXISTS public.student_payment_preferences (
  preference_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students_new(student_id) ON DELETE CASCADE,
  payment_model_id INTEGER REFERENCES public.payment_models(model_id) ON DELETE SET NULL,
  tuition_share_percent NUMERIC(5,2) DEFAULT 15.00,
  pre_payment_amount DECIMAL(10,2) DEFAULT 0.00,
  pre_payment_date TIMESTAMP WITHOUT TIME ZONE,
  pre_payment_clearance BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_payment_preferences UNIQUE (student_id),
  CONSTRAINT student_tuition_share_percent_check CHECK (
    tuition_share_percent IS NULL OR (tuition_share_percent >= 0 AND tuition_share_percent <= 100)
  )
);

CREATE INDEX IF NOT EXISTS idx_student_payment_preferences_student_id ON public.student_payment_preferences (student_id);

-- Step 4: Migrate data from old students table to new normalized tables

-- Helper function to get or create department
CREATE OR REPLACE FUNCTION public.get_or_create_department(dept_name VARCHAR)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
  dept_id INTEGER;
  dept_code VARCHAR(20);
BEGIN
  SELECT department_id INTO dept_id
  FROM public.departments
  WHERE department_name = dept_name
  LIMIT 1;
  
  IF dept_id IS NULL THEN
    dept_code := UPPER(SUBSTRING(dept_name, 1, 3));
    INSERT INTO public.departments (department_name, department_code)
    VALUES (dept_name, dept_code)
    RETURNING department_id INTO dept_id;
  END IF;
  
  RETURN dept_id;
END;
$$;

-- Helper function to get or create campus
CREATE OR REPLACE FUNCTION public.get_or_create_campus(campus_name VARCHAR)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
  campus_id INTEGER;
  campus_code VARCHAR(20);
BEGIN
  SELECT campus_id INTO campus_id
  FROM public.campuses
  WHERE campus_name = campus_name
  LIMIT 1;
  
  IF campus_id IS NULL THEN
    campus_code := UPPER(SUBSTRING(campus_name, 1, 3));
    INSERT INTO public.campuses (campus_name, campus_code)
    VALUES (campus_name, campus_code)
    RETURNING campus_id INTO campus_id;
  END IF;
  
  RETURN campus_id;
END;
$$;

-- Helper function to get enrollment status
CREATE OR REPLACE FUNCTION public.get_enrollment_status(status_name VARCHAR)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
  status_id INTEGER;
BEGIN
  SELECT status_id INTO status_id
  FROM public.enrollment_statuses
  WHERE status_name = UPPER(status_name)
  LIMIT 1;
  
  RETURN status_id;
END;
$$;

-- Helper function to get payment model
CREATE OR REPLACE FUNCTION public.get_payment_model(model_name VARCHAR)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
  model_id INTEGER;
BEGIN
  SELECT model_id INTO model_id
  FROM public.payment_models
  WHERE model_name = LOWER(model_name)
  LIMIT 1;
  
  RETURN model_id;
END;
$$;

-- Helper function to get living arrangement
CREATE OR REPLACE FUNCTION public.get_living_arrangement(arrangement_name VARCHAR)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
  arrangement_id INTEGER;
BEGIN
  SELECT arrangement_id INTO arrangement_id
  FROM public.living_arrangements
  WHERE arrangement_name = arrangement_name
  LIMIT 1;
  
  IF arrangement_id IS NULL THEN
    arrangement_id := (SELECT arrangement_id FROM public.living_arrangements WHERE arrangement_name = 'Unknown' LIMIT 1);
  END IF;
  
  RETURN arrangement_id;
END;
$$;

-- Migrate core student data
INSERT INTO public.students_new (
  student_id,
  user_id,
  student_number,
  department_id,
  campus_id,
  enrollment_year,
  batch_year,
  enrollment_date,
  enrollment_status_id,
  preparatory_school,
  created_at,
  updated_at
)
SELECT 
  s.student_id,
  s.user_id,
  s.student_number,
  public.get_or_create_department(s.department),
  public.get_or_create_campus(s.campus),
  s.enrollment_year,
  s.batch_year,
  s.enrollment_date,
  public.get_enrollment_status(s.enrollment_status),
  s.preparatory_school,
  s.created_at,
  s.updated_at
FROM public.students s
ON CONFLICT (student_id) DO NOTHING;

-- Migrate contact info
INSERT INTO public.student_contact_info (
  student_id,
  phone,
  tin,
  living_arrangement_id,
  created_at,
  updated_at
)
SELECT 
  s.student_id,
  s.phone,
  s.tin,
  public.get_living_arrangement(s.living_arrangement),
  s.created_at,
  s.updated_at
FROM public.students s
WHERE s.student_id IN (SELECT student_id FROM public.students_new)
ON CONFLICT (student_id) DO NOTHING;

-- Migrate academic info
INSERT INTO public.student_academic_info (
  student_id,
  credit_load,
  credits_registered,
  graduation_date,
  repayment_start_date,
  created_at,
  updated_at
)
SELECT 
  s.student_id,
  s.credit_load,
  s.credits_registered,
  s.graduation_date,
  s.repayment_start_date,
  s.created_at,
  s.updated_at
FROM public.students s
WHERE s.student_id IN (SELECT student_id FROM public.students_new)
ON CONFLICT (student_id) DO NOTHING;

-- Migrate clearance info
INSERT INTO public.student_clearance (
  student_id,
  clearance_status,
  department_clearance,
  cost_sharing_statement_accepted,
  cost_sharing_accepted_date,
  cost_sharing_statement_generated_date,
  created_at,
  updated_at
)
SELECT 
  s.student_id,
  s.clearance_status,
  s.department_clearance,
  s.cost_sharing_statement_accepted,
  s.cost_sharing_accepted_date,
  s.cost_sharing_statement_generated_date,
  s.created_at,
  s.updated_at
FROM public.students s
WHERE s.student_id IN (SELECT student_id FROM public.students_new)
ON CONFLICT (student_id) DO NOTHING;

-- Migrate withdrawal info
INSERT INTO public.student_withdrawal (
  student_id,
  withdrawal_requested_at,
  department_withdrawal_approved,
  finance_withdrawal_approved,
  registrar_withdrawal_processed,
  withdrawal_status,
  created_at,
  updated_at
)
SELECT 
  s.student_id,
  s.withdrawal_requested_at,
  s.department_withdrawal_approved,
  s.finance_withdrawal_approved,
  s.registrar_withdrawal_processed,
  s.withdrawal_status,
  s.created_at,
  s.updated_at
FROM public.students s
WHERE s.student_id IN (SELECT student_id FROM public.students_new)
ON CONFLICT (student_id) DO NOTHING;

-- Migrate payment preferences
INSERT INTO public.student_payment_preferences (
  student_id,
  payment_model_id,
  tuition_share_percent,
  pre_payment_amount,
  pre_payment_date,
  pre_payment_clearance,
  created_at,
  updated_at
)
SELECT 
  s.student_id,
  public.get_payment_model(s.payment_model),
  s.tuition_share_percent,
  s.pre_payment_amount,
  s.pre_payment_date,
  s.pre_payment_clearance,
  s.created_at,
  s.updated_at
FROM public.students s
WHERE s.student_id IN (SELECT student_id FROM public.students_new)
ON CONFLICT (student_id) DO NOTHING;

-- Step 5: Update foreign keys in dependent tables

-- Update debt_records
ALTER TABLE public.debt_records 
DROP CONSTRAINT debt_records_student_id_fkey;

ALTER TABLE public.debt_records 
ADD CONSTRAINT debt_records_student_id_fkey 
FOREIGN KEY (student_id) REFERENCES public.students_new(student_id) ON DELETE CASCADE;

-- Update payment_history
ALTER TABLE public.payment_history 
DROP CONSTRAINT payment_history_student_id_fkey;

ALTER TABLE public.payment_history 
ADD CONSTRAINT payment_history_student_id_fkey 
FOREIGN KEY (student_id) REFERENCES public.students_new(student_id) ON DELETE SET NULL;

-- Update contracts
ALTER TABLE public.contracts 
DROP CONSTRAINT contracts_student_id_fkey;

ALTER TABLE public.contracts 
ADD CONSTRAINT contracts_student_id_fkey 
FOREIGN KEY (student_id) REFERENCES public.students_new(student_id) ON DELETE CASCADE;

-- Update historical_payments
ALTER TABLE public.historical_payments 
DROP CONSTRAINT historical_payments_student_id_fkey;

ALTER TABLE public.historical_payments 
ADD CONSTRAINT historical_payments_student_id_fkey 
FOREIGN KEY (student_id) REFERENCES public.students_new(student_id) ON DELETE CASCADE;

-- Update cost_sharing_statement_audit
ALTER TABLE public.cost_sharing_statement_audit 
DROP CONSTRAINT cost_sharing_statement_audit_student_id_fkey;

ALTER TABLE public.cost_sharing_statement_audit 
ADD CONSTRAINT cost_sharing_statement_audit_student_id_fkey 
FOREIGN KEY (student_id) REFERENCES public.students_new(student_id) ON DELETE CASCADE;

-- Step 6: Drop old students table and rename new one
DROP TABLE public.students CASCADE;

ALTER TABLE public.students_new RENAME TO students;

-- Step 7: Create view for backward compatibility
CREATE OR REPLACE VIEW public.students_view AS
SELECT 
  s.student_id,
  s.user_id,
  s.student_number,
  u.full_name,
  u.email,
  sci.phone,
  sci.tin,
  d.department_name AS department,
  c.campus_name AS campus,
  la.arrangement_name AS living_arrangement,
  s.enrollment_year,
  s.batch_year,
  s.enrollment_date,
  es.status_name AS enrollment_status,
  sc.clearance_status,
  sc.department_clearance,
  sai.credit_load,
  sai.credits_registered,
  spp.tuition_share_percent,
  pm.model_name AS payment_model,
  spp.pre_payment_amount,
  spp.pre_payment_date,
  spp.pre_payment_clearance,
  sai.graduation_date,
  sai.repayment_start_date,
  sw.withdrawal_requested_at,
  sw.department_withdrawal_approved,
  sw.finance_withdrawal_approved,
  sw.registrar_withdrawal_processed,
  sw.withdrawal_status,
  s.preparatory_school,
  sc.cost_sharing_statement_accepted,
  sc.cost_sharing_accepted_date,
  sc.cost_sharing_statement_generated_date,
  s.created_at,
  s.updated_at
FROM public.students s
LEFT JOIN public.users u ON s.user_id = u.user_id
LEFT JOIN public.departments d ON s.department_id = d.department_id
LEFT JOIN public.campuses c ON s.campus_id = c.campus_id
LEFT JOIN public.enrollment_statuses es ON s.enrollment_status_id = es.status_id
LEFT JOIN public.student_contact_info sci ON s.student_id = sci.student_id
LEFT JOIN public.living_arrangements la ON sci.living_arrangement_id = la.arrangement_id
LEFT JOIN public.student_academic_info sai ON s.student_id = sai.academic_id
LEFT JOIN public.student_clearance sc ON s.student_id = sc.clearance_id
LEFT JOIN public.student_withdrawal sw ON s.student_id = sw.withdrawal_id
LEFT JOIN public.student_payment_preferences spp ON s.student_id = spp.preference_id
LEFT JOIN public.payment_models pm ON spp.payment_model_id = pm.model_id;

-- Step 8: Recreate triggers for the new schema

-- Trigger to create related records when a student is inserted
CREATE OR REPLACE FUNCTION public.create_student_related_records()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  -- Create contact info record
  INSERT INTO public.student_contact_info (student_id)
  VALUES (NEW.student_id)
  ON CONFLICT (student_id) DO NOTHING;
  
  -- Create academic info record
  INSERT INTO public.student_academic_info (student_id)
  VALUES (NEW.student_id)
  ON CONFLICT (student_id) DO NOTHING;
  
  -- Create clearance record
  INSERT INTO public.student_clearance (student_id)
  VALUES (NEW.student_id)
  ON CONFLICT (student_id) DO NOTHING;
  
  -- Create withdrawal record
  INSERT INTO public.student_withdrawal (student_id)
  VALUES (NEW.student_id)
  ON CONFLICT (student_id) DO NOTHING;
  
  -- Create payment preferences record with default values
  INSERT INTO public.student_payment_preferences (student_id, payment_model_id, tuition_share_percent)
  SELECT NEW.student_id, model_id, 15.00
  FROM public.payment_models
  WHERE model_name = 'post_graduation'
  LIMIT 1
  ON CONFLICT (student_id) DO NOTHING;
  
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_create_student_related_records ON public.students;

CREATE TRIGGER trg_create_student_related_records
AFTER INSERT ON public.students
FOR EACH ROW
EXECUTE FUNCTION public.create_student_related_records();

-- Trigger to update contract creation to work with normalized schema
CREATE OR REPLACE FUNCTION public.create_contract_for_new_student_normalized()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  current_year integer;
  academic_year_text varchar(9);
  department_name varchar(100);
BEGIN
  current_year := EXTRACT(YEAR FROM CURRENT_DATE)::integer;
  academic_year_text := current_year::text || '/' || (current_year + 1)::text;
  
  -- Get department name
  SELECT d.department_name INTO department_name
  FROM public.departments d
  WHERE d.department_id = NEW.department_id;
  
  IF department_name IS NULL THEN
    department_name := 'Unknown Program';
  END IF;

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
    department_name,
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

DROP TRIGGER IF EXISTS trg_create_contract_for_new_student ON public.students;

CREATE TRIGGER trg_create_contract_for_new_student
AFTER INSERT ON public.students
FOR EACH ROW
EXECUTE FUNCTION public.create_contract_for_new_student_normalized();

-- Step 9: Update indexes for the new schema
CREATE INDEX IF NOT EXISTS idx_students_department_id ON public.students (department_id);
CREATE INDEX IF NOT EXISTS idx_students_campus_id ON public.students (campus_id);
CREATE INDEX IF NOT EXISTS idx_students_enrollment_status_id ON public.students (enrollment_status_id);
CREATE INDEX IF NOT EXISTS idx_students_enrollment_year ON public.students (enrollment_year);
CREATE INDEX IF NOT EXISTS idx_students_batch_year ON public.students (batch_year);

-- Step 10: Clean up helper functions (optional - keep them for future use)
-- DROP FUNCTION IF EXISTS public.get_or_create_department(VARCHAR);
-- DROP FUNCTION IF EXISTS public.get_or_create_campus(VARCHAR);
-- DROP FUNCTION IF EXISTS public.get_enrollment_status(VARCHAR);
-- DROP FUNCTION IF EXISTS public.get_payment_model(VARCHAR);
-- DROP FUNCTION IF EXISTS public.get_living_arrangement(VARCHAR);

COMMIT;

-- Verification query (run after migration to verify data integrity)
-- SELECT COUNT(*) as total_students FROM public.students;
-- SELECT COUNT(*) as total_contact_info FROM public.student_contact_info;
-- SELECT COUNT(*) as total_academic_info FROM public.student_academic_info;
-- SELECT COUNT(*) as total_clearance FROM public.student_clearance;
-- SELECT COUNT(*) as total_withdrawal FROM public.student_withdrawal;
-- SELECT COUNT(*) as total_payment_preferences FROM public.student_payment_preferences;
