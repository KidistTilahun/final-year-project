-- HU Student Debt Management - Master Database Foundation
-- Consolidates all migrations, ER diagram alignment, and compliance features.
--
-- Includes:
--   - ER Diagram Entities (GRADUATE, WITHDRAWN_STUDENT, PAYMENT_REQUEST, etc.)
--   - Ethiopia PDPA No. 1320/2023 Compliance (Encryption, Retention, Consent)
--   - Cost-Sharing (Regulation No. 447/2024)
--   - Soft-Delete Pattern (Physical _data tables + Public Views)

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. System Baseline
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.audit_logs (
    id BIGSERIAL PRIMARY KEY,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    actor_user_id INTEGER,
    actor_email TEXT,
    ip INET,
    user_agent TEXT,
    action TEXT NOT NULL,
    entity_type TEXT,
    entity_id TEXT,
    old_value JSONB,
    new_value JSONB,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE IF NOT EXISTS public.system_logs (
    id BIGSERIAL PRIMARY KEY,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    request_id TEXT,
    http_method TEXT,
    http_path TEXT,
    status_code INT,
    actor_user_id INT,
    actor_email TEXT,
    actor_role TEXT,
    ip INET,
    user_agent TEXT,
    category TEXT NOT NULL DEFAULT 'system',
    action TEXT NOT NULL,
    severity TEXT NOT NULL DEFAULT 'info',
    success BOOLEAN NOT NULL DEFAULT TRUE,
    error_message TEXT,
    entity_type TEXT,
    entity_id TEXT,
    old_value JSONB,
    new_value JSONB,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb
);

-- ---------------------------------------------------------------------------
-- 1. Core Data Tables (Backing Soft-Delete)
-- ---------------------------------------------------------------------------

-- Users
CREATE TABLE IF NOT EXISTS public._users_data (
    user_id SERIAL PRIMARY KEY,
    firebase_uid VARCHAR(255) UNIQUE,
    email VARCHAR(255) NOT NULL UNIQUE,
    full_name VARCHAR(255),
    role VARCHAR(50) NOT NULL DEFAULT 'STUDENT',
    department VARCHAR(100),
    location VARCHAR(255),
    phone VARCHAR(20),
    fcm_token TEXT,
    must_reset_password BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL,
    CONSTRAINT users_role_check CHECK (
        UPPER(role) = ANY (ARRAY['STUDENT','FINANCE','FINANCE_OFFICER','REGISTRAR','REGISTRAR_ADMIN','DEPARTMENT_HEAD','DEPT_HEAD','ADMIN','ADMINISTRATOR','SUPER_ADMIN'])
    )
);

-- Students
CREATE TABLE IF NOT EXISTS public._students_data (
    student_id SERIAL PRIMARY KEY,
    user_id INTEGER REFERENCES public._users_data(user_id) ON DELETE SET NULL,
    student_number VARCHAR(50) UNIQUE,
    full_name VARCHAR(255),
    email VARCHAR(255),
    phone VARCHAR(20),
    tin VARCHAR(50),
    region VARCHAR(100),
    kebele VARCHAR(100),
    department VARCHAR(100),
    campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus',
    living_arrangement VARCHAR(50),
    enrollment_year INTEGER,
    batch_year INTEGER,
    enrollment_date TIMESTAMP WITHOUT TIME ZONE,
    enrollment_status VARCHAR(50) NOT NULL DEFAULT 'ACTIVE',
    clearance_status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    department_clearance VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    credit_load NUMERIC(6,2),
    credits_registered INTEGER,
    tuition_share_percent NUMERIC(5,2) DEFAULT 15.00,
    payment_model VARCHAR(20) DEFAULT 'post_graduation',
    pre_payment_amount DECIMAL(10,2) DEFAULT 0.00,
    pre_payment_date TIMESTAMP WITHOUT TIME ZONE,
    pre_payment_clearance BOOLEAN DEFAULT FALSE,
    graduation_date DATE,
    repayment_start_date TIMESTAMP WITHOUT TIME ZONE,
    withdrawal_requested_at TIMESTAMP WITHOUT TIME ZONE,
    department_withdrawal_approved BOOLEAN DEFAULT NULL,
    finance_withdrawal_approved BOOLEAN DEFAULT NULL,
    registrar_withdrawal_processed BOOLEAN DEFAULT FALSE,
    withdrawal_status VARCHAR(50) DEFAULT NULL,
    preparatory_school VARCHAR(150),
    cost_sharing_statement_accepted BOOLEAN DEFAULT FALSE,
    cost_sharing_accepted_date TIMESTAMP WITHOUT TIME ZONE,
    cost_sharing_statement_generated_date TIMESTAMP WITHOUT TIME ZONE,
    -- Encryption (PDPA Compliance)
    student_number_encrypted TEXT,
    phone_encrypted TEXT,
    tin_encrypted TEXT,
    email_encrypted TEXT,
    student_number_hash VARCHAR(64),
    phone_hash VARCHAR(64),
    tin_hash VARCHAR(64),
    email_hash VARCHAR(64),
    encryption_version VARCHAR(10) DEFAULT 'v1',
    data_encrypted_at TIMESTAMP WITHOUT TIME ZONE,
    -- Meta
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL,
    CONSTRAINT students_clearance_status_check CHECK (UPPER(clearance_status) = ANY (ARRAY['PENDING', 'CLEARED', 'WAIVED'])),
    CONSTRAINT students_department_clearance_check CHECK (UPPER(department_clearance) = ANY (ARRAY['PENDING', 'APPROVED', 'REJECTED'])),
    CONSTRAINT students_tuition_share_percent_check CHECK (tuition_share_percent IS NULL OR (tuition_share_percent >= 0 AND tuition_share_percent <= 100)),
    CONSTRAINT students_payment_model_check CHECK (payment_model IN ('pre_payment', 'post_graduation', 'hybrid'))
);

-- Debt Records
CREATE TABLE IF NOT EXISTS public._debt_records_data (
    debt_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public._students_data(student_id) ON DELETE CASCADE,
    user_id INTEGER REFERENCES public._users_data(user_id) ON DELETE SET NULL,
    initial_amount NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (initial_amount >= 0 AND initial_amount <= 99999999.99),
    current_balance NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (current_balance >= 0 AND current_balance <= 99999999.99),
    academic_year VARCHAR(20),
    is_final_settlement BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    last_updated TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
);

-- Payment History
CREATE TABLE IF NOT EXISTS public._payment_history_data (
    payment_id SERIAL PRIMARY KEY,
    debt_id INTEGER NOT NULL REFERENCES public._debt_records_data(debt_id) ON DELETE CASCADE,
    student_id INTEGER REFERENCES public._students_data(student_id) ON DELETE SET NULL,
    request_id INTEGER, -- FK set after payment_requests created
    amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0 AND amount <= 99999999.99),
    payment_method VARCHAR(50),
    transaction_ref VARCHAR(255),
    status VARCHAR(30) NOT NULL DEFAULT 'PENDING',
    verified_by INTEGER REFERENCES public._users_data(user_id) ON DELETE SET NULL,
    notes TEXT,
    proof_url TEXT,
    payment_date TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    submitted_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    reviewed_at TIMESTAMP WITHOUT TIME ZONE,
    -- Encryption
    transaction_ref_encrypted TEXT,
    notes_encrypted TEXT,
    payment_method_encrypted TEXT,
    transaction_ref_hash VARCHAR(64),
    encryption_version VARCHAR(10) DEFAULT 'v1',
    data_encrypted_at TIMESTAMP WITHOUT TIME ZONE,
    -- Compliance Meta
    retention_delete_after TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
);

