-- Migration: add must_reset_password flag to users
-- Students created by admin must set their own password on first login.

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS must_reset_password BOOLEAN NOT NULL DEFAULT FALSE;

-- Mark all existing student accounts that were created via admin (have a local- uid or
-- were created without a password reset) as needing a reset.
-- Adjust this WHERE clause if you want to be more selective.
-- UPDATE public.users SET must_reset_password = TRUE
--   WHERE UPPER(COALESCE(role, '')) = 'STUDENT' AND must_reset_password = FALSE;
