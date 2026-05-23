-- Migration to add missing columns to raw data tables and refresh views
BEGIN;

-- 1. Update _users_data
ALTER TABLE public._users_data ADD COLUMN IF NOT EXISTS fcm_token TEXT;

-- 2. Update _students_data
ALTER TABLE public._students_data
    ADD COLUMN IF NOT EXISTS full_name VARCHAR(255),
    ADD COLUMN IF NOT EXISTS email VARCHAR(255),
    ADD COLUMN IF NOT EXISTS phone VARCHAR(20),
    ADD COLUMN IF NOT EXISTS tin VARCHAR(50),
    ADD COLUMN IF NOT EXISTS campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus',
    ADD COLUMN IF NOT EXISTS enrollment_year INTEGER,
    ADD COLUMN IF NOT EXISTS enrollment_date TIMESTAMP WITHOUT TIME ZONE,
    ADD COLUMN IF NOT EXISTS clearance_status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    ADD COLUMN IF NOT EXISTS department_clearance VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    ADD COLUMN IF NOT EXISTS credit_load NUMERIC(6,2),
    ADD COLUMN IF NOT EXISTS credits_registered INTEGER,
    ADD COLUMN IF NOT EXISTS tuition_share_percent NUMERIC(5,2) DEFAULT 15.00,
    ADD COLUMN IF NOT EXISTS payment_model VARCHAR(20) DEFAULT 'post_graduation',
    ADD COLUMN IF NOT EXISTS pre_payment_amount DECIMAL(10,2) DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS pre_payment_date TIMESTAMP WITHOUT TIME ZONE,
    ADD COLUMN IF NOT EXISTS pre_payment_clearance BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS graduation_date DATE,
    ADD COLUMN IF NOT EXISTS repayment_start_date TIMESTAMP WITHOUT TIME ZONE,
    ADD COLUMN IF NOT EXISTS withdrawal_requested_at TIMESTAMP WITHOUT TIME ZONE,
    ADD COLUMN IF NOT EXISTS department_withdrawal_approved BOOLEAN DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS finance_withdrawal_approved BOOLEAN DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS registrar_withdrawal_processed BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS withdrawal_status VARCHAR(50) DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS preparatory_school VARCHAR(150),
    ADD COLUMN IF NOT EXISTS cost_sharing_statement_accepted BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS cost_sharing_accepted_date TIMESTAMP WITHOUT TIME ZONE,
    ADD COLUMN IF NOT EXISTS cost_sharing_statement_generated_date TIMESTAMP WITHOUT TIME ZONE;

-- 3. Ensure check constraints on _students_data
ALTER TABLE public._students_data DROP CONSTRAINT IF EXISTS students_clearance_status_check;
ALTER TABLE public._students_data ADD CONSTRAINT students_clearance_status_check
    CHECK (UPPER(clearance_status) = ANY (ARRAY['PENDING', 'CLEARED', 'WAIVED']));

ALTER TABLE public._students_data DROP CONSTRAINT IF EXISTS students_department_clearance_check;
ALTER TABLE public._students_data ADD CONSTRAINT students_department_clearance_check
    CHECK (UPPER(department_clearance) = ANY (ARRAY['PENDING', 'APPROVED', 'REJECTED']));

ALTER TABLE public._students_data DROP CONSTRAINT IF EXISTS students_payment_model_check;
ALTER TABLE public._students_data ADD CONSTRAINT students_payment_model_check
    CHECK (payment_model IN ('pre_payment', 'post_graduation', 'hybrid'));

-- 4. Refresh Views
CREATE OR REPLACE VIEW public.users AS SELECT * FROM public._users_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.students AS SELECT * FROM public._students_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.debt_records AS SELECT * FROM public._debt_records_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.notifications AS SELECT * FROM public._notifications_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.contracts AS SELECT * FROM public._contracts_data WHERE deleted_at IS NULL;

-- 5. Create missing tables if they don't exist (not converted to soft-delete yet)
CREATE TABLE IF NOT EXISTS public.semester_amounts (
	id SERIAL PRIMARY KEY,
	academic_year VARCHAR(9) NOT NULL,
	campus VARCHAR(100) NOT NULL,
	program_type VARCHAR(50) NOT NULL,
	tuition_cost_per_year DECIMAL(10,2) NOT NULL,
	boarding_cost_per_year DECIMAL(10,2) NOT NULL,
	food_cost_per_month DECIMAL(10,2) NOT NULL,
	health_insurance_fee DECIMAL(10,2) DEFAULT 0.00,
	other_fees DECIMAL(10,2) DEFAULT 0.00,
	effective_from DATE NOT NULL,
	created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
	updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
	deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL,
	UNIQUE (academic_year, campus, program_type)
);

CREATE TABLE IF NOT EXISTS public.cost_shares (
	cost_share_id SERIAL PRIMARY KEY,
	program VARCHAR(100) NOT NULL,
	academic_year VARCHAR(9) NOT NULL,
	campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus',
	tuition_cost_per_year NUMERIC(12,2) NOT NULL,
	boarding_cost_per_year NUMERIC(12,2) NOT NULL,
	food_cost_per_month NUMERIC(10,2) NOT NULL DEFAULT 3000.00,
	created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
	deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL,
	CONSTRAINT uq_cost_shares_program_year UNIQUE (program, academic_year)
);

-- 6. Apply soft-delete conversion to newly created tables if needed
-- We'll handle semester_amounts and cost_shares too if they are tables.
-- Actually the implement_soft_delete_safe function handles them.

COMMIT;
