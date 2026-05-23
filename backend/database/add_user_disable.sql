-- ============================================================================
-- Add is_disabled column to users table for disable/restore functionality
-- ============================================================================
-- This migration adds an is_disabled column to the users table to support
-- disabling users instead of deleting them. This allows for restore functionality.
-- ============================================================================

BEGIN;

-- Add is_disabled column to users table
ALTER TABLE public.users 
ADD COLUMN IF NOT EXISTS is_disabled BOOLEAN DEFAULT FALSE;

-- Create index on is_disabled for performance
CREATE INDEX IF NOT EXISTS idx_users_is_disabled 
ON public.users (is_disabled) 
WHERE is_disabled = TRUE;

-- Add comment to document the column
COMMENT ON COLUMN public.users.is_disabled IS 'Flag to indicate if user account is disabled (soft disable). Disabled users cannot login but their data is preserved.';

COMMIT;

-- ============================================================================
-- Verification Query
-- ============================================================================
-- Run this to verify the column was added successfully:
-- SELECT column_name, data_type, column_default 
-- FROM information_schema.columns 
-- WHERE table_name = 'users' AND column_name = 'is_disabled';
-- ============================================================================
