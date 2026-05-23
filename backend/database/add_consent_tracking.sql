-- Add user consent tracking system
-- Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
-- Implements data minimization, purpose limitation, and user consent mechanisms

BEGIN;

-- Create consent tracking table
CREATE TABLE IF NOT EXISTS public.user_consents (
  consent_id SERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES public.users(user_id) ON DELETE CASCADE,
  student_id INTEGER REFERENCES public.students(student_id) ON DELETE CASCADE,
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
  CONSTRAINT user_consents_user_id_student_id_check CHECK (
    (user_id IS NOT NULL AND student_id IS NULL) OR 
    (user_id IS NULL AND student_id IS NOT NULL)
  ),
  CONSTRAINT user_consents_consent_type_check CHECK (
    UPPER(consent_type) = ANY (ARRAY[
      'DATA_COLLECTION',
      'DATA_PROCESSING',
      'DATA_SHARING',
      'PAYMENT_PROCESSING',
      'COST_SHARING',
      'NOTIFICATIONS',
      'IDENTITY_VERIFICATION',
      'ACADEMIC_RECORDS',
      'FINANCIAL_RECORDS'
    ])
  )
);

-- Create indexes for efficient consent queries
CREATE INDEX IF NOT EXISTS idx_user_consents_user_id ON public.user_consents(user_id);
CREATE INDEX IF NOT EXISTS idx_user_consents_student_id ON public.user_consents(student_id);
CREATE INDEX IF NOT EXISTS idx_user_consents_consent_type ON public.user_consents(consent_type);
CREATE INDEX IF NOT EXISTS idx_user_consents_is_granted ON public.user_consents(is_granted);
CREATE INDEX IF NOT EXISTS idx_user_consents_granted_at ON public.user_consents(granted_at);

-- Create data processing purposes table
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

-- Create data access log table for compliance
CREATE TABLE IF NOT EXISTS public.data_access_log (
  access_id BIGSERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES public.users(user_id) ON DELETE SET NULL,
  actor_user_id INTEGER REFERENCES public.users(user_id) ON DELETE SET NULL,
  resource_type VARCHAR(50) NOT NULL,
  resource_id INTEGER,
  action_type VARCHAR(50) NOT NULL,
  access_purpose VARCHAR(255),
  data_categories_accessed TEXT[],
  ip_address INET,
  user_agent TEXT,
  success BOOLEAN NOT NULL,
  failure_reason TEXT,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  CONSTRAINT data_access_log_action_type_check CHECK (
    UPPER(action_type) = ANY (ARRAY[
      'READ', 'CREATE', 'UPDATE', 'DELETE', 'EXPORT', 'SHARE', 'VERIFY'
    ])
  ),
  CONSTRAINT data_access_log_resource_type_check CHECK (
    UPPER(resource_type) = ANY (ARRAY[
      'STUDENT', 'PAYMENT', 'DEBT', 'CONTRACT', 'NOTIFICATION', 'CONSENT'
    ])
  )
);

-- Create indexes for data access log
CREATE INDEX IF NOT EXISTS idx_data_access_log_user_id ON public.data_access_log(user_id);
CREATE INDEX IF NOT EXISTS idx_data_access_log_actor_user_id ON public.data_access_log(actor_user_id);
CREATE INDEX IF NOT EXISTS idx_data_access_log_resource_type ON public.data_access_log(resource_type);
CREATE INDEX IF NOT EXISTS idx_data_access_log_action_type ON public.data_access_log(action_type);
CREATE INDEX IF NOT EXISTS idx_data_access_log_created_at ON public.data_access_log(created_at);
CREATE INDEX IF NOT EXISTS idx_data_access_log_success ON public.data_access_log(success);

-- Add comments for documentation
COMMENT ON TABLE public.user_consents IS 'Tracks user consent for data processing activities per PDPA No. 1320/2023';
COMMENT ON TABLE public.data_purposes IS 'Defines legitimate purposes for data processing with legal basis';
COMMENT ON TABLE public.data_access_log IS 'Audit log of all data access for compliance and accountability';

