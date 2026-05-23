-- Migrate a normalized Supabase schema to the legacy, backend-compatible layout.
--
-- This migration is additive and conservative:
-- - it adds the columns the current backend queries expect,
-- - it backfills from existing normalized tables where possible,
-- - it keeps the newer normalized columns/tables in place so nothing is lost.
--
-- Run with:
--   psql "$SUPABASE_DATABASE_URL" -v ON_ERROR_STOP=1 -f backend/database/migrate_supabase_to_legacy_schema.sql

BEGIN;

-- ---------------------------------------------------------------------------
-- Shared helper tables expected by the backend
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

CREATE INDEX IF NOT EXISTS idx_system_logs_occurred_at
	ON public.system_logs (occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_system_logs_action
	ON public.system_logs (action, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_system_logs_category
	ON public.system_logs (category, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_system_logs_actor_email
	ON public.system_logs (actor_email, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_system_logs_request_id
	ON public.system_logs (request_id);

-- ---------------------------------------------------------------------------
-- Reference tables used by the legacy backend
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.departments (
	department_id SERIAL PRIMARY KEY,
	department_name VARCHAR(255) NOT NULL UNIQUE,
	department_code VARCHAR(100) NOT NULL UNIQUE,
	created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
	updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.campuses (
	campus_id SERIAL PRIMARY KEY,
	campus_name VARCHAR(255) NOT NULL UNIQUE,
	campus_code VARCHAR(100) NOT NULL UNIQUE,
	created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
	updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.enrollment_statuses (
	status_id SERIAL PRIMARY KEY,
	status_name VARCHAR(100) NOT NULL UNIQUE,
	status_description TEXT,
	is_active BOOLEAN NOT NULL DEFAULT TRUE,
	created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
	updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.payment_models (
	model_id SERIAL PRIMARY KEY,
	model_name VARCHAR(100) NOT NULL UNIQUE,
	model_description TEXT,
	is_active BOOLEAN NOT NULL DEFAULT TRUE,
	created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
	updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.living_arrangements (
	arrangement_id SERIAL PRIMARY KEY,
	arrangement_name VARCHAR(100) NOT NULL UNIQUE,
	arrangement_description TEXT,
	is_active BOOLEAN NOT NULL DEFAULT TRUE,
	created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
	updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- users
-- ---------------------------------------------------------------------------
ALTER TABLE public.users
	ADD COLUMN IF NOT EXISTS department VARCHAR(100);
ALTER TABLE public.users
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE INDEX IF NOT EXISTS idx_users_department ON public.users (department);

DO $$
BEGIN
	IF EXISTS (
		SELECT 1
		FROM information_schema.columns
		WHERE table_schema = 'public'
		  AND table_name = 'users'
		  AND column_name = 'departments'
	) AND NOT EXISTS (
		SELECT 1
		FROM information_schema.columns
		WHERE table_schema = 'public'
		  AND table_name = 'users'
		  AND column_name = 'department'
	) THEN
		EXECUTE 'ALTER TABLE public.users RENAME COLUMN departments TO department';
	END IF;
END $$;

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'departments'
	) AND EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'department'
	) THEN
		EXECUTE '
			UPDATE public.users
			SET department = COALESCE(department, departments)
			WHERE department IS NULL AND departments IS NOT NULL
		';
	END IF;
END $$;

-- ---------------------------------------------------------------------------
-- students (legacy flattened shape)
-- ---------------------------------------------------------------------------
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS department VARCHAR(100);
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus';
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS living_arrangement VARCHAR(50);
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS enrollment_status VARCHAR(50) NOT NULL DEFAULT 'ACTIVE';
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS clearance_status VARCHAR(20) NOT NULL DEFAULT 'PENDING';
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS department_clearance VARCHAR(20) NOT NULL DEFAULT 'PENDING';
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS credit_load NUMERIC(6,2);
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS credits_registered INTEGER;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS tuition_share_percent NUMERIC(5,2) DEFAULT 15.00;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS payment_model VARCHAR(20) DEFAULT 'post_graduation';
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS pre_payment_amount DECIMAL(10,2) DEFAULT 0.00;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS pre_payment_date TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS pre_payment_clearance BOOLEAN DEFAULT FALSE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS graduation_date DATE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS repayment_start_date TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS withdrawal_requested_at TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS department_withdrawal_approved BOOLEAN DEFAULT NULL;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS finance_withdrawal_approved BOOLEAN DEFAULT NULL;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS registrar_withdrawal_processed BOOLEAN DEFAULT FALSE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS withdrawal_status VARCHAR(50) DEFAULT NULL;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS preparatory_school VARCHAR(150);
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS cost_sharing_statement_accepted BOOLEAN DEFAULT FALSE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS cost_sharing_accepted_date TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS cost_sharing_statement_generated_date TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.students
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_students_department ON public.students (department);
CREATE INDEX IF NOT EXISTS idx_students_campus ON public.students (campus);
CREATE INDEX IF NOT EXISTS idx_students_clearance_status ON public.students (clearance_status);
CREATE INDEX IF NOT EXISTS idx_students_department_clearance ON public.students (department_clearance);
CREATE INDEX IF NOT EXISTS idx_students_repayment_start_date ON public.students (repayment_start_date);
CREATE INDEX IF NOT EXISTS idx_students_credits_registered ON public.students (credits_registered);
CREATE INDEX IF NOT EXISTS idx_students_withdrawal_requested_at ON public.students (withdrawal_requested_at);
CREATE INDEX IF NOT EXISTS idx_students_registrar_withdrawal_processed ON public.students (registrar_withdrawal_processed);

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'students' AND column_name = 'department_id'
	) AND EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'departments' AND column_name = 'department_id'
	) THEN
		EXECUTE '
			UPDATE public.students s
			SET department = COALESCE(s.department, d.department_name)
			FROM public.departments d
			WHERE s.department_id = d.department_id
			  AND s.department IS NULL
		';
	END IF;
END $$;

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'students' AND column_name = 'campus_id'
	) AND EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'campuses' AND column_name = 'campus_id'
	) THEN
		EXECUTE '
			UPDATE public.students s
			SET campus = COALESCE(s.campus, c.campus_name)
			FROM public.campuses c
			WHERE s.campus_id = c.campus_id
			  AND s.campus IS NULL
		';
	END IF;
END $$;

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'students' AND column_name = 'enrollment_status_id'
	) AND EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'enrollment_statuses' AND column_name = 'status_id'
	) THEN
		EXECUTE '
			UPDATE public.students s
			SET enrollment_status = COALESCE(s.enrollment_status, es.status_name)
			FROM public.enrollment_statuses es
			WHERE s.enrollment_status_id = es.status_id
			  AND s.enrollment_status IS NULL
		';
	END IF;
END $$;

-- ---------------------------------------------------------------------------
-- debt_records
-- ---------------------------------------------------------------------------
ALTER TABLE public.debt_records
	ADD COLUMN IF NOT EXISTS is_final_settlement BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE public.debt_records
	ADD COLUMN IF NOT EXISTS academic_year VARCHAR(20);
ALTER TABLE public.debt_records
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.debt_records
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.debt_records
	ADD COLUMN IF NOT EXISTS last_updated TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.debt_records
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE INDEX IF NOT EXISTS idx_debt_records_student_id ON public.debt_records (student_id);
CREATE INDEX IF NOT EXISTS idx_debt_records_current_balance ON public.debt_records (current_balance);

INSERT INTO public.debt_records (
	student_id,
	initial_amount,
	current_balance,
	academic_year,
	is_final_settlement,
	created_at,
	updated_at,
	last_updated
)
SELECT
	s.student_id,
	0,
	0,
	NULL,
	FALSE,
	NOW(),
	NOW(),
	NOW()
FROM public.students s
WHERE NOT EXISTS (
	SELECT 1
	FROM public.debt_records dr
	WHERE dr.student_id = s.student_id
);

-- ---------------------------------------------------------------------------
-- payment_history
-- ---------------------------------------------------------------------------
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS debt_id INTEGER;
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS payment_method VARCHAR(50);
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS transaction_ref VARCHAR(255);
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS status VARCHAR(30) NOT NULL DEFAULT 'PENDING';
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS verified_by INTEGER;
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS notes TEXT;
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS proof_url TEXT;
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS submitted_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS reviewed_at TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.payment_history
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE INDEX IF NOT EXISTS idx_payment_history_debt_id ON public.payment_history (debt_id);
CREATE INDEX IF NOT EXISTS idx_payment_history_student_id ON public.payment_history (student_id);
CREATE INDEX IF NOT EXISTS idx_payment_history_status ON public.payment_history (status);
CREATE INDEX IF NOT EXISTS idx_payment_history_transaction_ref ON public.payment_history (transaction_ref);

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'payment_history' AND column_name = 'student_id'
	) AND EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'debt_records' AND column_name = 'student_id'
	) THEN
		EXECUTE '
			UPDATE public.payment_history ph
			SET debt_id = dr.debt_id
			FROM public.debt_records dr
			WHERE ph.student_id = dr.student_id
			  AND ph.debt_id IS NULL
		';
	END IF;
