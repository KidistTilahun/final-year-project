-- Normalized Database Schema for HU Student Debt Management
-- This schema normalizes the student table and related tables
-- Following 3NF (Third Normal Form) principles

BEGIN;

-- ---------------------------------------------------------------------------
-- Reference Tables (Lookup Tables)
-- ---------------------------------------------------------------------------

-- Departments reference table
CREATE TABLE IF NOT EXISTS public.departments (
  department_id SERIAL PRIMARY KEY,
  department_name VARCHAR(100) NOT NULL UNIQUE,
  department_code VARCHAR(20) NOT NULL UNIQUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- Campuses reference table
CREATE TABLE IF NOT EXISTS public.campuses (
  campus_id SERIAL PRIMARY KEY,
  campus_name VARCHAR(100) NOT NULL UNIQUE,
  campus_code VARCHAR(20) NOT NULL UNIQUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- Enrollment statuses reference table
CREATE TABLE IF NOT EXISTS public.enrollment_statuses (
  status_id SERIAL PRIMARY KEY,
  status_name VARCHAR(50) NOT NULL UNIQUE,
  status_description TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- Payment models reference table
CREATE TABLE IF NOT EXISTS public.payment_models (
  model_id SERIAL PRIMARY KEY,
  model_name VARCHAR(50) NOT NULL UNIQUE,
  model_description TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- Living arrangements reference table
CREATE TABLE IF NOT EXISTS public.living_arrangements (
  arrangement_id SERIAL PRIMARY KEY,
  arrangement_name VARCHAR(50) NOT NULL UNIQUE,
  arrangement_description TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- Insert default reference data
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

INSERT INTO public.campuses (campus_name, campus_code) VALUES
  ('Main Campus', 'MAIN'),
  ('Hossana Campus', 'HOS'),
  ('Wondo Genet Campus', 'WON'),
  ('Awassa Campus', 'AWA')
ON CONFLICT (campus_code) DO NOTHING;

INSERT INTO public.enrollment_statuses (status_name, status_description) VALUES
  ('ACTIVE', 'Student is currently enrolled'),
  ('WITHDRAWN', 'Student has withdrawn from the program'),
  ('GRADUATED', 'Student has graduated'),
  ('SUSPENDED', 'Student is temporarily suspended'),
  ('ON_LEAVE', 'Student is on leave of absence')
ON CONFLICT (status_name) DO NOTHING;

INSERT INTO public.payment_models (model_name, model_description) VALUES
  ('pre_payment', 'Full payment before enrollment'),
  ('post_graduation', 'Payment after graduation'),
  ('hybrid', 'Mixed payment model')
ON CONFLICT (model_name) DO NOTHING;

INSERT INTO public.living_arrangements (arrangement_name, arrangement_description) VALUES
  ('On-Campus', 'Student lives on campus'),
  ('Off-Campus', 'Student lives off campus'),
  ('With Parents', 'Student lives with parents'),
  ('Unknown', 'Living arrangement not specified')
ON CONFLICT (arrangement_name) DO NOTHING;

-- ---------------------------------------------------------------------------
-- Core Student Table (Normalized)
-- ---------------------------------------------------------------------------

-- Drop old students table if it exists (for fresh deployment)
-- DROP TABLE IF EXISTS public.students CASCADE;

CREATE TABLE IF NOT EXISTS public.students (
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
  deleted_at TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_students_user_id ON public.students (user_id);
CREATE INDEX IF NOT EXISTS idx_students_department_id ON public.students (department_id);
CREATE INDEX IF NOT EXISTS idx_students_campus_id ON public.students (campus_id);
CREATE INDEX IF NOT EXISTS idx_students_enrollment_status_id ON public.students (enrollment_status_id);
CREATE INDEX IF NOT EXISTS idx_students_enrollment_year ON public.students (enrollment_year);
CREATE INDEX IF NOT EXISTS idx_students_batch_year ON public.students (batch_year);

-- ---------------------------------------------------------------------------
-- Student Contact Information
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.student_contact_info (
  contact_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
  phone VARCHAR(20),
  tin VARCHAR(50),
  living_arrangement_id INTEGER REFERENCES public.living_arrangements(arrangement_id) ON DELETE SET NULL,
  deleted_at TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_contact UNIQUE (student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_contact_info_student_id ON public.student_contact_info (student_id);

-- ---------------------------------------------------------------------------
-- Student Academic Information
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.student_academic_info (
  academic_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
  credit_load NUMERIC(6,2),
  credits_registered INTEGER,
  graduation_date DATE,
  repayment_start_date TIMESTAMP WITHOUT TIME ZONE,
  deleted_at TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_academic UNIQUE (student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_academic_info_student_id ON public.student_academic_info (student_id);
CREATE INDEX IF NOT EXISTS idx_student_academic_info_graduation_date ON public.student_academic_info (graduation_date);
CREATE INDEX IF NOT EXISTS idx_student_academic_info_repayment_start_date ON public.student_academic_info (repayment_start_date);

-- ---------------------------------------------------------------------------
-- Student Clearance Information
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.student_clearance (
  clearance_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
  clearance_status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  department_clearance VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  cost_sharing_statement_accepted BOOLEAN DEFAULT FALSE,
  cost_sharing_accepted_date TIMESTAMP WITHOUT TIME ZONE,
  cost_sharing_statement_generated_date TIMESTAMP WITHOUT TIME ZONE,
  deleted_at TIMESTAMP WITHOUT TIME ZONE,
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
CREATE INDEX IF NOT EXISTS idx_student_clearance_clearance_status ON public.student_clearance (clearance_status);
CREATE INDEX IF NOT EXISTS idx_student_clearance_department_clearance ON public.student_clearance (department_clearance);

-- ---------------------------------------------------------------------------
-- Student Withdrawal Information
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.student_withdrawal (
  withdrawal_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
  withdrawal_requested_at TIMESTAMP WITHOUT TIME ZONE,
  department_withdrawal_approved BOOLEAN DEFAULT NULL,
  finance_withdrawal_approved BOOLEAN DEFAULT NULL,
  registrar_withdrawal_processed BOOLEAN DEFAULT FALSE,
  withdrawal_status VARCHAR(50) DEFAULT NULL,
  deleted_at TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_withdrawal UNIQUE (student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_withdrawal_student_id ON public.student_withdrawal (student_id);
CREATE INDEX IF NOT EXISTS idx_student_withdrawal_requested_at ON public.student_withdrawal (withdrawal_requested_at);
CREATE INDEX IF NOT EXISTS idx_student_withdrawal_registrar_processed ON public.student_withdrawal (registrar_withdrawal_processed);

-- ---------------------------------------------------------------------------
-- Student Payment Preferences
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.student_payment_preferences (
  preference_id SERIAL PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
  payment_model_id INTEGER REFERENCES public.payment_models(model_id) ON DELETE SET NULL,
  tuition_share_percent NUMERIC(5,2) DEFAULT 15.00,
  pre_payment_amount DECIMAL(10,2) DEFAULT 0.00,
  pre_payment_date TIMESTAMP WITHOUT TIME ZONE,
  pre_payment_clearance BOOLEAN DEFAULT FALSE,
  deleted_at TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_student_payment_preferences UNIQUE (student_id),
  CONSTRAINT student_tuition_share_percent_check CHECK (
    tuition_share_percent IS NULL OR (tuition_share_percent >= 0 AND tuition_share_percent <= 100)
  )
);

CREATE INDEX IF NOT EXISTS idx_student_payment_preferences_student_id ON public.student_payment_preferences (student_id);
CREATE INDEX IF NOT EXISTS idx_student_payment_preferences_payment_model_id ON public.student_payment_preferences (payment_model_id);

-- ---------------------------------------------------------------------------
-- Views for backward compatibility
-- ---------------------------------------------------------------------------

-- Create a view that mimics the old students table structure for backward compatibility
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

-- ---------------------------------------------------------------------------
-- Triggers for automatic record creation
-- ---------------------------------------------------------------------------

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

COMMIT;
