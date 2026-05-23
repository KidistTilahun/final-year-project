-- ============================================================================
-- Update Admin User Roles for Normalized Schema
-- ============================================================================
-- This script updates the roles for admin users after Firebase sync
-- Run this script to assign proper roles to admin staff accounts
-- ============================================================================

BEGIN;

-- Update admin account
UPDATE public.users 
SET role = 'ADMIN' 
WHERE email = 'admin.test@hu.edu.et';

-- Update finance account
UPDATE public.users 
SET role = 'FINANCE' 
WHERE email = 'finance@hu.edu.et';

-- Update registrar accounts
UPDATE public.users 
SET role = 'REGISTRAR' 
WHERE email IN ('registrar.test@hu.edu.et', 'mulat.registrar@hu.edu.et', 'registrar.tmp@hu.edu.et');

-- Update department head account
UPDATE public.users 
SET role = 'DEPARTMENT_HEAD' 
WHERE email = 'dept.head@hu.edu.et';

-- Verify the updates
SELECT email, role, full_name FROM public.users 
WHERE email IN (
  'admin.test@hu.edu.et',
  'finance@hu.edu.et',
  'registrar.test@hu.edu.et',
  'mulat.registrar@hu.edu.et',
  'registrar.tmp@hu.edu.et',
  'dept.head@hu.edu.et'
)
ORDER BY role, email;

COMMIT;

-- ============================================================================
-- Expected Results
-- ============================================================================
-- After running this script, the following roles should be assigned:
-- 
-- admin.test@hu.edu.et -> ADMIN
-- finance@hu.edu.et -> FINANCE
-- registrar.test@hu.edu.et -> REGISTRAR
-- mulat.registrar@hu.edu.et -> REGISTRAR
-- registrar.tmp@hu.edu.et -> REGISTRAR
-- dept.head@hu.edu.et -> DEPARTMENT_HEAD
--
-- All other users should remain as 'student' role
-- ============================================================================