END $$;

-- ---------------------------------------------------------------------------
-- contracts
-- ---------------------------------------------------------------------------
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS university_name VARCHAR(100) NOT NULL DEFAULT 'Hawassa University';
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS program VARCHAR(100);
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS academic_year VARCHAR(9);
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS tuition_share_percent NUMERIC(5,2) NOT NULL DEFAULT 15.00;
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS boarding_full_cost BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS signed_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.contracts
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE INDEX IF NOT EXISTS idx_contracts_student_id ON public.contracts (student_id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_contracts_student_id ON public.contracts (student_id);

-- ---------------------------------------------------------------------------
-- cost_shares
-- ---------------------------------------------------------------------------
DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'cost_shares' AND column_name = 'share_id'
	) AND NOT EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'cost_shares' AND column_name = 'cost_share_id'
	) THEN
		EXECUTE 'ALTER TABLE public.cost_shares RENAME COLUMN share_id TO cost_share_id';
	END IF;
END $$;

ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus';
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS tuition_cost_per_year NUMERIC(12,2);
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS boarding_cost_per_year NUMERIC(12,2);
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS food_cost_per_month NUMERIC(10,2) NOT NULL DEFAULT 3000.00;
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS health_insurance_fee NUMERIC(10,2) DEFAULT 0.00;
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS other_fees NUMERIC(10,2) DEFAULT 0.00;
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.cost_shares
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE UNIQUE INDEX IF NOT EXISTS uq_cost_shares_program_year
	ON public.cost_shares (program, academic_year);