COMMENT ON COLUMN public.user_consents.consent_type IS 'Type of consent (data collection, processing, sharing, etc.)';
COMMENT ON COLUMN public.user_consents.purpose_description IS 'Description of how data will be used';
COMMENT ON COLUMN public.user_consents.data_retention_period IS 'How long the data will be retained';
COMMENT ON COLUMN public.data_access_log.data_categories_accessed IS 'Categories of personal data accessed';

-- Insert default data purposes
INSERT INTO public.data_purposes (purpose_code, purpose_name, purpose_description, legal_basis, data_categories, retention_period) VALUES
('DEBT_MANAGEMENT', 'Student Debt Management', 'Manage cost-sharing obligations and repayment tracking', 'Council of Ministers Regulation No. 447/2024', ARRAY['student_id', 'financial_data', 'academic_records'], '10_years_after_graduation'),
('PAYMENT_PROCESSING', 'Payment Processing', 'Process and verify student debt payments', 'Contractual obligation', ARRAY['payment_data', 'financial_data'], '7_years'),
('ACADEMIC_RECORDS', 'Academic Records Management', 'Track enrollment status and academic progress', 'Educational institution mandate', ARRAY['academic_records', 'enrollment_data'], '10_years_after_graduation'),
('NOTIFICATIONS', 'Communication Notifications', 'Send payment and withdrawal status notifications', 'Service provision', ARRAY['contact_data', 'notification_data'], '2_years'),
('IDENTITY_VERIFICATION', 'Identity Verification', 'Verify student identity using Fayda national ID', 'Legal requirement', ARRAY['identity_data', 'national_id'], '5_years_after_verification'),
('COMPLIANCE_REPORTING', 'Compliance and Reporting', 'Generate reports for ERCA and regulatory compliance', 'Legal obligation', ARRAY['financial_data', 'student_data'], '10_years')
ON CONFLICT (purpose_code) DO NOTHING;

-- Create function to check consent before data access
CREATE OR REPLACE FUNCTION public.check_consent(
  p_user_id INTEGER,
  p_student_id INTEGER,
  p_consent_type VARCHAR
) RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  has_consent BOOLEAN;
BEGIN
  SELECT COALESCE(
    (SELECT is_granted 
     FROM public.user_consents 
     WHERE (user_id = p_user_id OR student_id = p_student_id)
     AND consent_type = p_consent_type
     AND (revoked_at IS NULL OR revoked_at > NOW())
     ORDER BY granted_at DESC
     LIMIT 1),
    FALSE
  ) INTO has_consent;
  
  RETURN has_consent;
END;
$$;

-- Create trigger for automatic consent logging
CREATE OR REPLACE FUNCTION public.log_data_access()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  INSERT INTO public.data_access_log (
    user_id,
    actor_user_id,
    resource_type,
    resource_id,
    action_type,
    access_purpose,
    success,
    created_at
  ) VALUES (
    COALESCE(NEW.user_id, OLD.user_id),
    NULL, -- Will be set by application
    TG_TABLE_NAME,
    COALESCE(NEW.student_id, OLD.student_id, NEW.payment_id, OLD.payment_id, NEW.debt_id, OLD.debt_id),
    TG_OP,
    'Data modification',
    TRUE,
    NOW()
  );
  
  RETURN COALESCE(NEW, OLD);
END;
$$;

-- Add triggers for data access logging
DROP TRIGGER IF EXISTS trg_log_students_access ON public.students;
CREATE TRIGGER trg_log_students_access
AFTER INSERT OR UPDATE OR DELETE ON public.students
FOR EACH ROW EXECUTE FUNCTION public.log_data_access();

DROP TRIGGER IF EXISTS trg_log_payment_history_access ON public.payment_history;
CREATE TRIGGER trg_log_payment_history_access
AFTER INSERT OR UPDATE OR DELETE ON public.payment_history
FOR EACH ROW EXECUTE FUNCTION public.log_data_access();

COMMIT;
