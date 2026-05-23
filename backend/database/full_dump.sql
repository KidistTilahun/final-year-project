-- ============================================================================
-- HU Student Debt Management - Complete Database Schema
-- ============================================================================
-- This file contains the complete database schema with all changes applied
-- up to the current date. Run this script to restore the entire database.
--
-- Usage:
--   psql -U your_username -d your_database -f full_dump.sql
--
-- Last Updated: 2026-05-23
-- ============================================================================

BEGIN;

-- ============================================================================
-- DROP EXISTING TABLES (Clean Start)
-- ============================================================================

-- Drop tables in reverse order of dependencies
DROP TABLE IF EXISTS public.cost_sharing_statement_audit CASCADE;
DROP TABLE IF EXISTS public.historical_payments CASCADE;
DROP TABLE IF EXISTS public.semester_amounts CASCADE;
DROP TABLE IF EXISTS public.cost_shares CASCADE;
DROP TABLE IF EXISTS public.contracts CASCADE;
DROP TABLE IF EXISTS public.payment_history CASCADE;
DROP TABLE IF EXISTS public.debt_records CASCADE;
DROP TABLE IF EXISTS public.notifications CASCADE;
DROP TABLE IF EXISTS public.fayda_config CASCADE;

-- Drop normalized student tables
DROP TABLE IF EXISTS public.student_payment_preferences CASCADE;
DROP TABLE IF EXISTS public.student_withdrawal CASCADE;
DROP TABLE IF EXISTS public.student_clearance CASCADE;
DROP TABLE IF EXISTS public.student_academic_info CASCADE;
DROP TABLE IF EXISTS public.student_contact_info CASCADE;
DROP TABLE IF EXISTS public.students CASCADE;

-- Drop reference tables
DROP TABLE IF EXISTS public.living_arrangements CASCADE;
DROP TABLE IF EXISTS public.payment_models CASCADE;
DROP TABLE IF EXISTS public.enrollment_statuses CASCADE;
DROP TABLE IF EXISTS public.campuses CASCADE;
DROP TABLE IF EXISTS public.departments CASCADE;

-- Drop users table
DROP TABLE IF EXISTS public.users CASCADE;

-- ============================================================================
-- CORE TABLES
-- ============================================================================

-- ---------------------------------------------------------------------------
-- users table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.users (
    user_id SERIAL PRIMARY KEY,
    firebase_uid VARCHAR(255) UNIQUE,
    email VARCHAR(255) NOT NULL UNIQUE,
    full_name VARCHAR(255),
    role VARCHAR(50) NOT NULL DEFAULT 'student',
    department VARCHAR(100),
    fcm_token TEXT,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    CONSTRAINT users_role_check CHECK (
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
    )
);

CREATE INDEX IF NOT EXISTS idx_users_role ON public.users (role);
CREATE INDEX IF NOT EXISTS idx_users_department ON public.users (department);
CREATE INDEX IF NOT EXISTS idx_users_deleted_at ON public.users (deleted_at) WHERE deleted_at IS NULL;