-- ---------------------------------------------------------------------------
-- semester_amounts
-- ---------------------------------------------------------------------------
DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'semester_amounts' AND column_name = 'amount_id'
	) AND NOT EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'semester_amounts' AND column_name = 'id'
	) THEN
		EXECUTE 'ALTER TABLE public.semester_amounts RENAME COLUMN amount_id TO id';
	END IF;
END $$;

ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS campus VARCHAR(100) NOT NULL DEFAULT 'Main Campus';
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS program_type VARCHAR(50) NOT NULL DEFAULT 'unknown';
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS tuition_cost_per_year DECIMAL(10,2) DEFAULT 0.00;
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS boarding_cost_per_year DECIMAL(10,2) DEFAULT 0.00;
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS food_cost_per_month DECIMAL(10,2) DEFAULT 0.00;
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS health_insurance_fee DECIMAL(10,2) DEFAULT 0.00;
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS other_fees DECIMAL(10,2) DEFAULT 0.00;
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS effective_from DATE;
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.semester_amounts
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE UNIQUE INDEX IF NOT EXISTS uq_semester_amounts_year_campus_program
	ON public.semester_amounts (academic_year, campus, program_type);

-- ---------------------------------------------------------------------------
-- historical_payments
-- ---------------------------------------------------------------------------
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS academic_year VARCHAR(20);
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS amount_in_birr DECIMAL(12,2) DEFAULT 0.00;
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS receipt_no VARCHAR(100);
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS payment_date TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS payment_method VARCHAR(50);
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS recorded_by INTEGER;
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS notes TEXT;
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.historical_payments
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_historical_payments_student_id
	ON public.historical_payments(student_id);
CREATE INDEX IF NOT EXISTS idx_historical_payments_academic_year
	ON public.historical_payments(academic_year);

-- ---------------------------------------------------------------------------
-- notifications
-- ---------------------------------------------------------------------------
ALTER TABLE public.notifications
	ADD COLUMN IF NOT EXISTS firebase_uid VARCHAR(255);
ALTER TABLE public.notifications
	ADD COLUMN IF NOT EXISTS title TEXT;
ALTER TABLE public.notifications
	ADD COLUMN IF NOT EXISTS body TEXT;