-- Notifications
CREATE TABLE IF NOT EXISTS public._notifications_data (
    notification_id BIGSERIAL PRIMARY KEY,
    firebase_uid VARCHAR(255) NOT NULL,
    user_id INTEGER REFERENCES public._users_data(user_id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    type VARCHAR(50),
    delivery_status VARCHAR(50) DEFAULT 'PENDING',
    data JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    retention_delete_after TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
);

-- ---------------------------------------------------------------------------
-- 2. ER Diagram Role & State Tables
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.department_heads (
    dept_head_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public._users_data(user_id) ON DELETE CASCADE,
    dept_name VARCHAR(100),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.registrar_admins (
    admin_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public._users_data(user_id) ON DELETE CASCADE,
    admin_level VARCHAR(50),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.finance_office (
    finance_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public._users_data(user_id) ON DELETE CASCADE,
    office_location VARCHAR(255),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.withdrawn_students (
    withdrawal_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public._students_data(student_id) ON DELETE CASCADE,
    withdrawal_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    withdrawal_reason TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.graduates (
    graduate_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public._students_data(student_id) ON DELETE CASCADE,
    graduation_year INTEGER,
    gpa NUMERIC(3,2),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.payment_requests (
    request_id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES public._users_data(user_id) ON DELETE CASCADE,
    amount NUMERIC(12,2) NOT NULL,
    request_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    status VARCHAR(30) DEFAULT 'PENDING',
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- Link payment_history to payment_requests
ALTER TABLE public._payment_history_data
ADD CONSTRAINT ph_request_id_fkey FOREIGN KEY (request_id) REFERENCES public.payment_requests(request_id) ON DELETE SET NULL;

CREATE TABLE IF NOT EXISTS public.receipts (
    receipt_id SERIAL PRIMARY KEY,
    payment_id INTEGER NOT NULL REFERENCES public._payment_history_data(payment_id) ON DELETE CASCADE,
    receipt_no VARCHAR(100),
    image_url TEXT,
    uploaded_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    verified BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.reports (
    report_id SERIAL PRIMARY KEY,
    finance_id INTEGER NOT NULL REFERENCES public.finance_office(finance_id) ON DELETE CASCADE,
    report_type VARCHAR(50),
    generated_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.clearance_letters (
    letter_id SERIAL PRIMARY KEY,
    debt_id INTEGER NOT NULL REFERENCES public._debt_records_data(debt_id) ON DELETE CASCADE,
    issued_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    content TEXT,
    file_url TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- 3. Compliance & Operational Support
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.user_consents (
  consent_id SERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES public._users_data(user_id) ON DELETE CASCADE,
  student_id INTEGER REFERENCES public._students_data(student_id) ON DELETE CASCADE,
  consent_type VARCHAR(50) NOT NULL,
  consent_version VARCHAR(20) NOT NULL DEFAULT '1.0',
  is_granted BOOLEAN NOT NULL,
  granted_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  revoked_at TIMESTAMP WITHOUT TIME ZONE,
  ip_address INET,
  user_agent TEXT,
  consent_text TEXT,
  purpose_description TEXT,
  data_retention_period VARCHAR(50),
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  CONSTRAINT user_consents_user_id_student_id_check CHECK ((user_id IS NOT NULL AND student_id IS NULL) OR (user_id IS NULL AND student_id IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS public.data_purposes (
  purpose_id SERIAL PRIMARY KEY,
  purpose_code VARCHAR(50) UNIQUE NOT NULL,
  purpose_name VARCHAR(255) NOT NULL,
  purpose_description TEXT NOT NULL,
  legal_basis VARCHAR(255) NOT NULL,
  data_categories TEXT[] NOT NULL,
  retention_period VARCHAR(50) NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.data_access_log (
  access_id BIGSERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES public._users_data(user_id) ON DELETE SET NULL,
  actor_user_id INTEGER REFERENCES public._users_data(user_id) ON DELETE SET NULL,
  resource_type VARCHAR(50) NOT NULL,
  resource_id INTEGER,
  action_type VARCHAR(50) NOT NULL,
  access_purpose VARCHAR(255),
  data_categories_accessed TEXT[],
  ip_address INET,
  user_agent TEXT,
  success BOOLEAN NOT NULL,
  failure_reason TEXT,
  retention_delete_after TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.data_retention_policies (
  policy_id SERIAL PRIMARY KEY,
  table_name VARCHAR(100) NOT NULL,
  data_category VARCHAR(50) NOT NULL,
  retention_period_months INTEGER NOT NULL,
  retention_basis VARCHAR(255) NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  last_applied TIMESTAMP WITHOUT TIME ZONE,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
  CONSTRAINT data_retention_policies_unique UNIQUE (table_name, data_category)
);

CREATE TABLE IF NOT EXISTS public.data_deletion_log (
  deletion_id BIGSERIAL PRIMARY KEY,
  table_name VARCHAR(100) NOT NULL,
  records_deleted INTEGER NOT NULL,
  deletion_reason VARCHAR(255) NOT NULL,
  retention_period_months INTEGER,
  deleted_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  deleted_by VARCHAR(100) DEFAULT 'automated_cleanup',
  metadata JSONB
);

-- ---------------------------------------------------------------------------
-- 4. Application Configuration
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.fayda_config (
    id SERIAL PRIMARY KEY,
    api_endpoint VARCHAR(255) NOT NULL,
    api_key VARCHAR(255) NOT NULL,
    institution_code VARCHAR(50) NOT NULL,
    last_sync TIMESTAMP WITHOUT TIME ZONE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_fayda_config_active
ON public.fayda_config (institution_code)
WHERE (deleted_at IS NULL);

CREATE TABLE IF NOT EXISTS public.contracts (
    contract_id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public._students_data(student_id) ON DELETE CASCADE,
    university_name VARCHAR(100) NOT NULL DEFAULT 'Hawassa University',
    program VARCHAR(100) NOT NULL,
    academic_year VARCHAR(9) NOT NULL,
    tuition_share_percent NUMERIC(5,2) NOT NULL DEFAULT 15.00,
    boarding_full_cost BOOLEAN NOT NULL DEFAULT TRUE,
    signed_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_contracts_student_active
ON public.contracts (student_id)
WHERE (deleted_at IS NULL);

CREATE TABLE IF NOT EXISTS public.cost_shares (
    cost_share_id SERIAL PRIMARY KEY,
    program VARCHAR(100) NOT NULL,
    academic_year VARCHAR(9) NOT NULL,
    campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus',
    tuition_cost_per_year NUMERIC(12,2) NOT NULL,
    boarding_cost_per_year NUMERIC(12,2) NOT NULL,
    food_cost_per_month NUMERIC(10,2) NOT NULL DEFAULT 3000.00,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_cost_shares_active
ON public.cost_shares (program, academic_year, campus)
WHERE (deleted_at IS NULL);


CREATE TABLE IF NOT EXISTS public.hu_semester_amounts (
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
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_semester_amounts_active
ON public.hu_semester_amounts (academic_year, campus, program_type)
WHERE (deleted_at IS NULL);


CREATE TABLE IF NOT EXISTS public.historical_payments (
    id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public._students_data(student_id) ON DELETE CASCADE,
    academic_year VARCHAR(20) NOT NULL,
    amount_in_birr DECIMAL(12,2) NOT NULL,
    receipt_no VARCHAR(100),
    payment_date TIMESTAMP WITHOUT TIME ZONE,
    payment_method VARCHAR(50),
    recorded_by INTEGER REFERENCES public._users_data(user_id) ON DELETE SET NULL,
    notes TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    UNIQUE(student_id, academic_year)
);

CREATE TABLE IF NOT EXISTS public.cost_sharing_statement_audit (
    id SERIAL PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES public._students_data(student_id) ON DELETE CASCADE,
    download_date TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
    format VARCHAR(20),
    ip_address INET,
    device_info TEXT,
    downloaded_by_role VARCHAR(50)
);

-- ---------------------------------------------------------------------------
-- 5. Views (Public Access with Soft-Delete Filter)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE VIEW public.users AS SELECT * FROM public._users_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.students AS SELECT * FROM public._students_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.debt_records AS SELECT * FROM public._debt_records_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.payment_history AS SELECT * FROM public._payment_history_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.notifications AS SELECT * FROM public._notifications_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.app_notifications AS SELECT * FROM public._notifications_data WHERE deleted_at IS NULL;
CREATE OR REPLACE VIEW public.semester_amounts AS SELECT * FROM public.hu_semester_amounts WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- 6. Indexes
-- ---------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_users_role ON public._users_data (role);
CREATE INDEX IF NOT EXISTS idx_students_dept ON public._students_data (department);
CREATE INDEX IF NOT EXISTS idx_students_campus ON public._students_data (campus);
CREATE INDEX IF NOT EXISTS idx_debt_records_student ON public._debt_records_data (student_id);
CREATE INDEX IF NOT EXISTS idx_payment_history_debt ON public._payment_history_data (debt_id);
CREATE INDEX IF NOT EXISTS idx_notifications_uid ON public._notifications_data (firebase_uid, is_read);
CREATE INDEX IF NOT EXISTS idx_students_region ON public._students_data (region);
CREATE INDEX IF NOT EXISTS idx_students_kebele ON public._students_data (kebele);
CREATE INDEX IF NOT EXISTS idx_students_student_number_hash ON public._students_data(student_number_hash);

-- ---------------------------------------------------------------------------
-- 7. Functions & Triggers
-- ---------------------------------------------------------------------------

-- Function: Create contract for new student
CREATE OR REPLACE FUNCTION public.create_contract_for_new_student()
RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    current_year integer;
    academic_year_text varchar(9);
BEGIN
    current_year := EXTRACT(YEAR FROM CURRENT_DATE)::integer;
    academic_year_text := current_year::text || '/' || (current_year + 1)::text;
    INSERT INTO public.contracts (student_id, university_name, program, academic_year, tuition_share_percent, boarding_full_cost, signed_at, is_active, created_at, updated_at)
    VALUES (NEW.student_id, 'Hawassa University', COALESCE(NEW.department, 'Unknown Program'), academic_year_text, 15.00, TRUE, NOW(), TRUE, NOW(), NOW())
    ON CONFLICT (student_id) DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_create_contract_for_new_student ON public._students_data;
CREATE TRIGGER trg_create_contract_for_new_student AFTER INSERT ON public._students_data FOR EACH ROW EXECUTE FUNCTION public.create_contract_for_new_student();

-- Function: Calculate Retention Date
CREATE OR REPLACE FUNCTION public.calculate_retention_date(table_name VARCHAR, data_category VARCHAR)
RETURNS TIMESTAMP WITHOUT TIME ZONE LANGUAGE plpgsql AS $$
DECLARE
  retention_months INTEGER;
BEGIN
  SELECT retention_period_months INTO retention_months FROM public.data_retention_policies WHERE table_name = $1 AND data_category = $2 AND is_active = true LIMIT 1;
  IF retention_months IS NULL THEN RETURN NULL; END IF;
  RETURN NOW() + (retention_months || ' months')::INTERVAL;
END;
$$;

-- Function: Set Retention Date Trigger
CREATE OR REPLACE FUNCTION public.set_retention_date()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  retention_date TIMESTAMP WITHOUT TIME ZONE;
  data_category VARCHAR;
BEGIN
  IF TG_TABLE_NAME = '_payment_history_data' THEN data_category := 'FINANCIAL';
  ELSIF TG_TABLE_NAME = '_notifications_data' THEN data_category := 'CONTACT';
  ELSIF TG_TABLE_NAME = 'data_access_log' THEN data_category := 'AUDIT';
  ELSE data_category := 'GENERAL';
  END IF;
  retention_date := public.calculate_retention_date(TG_TABLE_NAME, data_category);
  NEW.retention_delete_after := retention_date;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_set_payment_retention BEFORE INSERT ON public._payment_history_data FOR EACH ROW EXECUTE FUNCTION public.set_retention_date();
CREATE TRIGGER trg_set_notification_retention BEFORE INSERT ON public._notifications_data FOR EACH ROW EXECUTE FUNCTION public.set_retention_date();
CREATE TRIGGER trg_set_audit_log_retention BEFORE INSERT ON public.data_access_log FOR EACH ROW EXECUTE FUNCTION public.set_retention_date();

-- Data Access Logging
CREATE OR REPLACE FUNCTION public.log_data_access()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO public.data_access_log (user_id, resource_type, resource_id, action_type, created_at, success)
  VALUES (COALESCE(NEW.user_id, OLD.user_id), TG_TABLE_NAME, COALESCE(NEW.student_id, OLD.student_id, NEW.payment_id, OLD.payment_id), TG_OP, NOW(), TRUE);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER trg_log_students_access AFTER INSERT OR UPDATE OR DELETE ON public._students_data FOR EACH ROW EXECUTE FUNCTION public.log_data_access();

-- ---------------------------------------------------------------------------
-- 8. Seed Default Policies
-- ---------------------------------------------------------------------------

INSERT INTO public.data_retention_policies (table_name, data_category, retention_period_months, retention_basis) VALUES
('_payment_history_data', 'FINANCIAL', 84, '7 years retention per financial regulations'),
('_notifications_data', 'CONTACT', 24, '2 years retention per notification policy'),
('data_access_log', 'AUDIT', 120, '10 years retention per compliance requirements')
ON CONFLICT DO NOTHING;

INSERT INTO public.data_purposes (purpose_code, purpose_name, purpose_description, legal_basis, data_categories, retention_period) VALUES
('DEBT_MANAGEMENT', 'Student Debt Management', 'Manage cost-sharing obligations', 'Council of Ministers Regulation No. 447/2024', ARRAY['student_id', 'financial_data'], '10_years_after_graduation')
ON CONFLICT DO NOTHING;

COMMIT;
