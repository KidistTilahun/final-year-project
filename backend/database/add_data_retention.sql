-- Data Retention Policies and Automated Cleanup
-- Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
-- Implements automated data deletion based on retention periods

BEGIN;

-- Create data retention policies table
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

-- Create data deletion log table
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

-- Create indexes
CREATE INDEX IF NOT EXISTS idx_data_deletion_log_table_name ON public.data_deletion_log(table_name);
CREATE INDEX IF NOT EXISTS idx_data_deletion_log_deleted_at ON public.data_deletion_log(deleted_at);

-- Insert default retention policies based on PDPA requirements
INSERT INTO public.data_retention_policies (table_name, data_category, retention_period_months, retention_basis) VALUES
('payment_history', 'FINANCIAL', 84, '7 years retention per financial regulations'),
('notifications', 'CONTACT', 24, '2 years retention per notification policy'),
('data_access_log', 'AUDIT', 120, '10 years retention per compliance requirements'),
('user_consents', 'CONSENT', 120, '10 years retention per PDPA requirements'),
('cost_sharing_statement_audit', 'ACADEMIC', 120, '10 years retention per academic records policy')
ON CONFLICT (table_name, data_category) DO NOTHING;

-- Add retention timestamp columns to relevant tables
ALTER TABLE public.payment_history
ADD COLUMN IF NOT EXISTS retention_delete_after TIMESTAMP WITHOUT TIME ZONE;

ALTER TABLE public.notifications
ADD COLUMN IF NOT EXISTS retention_delete_after TIMESTAMP WITHOUT TIME ZONE;

ALTER TABLE public.data_access_log
ADD COLUMN IF NOT EXISTS retention_delete_after TIMESTAMP WITHOUT TIME ZONE;

-- Function to calculate retention deletion date
CREATE OR REPLACE FUNCTION public.calculate_retention_date(table_name VARCHAR, data_category VARCHAR)
RETURNS TIMESTAMP WITHOUT TIME ZONE
LANGUAGE plpgsql
AS $$
DECLARE
  retention_months INTEGER;
BEGIN
  SELECT retention_period_months INTO retention_months
  FROM public.data_retention_policies
  WHERE table_name = $1 AND data_category = $2 AND is_active = true
  LIMIT 1;
  
  IF retention_months IS NULL THEN
    RETURN NULL;
  END IF;
  
  RETURN NOW() + (retention_months || ' months')::INTERVAL;
END;
$$;

-- Function to set retention deletion date on record creation
CREATE OR REPLACE FUNCTION public.set_retention_date()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  retention_date TIMESTAMP WITHOUT TIME ZONE;
  data_category VARCHAR;
BEGIN
  -- Determine data category based on table
  IF TG_TABLE_NAME = 'payment_history' THEN
    data_category := 'FINANCIAL';
  ELSIF TG_TABLE_NAME = 'notifications' THEN
    data_category := 'CONTACT';
  ELSIF TG_TABLE_NAME = 'data_access_log' THEN
    data_category := 'AUDIT';
  ELSE
    data_category := 'GENERAL';
  END IF;
  
  -- Calculate retention date
  retention_date := public.calculate_retention_date(TG_TABLE_NAME, data_category);
  
  -- Set the retention date
  IF TG_TABLE_NAME = 'payment_history' THEN
    NEW.retention_delete_after := retention_date;
  ELSIF TG_TABLE_NAME = 'notifications' THEN
    NEW.retention_delete_after := retention_date;
  ELSIF TG_TABLE_NAME = 'data_access_log' THEN
    NEW.retention_delete_after := retention_date;
  END IF;
  
  RETURN NEW;
END;
$$;

-- Add triggers for automatic retention date setting
DROP TRIGGER IF EXISTS trg_set_payment_retention ON public.payment_history;
CREATE TRIGGER trg_set_payment_retention
BEFORE INSERT ON public.payment_history
FOR EACH ROW EXECUTE FUNCTION public.set_retention_date();

DROP TRIGGER IF EXISTS trg_set_notification_retention ON public.notifications;
CREATE TRIGGER trg_set_notification_retention
BEFORE INSERT ON public.notifications
FOR EACH ROW EXECUTE FUNCTION public.set_retention_date();

DROP TRIGGER IF EXISTS trg_set_audit_log_retention ON public.data_access_log;
CREATE TRIGGER trg_set_audit_log_retention
BEFORE INSERT ON public.data_access_log
FOR EACH ROW EXECUTE FUNCTION public.set_retention_date();