ALTER TABLE public.notifications
	ADD COLUMN IF NOT EXISTS is_read BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE public.notifications
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW();
ALTER TABLE public.notifications
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE INDEX IF NOT EXISTS idx_notifications_firebase_uid
	ON public.notifications (firebase_uid, is_read, created_at DESC);

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'notifications' AND column_name = 'user_id'
	) THEN
		EXECUTE '
			UPDATE public.notifications n
			SET firebase_uid = COALESCE(n.firebase_uid, u.firebase_uid)
			FROM public.users u
			WHERE n.user_id = u.user_id
			  AND n.firebase_uid IS NULL
		';
	END IF;
END $$;

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'notifications' AND column_name = 'read'
	) THEN
		EXECUTE '
			UPDATE public.notifications
			SET is_read = COALESCE(is_read, read, FALSE)
		';
	END IF;
END $$;

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'notifications' AND column_name = 'type'
	) THEN
		EXECUTE '
			UPDATE public.notifications
			SET title = COALESCE(title, type, ''Notification''),
			    body = COALESCE(body, type, ''Notification'')
			WHERE title IS NULL OR body IS NULL
		';
	END IF;
END $$;

-- ---------------------------------------------------------------------------
-- fayda_config
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.fayda_config (
	id SERIAL PRIMARY KEY,
	api_endpoint VARCHAR(255),
	api_key VARCHAR(255),
	institution_code VARCHAR(50),
	last_sync TIMESTAMP WITHOUT TIME ZONE,
	created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
	updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW(),
	deleted_at TIMESTAMP WITHOUT TIME ZONE
);

ALTER TABLE public.fayda_config
	ADD COLUMN IF NOT EXISTS api_endpoint VARCHAR(255);
ALTER TABLE public.fayda_config
	ADD COLUMN IF NOT EXISTS api_key VARCHAR(255);
ALTER TABLE public.fayda_config
	ADD COLUMN IF NOT EXISTS institution_code VARCHAR(50);
ALTER TABLE public.fayda_config
	ADD COLUMN IF NOT EXISTS last_sync TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE public.fayda_config
	ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.fayda_config
	ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW();
ALTER TABLE public.fayda_config
	ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'fayda_config' AND column_name = 'config_id'
	) AND NOT EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'fayda_config' AND column_name = 'id'
	) THEN
		EXECUTE 'ALTER TABLE public.fayda_config RENAME COLUMN config_id TO id';
	END IF;
END $$;

DO $$
BEGIN
	IF EXISTS (
		SELECT 1 FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'fayda_config' AND column_name = 'merchant_code'
	) THEN
		EXECUTE '
			UPDATE public.fayda_config
			SET institution_code = COALESCE(institution_code, merchant_code)
			WHERE institution_code IS NULL
		';
	END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_fayda_config_institution_code
	ON public.fayda_config (institution_code);

-- ---------------------------------------------------------------------------
-- Trigger compatibility: create contract on student insert
-- Works whether contracts.academic_year is integer or varchar/text
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_contract_for_new_student()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
	current_year integer;
	academic_year_text varchar(9);
	new_data jsonb;
	program_text varchar(100);
	contracts_academic_year_type text;
BEGIN
	current_year := EXTRACT(YEAR FROM CURRENT_DATE)::integer;
	academic_year_text := current_year::text || '/' || (current_year + 1)::text;
	new_data := to_jsonb(NEW);
	program_text := COALESCE(new_data ->> 'department', 'Unknown Program');

	SELECT data_type
	INTO contracts_academic_year_type
	FROM information_schema.columns
	WHERE table_schema = 'public'
	  AND table_name = 'contracts'
	  AND column_name = 'academic_year'
	LIMIT 1;

	IF contracts_academic_year_type IN ('integer', 'smallint', 'bigint') THEN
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
			program_text,
			current_year,
			15.00,
			TRUE,
			NOW(),
			TRUE,
			NOW(),
			NOW()
		)
		ON CONFLICT (student_id) DO NOTHING;
	ELSE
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
			program_text,
			academic_year_text,
			15.00,
			TRUE,
			NOW(),
			TRUE,
			NOW(),
			NOW()
		)
		ON CONFLICT (student_id) DO NOTHING;
	END IF;

	RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_create_contract_for_new_student ON public.students;

CREATE TRIGGER trg_create_contract_for_new_student
AFTER INSERT ON public.students
FOR EACH ROW
EXECUTE FUNCTION public.create_contract_for_new_student();

COMMIT;