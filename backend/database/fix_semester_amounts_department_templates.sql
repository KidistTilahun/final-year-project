-- Allow department-level semester amount templates (no student_id).
-- Per-student rows may still use student_id; templates use student_id IS NULL.

BEGIN;

ALTER TABLE public._semester_amounts_data
  ALTER COLUMN student_id DROP NOT NULL;

ALTER TABLE public._semester_amounts_data
  ALTER COLUMN semester DROP NOT NULL;

-- One active template per academic year + campus + program (department config only)
CREATE UNIQUE INDEX IF NOT EXISTS uq_semester_amounts_dept_template
  ON public._semester_amounts_data (academic_year, campus, program_type)
  WHERE student_id IS NULL AND deleted_at IS NULL;

COMMIT;
