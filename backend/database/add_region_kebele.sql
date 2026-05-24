-- Add region and kebele columns to students table
ALTER TABLE public.students
ADD COLUMN IF NOT EXISTS region VARCHAR(100),
ADD COLUMN IF NOT EXISTS kebele VARCHAR(100);

-- Update existing audit table to ensure it's ready for any new fields if needed
-- (Though not strictly required for this task, good for consistency)
CREATE INDEX IF NOT EXISTS idx_students_region ON public.students (region);
CREATE INDEX IF NOT EXISTS idx_students_kebele ON public.students (kebele);