-- Function to perform automated data cleanup
CREATE OR REPLACE FUNCTION public.perform_data_cleanup()
RETURNS TABLE(
  table_name VARCHAR,
  records_deleted INTEGER,
  deletion_reason VARCHAR
)
LANGUAGE plpgsql
AS $$
DECLARE
  policy_record RECORD;
  delete_count INTEGER;
  deletion_reason VARCHAR;
BEGIN
  -- Process each active retention policy
  FOR policy_record IN 
    SELECT table_name, data_category, retention_period_months, retention_basis
    FROM public.data_retention_policies
    WHERE is_active = true
  LOOP
    deletion_reason := 'Retention policy: ' || policy_record.retention_basis || 
                      ' (' || policy_record.retention_period_months || ' months)';
    
    -- Execute deletion based on table
    IF policy_record.table_name = 'payment_history' THEN
      DELETE FROM public.payment_history
      WHERE retention_delete_after IS NOT NULL 
      AND retention_delete_after < NOW()
      RETURNING 1 INTO delete_count;
      
      GET DIAGNOSTICS delete_count = ROW_COUNT;
      
      IF delete_count > 0 THEN
        INSERT INTO public.data_deletion_log (
          table_name, records_deleted, deletion_reason, 
          retention_period_months, deleted_at
        ) VALUES (
          policy_record.table_name, delete_count, deletion_reason,
          policy_record.retention_period_months, NOW()
        );
        
        RETURN NEXT;
      END IF;
      
    ELSIF policy_record.table_name = 'notifications' THEN
      DELETE FROM public.notifications
      WHERE retention_delete_after IS NOT NULL 
      AND retention_delete_after < NOW()
      RETURNING 1 INTO delete_count;
      
      GET DIAGNOSTICS delete_count = ROW_COUNT;
      
      IF delete_count > 0 THEN
        INSERT INTO public.data_deletion_log (
          table_name, records_deleted, deletion_reason,
          retention_period_months, deleted_at
        ) VALUES (
          policy_record.table_name, delete_count, deletion_reason,
          policy_record.retention_period_months, NOW()
        );
        
        RETURN NEXT;
      END IF;
      
    ELSIF policy_record.table_name = 'data_access_log' THEN
      DELETE FROM public.data_access_log
      WHERE retention_delete_after IS NOT NULL 
      AND retention_delete_after < NOW()
      RETURNING 1 INTO delete_count;
      
      GET DIAGNOSTICS delete_count = ROW_COUNT;
      
      IF delete_count > 0 THEN
        INSERT INTO public.data_deletion_log (
          table_name, records_deleted, deletion_reason,
          retention_period_months, deleted_at
        ) VALUES (
          policy_record.table_name, delete_count, deletion_reason,
          policy_record.retention_period_months, NOW()
        );
        
        RETURN NEXT;
      END IF;
    END IF;
    
    -- Update last applied timestamp
    UPDATE public.data_retention_policies
    SET last_applied = NOW()
    WHERE table_name = policy_record.table_name 
    AND data_category = policy_record.data_category;
  END LOOP;
  
  RETURN;
END;
$$;

-- Function to anonymize student data after extended retention period
CREATE OR REPLACE FUNCTION public.anonymize_student_data(student_id INTEGER)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
  -- Replace sensitive fields with anonymized values
  UPDATE public.students
  SET 
    student_number_encrypted = 'ANONYMIZED_' || student_id,
    phone_encrypted = NULL,
    tin_encrypted = NULL,
    email_encrypted = 'ANONYMIZED_' || student_id || '@anon.edu',
    full_name = 'Anonymous Student ' || student_id,
    phone = NULL,
    tin = NULL,
    email = 'ANONYMIZED_' || student_id || '@anon.edu'
  WHERE student_id = $1;
  
  -- Log the anonymization
  INSERT INTO public.data_deletion_log (
    table_name, records_deleted, deletion_reason, deleted_at, metadata
  ) VALUES (
    'students', 1, 'Data anonymization per retention policy', NOW(),
    jsonb_build_object('student_id', student_id, 'action', 'anonymize')
  );
  
  RETURN TRUE;
END;
$$;

-- Add comments for documentation
COMMENT ON TABLE public.data_retention_policies IS 'Defines data retention policies per PDPA requirements';
COMMENT ON TABLE public.data_deletion_log IS 'Audit log of all data deletions for compliance';
COMMENT ON COLUMN public.payment_history.retention_delete_after IS 'Automatic deletion date based on retention policy';
COMMENT ON COLUMN public.notifications.retention_delete_after IS 'Automatic deletion date based on retention policy';
COMMENT ON COLUMN public.data_access_log.retention_delete_after IS 'Automatic deletion date based on retention policy';

COMMIT;