-- ============================================================================
-- REFERENCE TABLES (for Normalized Schema)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- departments reference table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.departments (
    department_id SERIAL PRIMARY KEY,
    department_name VARCHAR(100) NOT NULL UNIQUE,
    department_code VARCHAR(20) NOT NULL UNIQUE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- campuses reference table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.campuses (
    campus_id SERIAL PRIMARY KEY,
    campus_name VARCHAR(100) NOT NULL UNIQUE,
    campus_code VARCHAR(20) NOT NULL UNIQUE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- enrollment statuses reference table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.enrollment_statuses (
    status_id SERIAL PRIMARY KEY,
    status_name VARCHAR(50) NOT NULL UNIQUE,
    status_description TEXT,
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- payment models reference table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.payment_models (
    model_id SERIAL PRIMARY KEY,
    model_name VARCHAR(50) NOT NULL UNIQUE,
    model_description TEXT,
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- living arrangements reference table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.living_arrangements (
    arrangement_id SERIAL PRIMARY KEY,
    arrangement_name VARCHAR(50) NOT NULL UNIQUE,
    arrangement_description TEXT,
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- ============================================================================
-- INSERT DEFAULT REFERENCE DATA
-- ============================================================================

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

-- ============================================================================
-- NORMALIZED STUDENT TABLES
-- ============================================================================

-- ---------------------------------------------------------------------------
-- students table (Core)
-- ---------------------------------------------------------------------------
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
CREATE INDEX IF NOT EXISTS idx_students_deleted_at ON public.students (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- student_contact_info table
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
CREATE INDEX IF NOT EXISTS idx_student_contact_info_deleted_at ON public.student_contact_info (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- student_academic_info table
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
CREATE INDEX IF NOT EXISTS idx_student_academic_info_deleted_at ON public.student_academic_info (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- student_clearance table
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
CREATE INDEX IF NOT EXISTS idx_student_clearance_deleted_at ON public.student_clearance (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- student_withdrawal table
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
CREATE INDEX IF NOT EXISTS idx_student_withdrawal_deleted_at ON public.student_withdrawal (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- student_payment_preferences table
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
CREATE INDEX IF NOT EXISTS idx_student_payment_preferences_deleted_at ON public.student_payment_preferences (deleted_at) WHERE deleted_at IS NULL;

-- ============================================================================
-- BACKWARD COMPATIBILITY VIEW
-- ============================================================================

-- Create a view that mimics the old denormalized students table structure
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
    s.deleted_at,
    s.created_at,
    s.updated_at
FROM public.students s
LEFT JOIN public.users u ON s.user_id = u.user_id
LEFT JOIN public.departments d ON s.department_id = d.department_id
LEFT JOIN public.campuses c ON s.campus_id = c.campus_id
LEFT JOIN public.student_contact_info sci ON s.student_id = sci.student_id
LEFT JOIN public.living_arrangements la ON sci.living_arrangement_id = la.arrangement_id
LEFT JOIN public.enrollment_statuses es ON s.enrollment_status_id = es.status_id
LEFT JOIN public.student_academic_info sai ON s.student_id = sai.student_id
LEFT JOIN public.student_clearance sc ON s.student_id = sc.clearance_id
LEFT JOIN public.student_withdrawal sw ON s.student_id = sw.withdrawal_id
LEFT JOIN public.student_payment_preferences spp ON s.student_id = spp.preference_id
LEFT JOIN public.payment_models pm ON spp.payment_model_id = pm.model_id
WHERE s.deleted_at IS NULL;

-- ============================================================================
-- DEBT MANAGEMENT TABLES
-- ============================================================================

-- ---------------------------------------------------------------------------
-- debt_records table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.debt_records (
    debt_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    initial_amount DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    current_balance DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_debt_records_student_id ON public.debt_records (student_id);
CREATE INDEX IF NOT EXISTS idx_debt_records_deleted_at ON public.debt_records (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- payment_history table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.payment_history (
    payment_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    amount DECIMAL(15,2) NOT NULL,
    payment_date TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    transaction_ref VARCHAR(100),
    proof_url TEXT,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_payment_history_student_id ON public.payment_history (student_id);
CREATE INDEX IF NOT EXISTS idx_payment_history_payment_date ON public.payment_history (payment_date);
CREATE INDEX IF NOT EXISTS idx_payment_history_deleted_at ON public.payment_history (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- contracts table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.contracts (
    contract_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    university_name VARCHAR(100) NOT NULL DEFAULT 'Hawassa University',
    program VARCHAR(100) NOT NULL,
    academic_year INTEGER NOT NULL,
    tuition_share_percent NUMERIC(5,2) NOT NULL DEFAULT 15.00,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    CONSTRAINT contracts_student_id_key UNIQUE (student_id)
);

CREATE INDEX IF NOT EXISTS idx_contracts_student_id ON public.contracts (student_id);
CREATE INDEX IF NOT EXISTS idx_contracts_deleted_at ON public.contracts (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- cost_shares table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.cost_shares (
    share_id SERIAL PRIMARY KEY,
    program VARCHAR(100) NOT NULL,
    academic_year INTEGER NOT NULL,
    tuition_cost_per_year DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    boarding_cost_per_year DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    food_cost_per_month DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    health_insurance_fee DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    other_fees DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_cost_shares_program_year ON public.cost_shares (program, academic_year);
CREATE INDEX IF NOT EXISTS idx_cost_shares_deleted_at ON public.cost_shares (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- semester_amounts table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.semester_amounts (
    amount_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    academic_year INTEGER NOT NULL,
    semester VARCHAR(20) NOT NULL,
    tuition_share_percent NUMERIC(5,2) NOT NULL DEFAULT 15.00,
    tuition_cost_per_semester DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    boarding_cost_per_semester DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    food_cost_per_semester DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    health_insurance_fee DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    other_fees DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_semester_amounts_student_id ON public.semester_amounts (student_id);
CREATE INDEX IF NOT EXISTS idx_semester_amounts_deleted_at ON public.semester_amounts (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- historical_payments table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.historical_payments (
    historical_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    amount DECIMAL(15,2) NOT NULL,
    payment_date TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    transaction_ref VARCHAR(100),
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_historical_payments_student_id ON public.historical_payments (student_id);
CREATE INDEX IF NOT EXISTS idx_historical_payments_deleted_at ON public.historical_payments (deleted_at) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- cost_sharing_statement_audit table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.cost_sharing_statement_audit (
    audit_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public.students(student_id) ON DELETE CASCADE,
    generated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    generated_by INTEGER REFERENCES public.users(user_id) ON DELETE SET NULL,
    statement_data JSONB,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_cost_sharing_audit_student_id ON public.cost_sharing_statement_audit (student_id);
CREATE INDEX IF NOT EXISTS idx_cost_sharing_audit_deleted_at ON public.cost_sharing_statement_audit (deleted_at) WHERE deleted_at IS NULL;

-- ============================================================================
-- NOTIFICATIONS TABLE
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.notifications (
    notification_id SERIAL PRIMARY KEY,
    user_id INTEGER REFERENCES public.users(user_id) ON DELETE CASCADE,
    title VARCHAR(255) NOT NULL,
    body TEXT NOT NULL,
    type VARCHAR(50) NOT NULL,
    data JSONB,
    read BOOLEAN DEFAULT FALSE,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_notifications_user_id ON public.notifications (user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_read ON public.notifications (read);
CREATE INDEX IF NOT EXISTS idx_notifications_deleted_at ON public.notifications (deleted_at) WHERE deleted_at IS NULL;

-- ============================================================================
-- FAYDA CONFIGURATION TABLE
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.fayda_config (
    config_id SERIAL PRIMARY KEY,
    merchant_code VARCHAR(100) NOT NULL UNIQUE,
    api_key VARCHAR(255) NOT NULL,
    api_secret VARCHAR(255) NOT NULL,
    is_active BOOLEAN DEFAULT TRUE,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_fayda_config_deleted_at ON public.fayda_config (deleted_at) WHERE deleted_at IS NULL;

-- ============================================================================
-- TRIGGERS
-- ============================================================================

-- Trigger to automatically create contract for new student
CREATE OR REPLACE FUNCTION public.create_contract_for_new_student()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.contracts (
        student_id,
        university_name,
        program,
        academic_year,
        tuition_share_percent
    )
    VALUES (
        NEW.student_id,
        'Hawassa University',
        'Computer Science',
        EXTRACT(YEAR FROM CURRENT_DATE),
        15.00
    );
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_create_contract_for_new_student ON public.students;

CREATE TRIGGER trg_create_contract_for_new_student
AFTER INSERT ON public.students
FOR EACH ROW
EXECUTE FUNCTION public.create_contract_for_new_student();

-- Trigger to update updated_at timestamp
CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Apply updated_at trigger to all tables with updated_at column
DROP TRIGGER IF EXISTS trg_update_users_updated_at ON public.users;
CREATE TRIGGER trg_update_users_updated_at
BEFORE UPDATE ON public.users
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_students_updated_at ON public.students;
CREATE TRIGGER trg_update_students_updated_at
BEFORE UPDATE ON public.students
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_departments_updated_at ON public.departments;
CREATE TRIGGER trg_update_departments_updated_at
BEFORE UPDATE ON public.departments
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_campuses_updated_at ON public.campuses;
CREATE TRIGGER trg_update_campuses_updated_at
BEFORE UPDATE ON public.campuses
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_enrollment_statuses_updated_at ON public.enrollment_statuses;
CREATE TRIGGER trg_update_enrollment_statuses_updated_at
BEFORE UPDATE ON public.enrollment_statuses
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_payment_models_updated_at ON public.payment_models;
CREATE TRIGGER trg_update_payment_models_updated_at
BEFORE UPDATE ON public.payment_models
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_living_arrangements_updated_at ON public.living_arrangements;
CREATE TRIGGER trg_update_living_arrangements_updated_at
BEFORE UPDATE ON public.living_arrangements
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_student_contact_info_updated_at ON public.student_contact_info;
CREATE TRIGGER trg_update_student_contact_info_updated_at
BEFORE UPDATE ON public.student_contact_info
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_student_academic_info_updated_at ON public.student_academic_info;
CREATE TRIGGER trg_update_student_academic_info_updated_at
BEFORE UPDATE ON public.student_academic_info
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_student_clearance_updated_at ON public.student_clearance;
CREATE TRIGGER trg_update_student_clearance_updated_at
BEFORE UPDATE ON public.student_clearance
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_student_withdrawal_updated_at ON public.student_withdrawal;
CREATE TRIGGER trg_update_student_withdrawal_updated_at
BEFORE UPDATE ON public.student_withdrawal
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_student_payment_preferences_updated_at ON public.student_payment_preferences;
CREATE TRIGGER trg_update_student_payment_preferences_updated_at
BEFORE UPDATE ON public.student_payment_preferences
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_debt_records_updated_at ON public.debt_records;
CREATE TRIGGER trg_update_debt_records_updated_at
BEFORE UPDATE ON public.debt_records
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_contracts_updated_at ON public.contracts;
CREATE TRIGGER trg_update_contracts_updated_at
BEFORE UPDATE ON public.contracts
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_cost_shares_updated_at ON public.cost_shares;
CREATE TRIGGER trg_update_cost_shares_updated_at
BEFORE UPDATE ON public.cost_shares
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_semester_amounts_updated_at ON public.semester_amounts;
CREATE TRIGGER trg_update_semester_amounts_updated_at
BEFORE UPDATE ON public.semester_amounts
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_fayda_config_updated_at ON public.fayda_config;
CREATE TRIGGER trg_update_fayda_config_updated_at
BEFORE UPDATE ON public.fayda_config
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

COMMIT;

-- ============================================================================
-- SCHEMA VERIFICATION
-- ============================================================================

-- Run this to verify the schema was created successfully
-- SELECT table_name FROM information_schema.tables 
-- WHERE table_schema = 'public' 
-- ORDER BY table_name;

-- Check for normalized schema
-- SELECT EXISTS (
--   SELECT 1 FROM information_schema.tables 
--   WHERE table_name = 'departments'
-- ) AS has_normalized_schema;
