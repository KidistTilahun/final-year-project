-- Add encrypted fields for sensitive student data
-- Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
-- Implements data minimization and encryption at rest

BEGIN;

-- Add encrypted columns to students table
ALTER TABLE public.students 
ADD COLUMN IF NOT EXISTS student_number_encrypted TEXT,
ADD COLUMN IF NOT EXISTS phone_encrypted TEXT,
ADD COLUMN IF NOT EXISTS tin_encrypted TEXT,
ADD COLUMN IF NOT EXISTS email_encrypted TEXT;

-- Add hash columns for secure comparison without decryption
ALTER TABLE public.students 
ADD COLUMN IF NOT EXISTS student_number_hash VARCHAR(64),
ADD COLUMN IF NOT EXISTS phone_hash VARCHAR(64),
ADD COLUMN IF NOT EXISTS tin_hash VARCHAR(64),
ADD COLUMN IF NOT EXISTS email_hash VARCHAR(64);

-- Add encryption metadata
ALTER TABLE public.students 
ADD COLUMN IF NOT EXISTS encryption_version VARCHAR(10) DEFAULT 'v1',
ADD COLUMN IF NOT EXISTS data_encrypted_at TIMESTAMP WITHOUT TIME ZONE;

-- Add encrypted columns to payment_history
ALTER TABLE public.payment_history
ADD COLUMN IF NOT EXISTS transaction_ref_encrypted TEXT,
ADD COLUMN IF NOT EXISTS notes_encrypted TEXT,
ADD COLUMN IF NOT EXISTS payment_method_encrypted TEXT;

-- Add hash columns to payment_history
ALTER TABLE public.payment_history
ADD COLUMN IF NOT EXISTS transaction_ref_hash VARCHAR(64);

-- Add encryption metadata to payment_history
ALTER TABLE public.payment_history
ADD COLUMN IF NOT EXISTS encryption_version VARCHAR(10) DEFAULT 'v1',
ADD COLUMN IF NOT EXISTS data_encrypted_at TIMESTAMP WITHOUT TIME ZONE;

-- Create indexes on hash columns for efficient lookups
CREATE INDEX IF NOT EXISTS idx_students_student_number_hash ON public.students(student_number_hash);
CREATE INDEX IF NOT EXISTS idx_students_phone_hash ON public.students(phone_hash);
CREATE INDEX IF NOT EXISTS idx_students_tin_hash ON public.students(tin_hash);
CREATE INDEX IF NOT EXISTS idx_students_email_hash ON public.students(email_hash);

CREATE INDEX IF NOT EXISTS idx_payment_transaction_ref_hash ON public.payment_history(transaction_ref_hash);

-- Add comments for documentation
COMMENT ON COLUMN public.students.student_number_encrypted IS 'AES-256-GCM encrypted student number';
COMMENT ON COLUMN public.students.phone_encrypted IS 'AES-256-GCM encrypted phone number';
COMMENT ON COLUMN public.students.tin_encrypted IS 'AES-256-GCM encrypted TIN (Tax Identification Number)';
COMMENT ON COLUMN public.students.email_encrypted IS 'AES-256-GCM encrypted email address';
COMMENT ON COLUMN public.students.student_number_hash IS 'SHA-256 hash of student number for secure comparison';
COMMENT ON COLUMN public.students.phone_hash IS 'SHA-256 hash of phone number for secure comparison';
COMMENT ON COLUMN public.students.tin_hash IS 'SHA-256 hash of TIN for secure comparison';
COMMENT ON COLUMN public.students.email_hash IS 'SHA-256 hash of email for secure comparison';
COMMENT ON COLUMN public.students.encryption_version IS 'Version of encryption algorithm used';
COMMENT ON COLUMN public.students.data_encrypted_at IS 'Timestamp when data was last encrypted';

COMMENT ON COLUMN public.payment_history.transaction_ref_encrypted IS 'AES-256-GCM encrypted transaction reference';
COMMENT ON COLUMN public.payment_history.notes_encrypted IS 'AES-256-GCM encrypted payment notes';
COMMENT ON COLUMN public.payment_history.payment_method_encrypted IS 'AES-256-GCM encrypted payment method';
COMMENT ON COLUMN public.payment_history.transaction_ref_hash IS 'SHA-256 hash of transaction reference';
COMMENT ON COLUMN public.payment_history.encryption_version IS 'Version of encryption algorithm used';
COMMENT ON COLUMN public.payment_history.data_encrypted_at IS 'Timestamp when data was last encrypted';

COMMIT;
