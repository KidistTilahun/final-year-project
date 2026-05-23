# Student Table Normalization - Implementation Summary

## Overview
This document summarizes the normalization of the `students` table in the PostgreSQL database to improve data integrity and reduce redundancy. The implementation follows Third Normal Form (3NF) principles.

## Files Created/Modified

### New Files
1. **`/backend/database/normalized_schema.sql`** - Complete normalized database schema
2. **`/backend/database/migrate_to_normalized.sql`** - Migration script to transition from old to new schema
3. **`/backend/api/utils/normalizedStudentQueries.js`** - Utility functions for working with normalized schema

### Modified Backend API Files
1. **`/backend/api/routes/studentRoutes.js`** - Updated withdrawal operations and cost-breakdown endpoint
2. **`/backend/api/controllers/dbController.js`** - Updated debt balance endpoint
3. **`/backend/api/routes/registrarRoutes.js`** - Updated enrollment status and clearance endpoints
4. **`/backend/api/routes/departmentRoutes.js`** - Updated students list, department clearance, and withdrawal approval
5. **`/backend/api/routes/adminRoutes.js`** - Updated GET /students and POST /students endpoints

## Normalized Schema Structure

### Reference Tables (Lookup Tables)
- **`departments`** - Department information (department_id, department_name, department_code)
- **`campuses`** - Campus information (campus_id, campus_name, campus_code)
- **`enrollment_statuses`** - Enrollment status values (status_id, status_name, status_description)
- **`payment_models`** - Payment model types (model_id, model_name, description)
- **`living_arrangements`** - Living arrangement types (arrangement_id, arrangement_name, description)

### Student-Related Tables
- **`students`** - Core student information (student_id, user_id, student_number, department_id, campus_id, enrollment_status_id, enrollment_year, batch_year, enrollment_date, preparatory_school, created_at, updated_at)
- **`student_contact_info`** - Contact details (student_id, phone, tin, living_arrangement_id, created_at, updated_at)
- **`student_academic_info`** - Academic details (student_id, credit_load, credits_registered, graduation_date, repayment_start_date, created_at, updated_at)
- **`student_clearance`** - Clearance status (student_id, clearance_status, department_clearance, cost_sharing_statement_accepted, cost_sharing_accepted_date, cost_sharing_statement_generated_date, created_at, updated_at)
- **`student_withdrawal`** - Withdrawal information (student_id, withdrawal_requested_at, department_withdrawal_approved, finance_withdrawal_approved, registrar_withdrawal_processed, withdrawal_status, created_at, updated_at)
- **`student_payment_preferences`** - Payment preferences (student_id, payment_model_id, tuition_share_percent, pre_payment_amount, pre_payment_date, pre_payment_clearance, created_at, updated_at)

### Backward Compatibility
- **`students_view`** - A view that mimics the old `students` table structure for backward compatibility
- All existing queries that worked with the old schema will continue to work via this view

## Migration Instructions

### Prerequisites
1. Backup your database before running the migration
2. Ensure no active transactions are running on the database
3. Review the migration script to understand all changes

### Running the Migration
```bash
# Connect to your PostgreSQL database
psql -U your_username -d your_database

# Run the migration script
\i /home/jj/Work/HU/backend/database/migrate_to_normalized.sql
```

### Migration Steps
1. **Backup existing data** - Creates backup tables for students and dependent tables
2. **Create new normalized tables** - Creates all new tables with proper constraints
3. **Populate reference tables** - Inserts reference data from existing values
4. **Migrate student data** - Transforms and migrates data to new structure
5. **Update foreign keys** - Updates dependent tables to use new foreign key structure
6. **Drop old tables** - Removes old denormalized tables
7. **Create view** - Creates backward compatibility view
8. **Recreate triggers** - Recreates triggers for the new schema

## Backend API Changes

### Pattern Used
All backend API endpoints now check for the presence of normalized schema tables and use appropriate queries:

```javascript
const hasNormalizedSchema = (
  await pool.query(`SELECT to_regclass('public.departments') AS table_name`)
).rows[0].table_name;

if (hasNormalizedSchema) {
  // Use normalized schema with joins
  result = await pool.query(`SELECT ... FROM public.students s
    LEFT JOIN public.departments d ON s.department_id = d.department_id
    LEFT JOIN public.campuses c ON s.campus_id = c.campus_id
    ...`);
} else {
  // Use old schema
  result = await pool.query(`SELECT ... FROM public.students ...`);
}
```

This ensures:
- **Backward compatibility** - Works with both old and new schemas
- **Zero downtime** - Can migrate without breaking existing functionality
- **Gradual rollout** - Can test with normalized schema while keeping fallback

### Updated Endpoints

#### studentRoutes.js
- `GET /api/student/cost-breakdown` - Updated to use normalized tables for department, campus, and enrollment status
- `POST /api/student/withdrawal/request` - Updated to use `student_withdrawal` table
- `DELETE /api/student/withdrawal/request` - Updated to use `student_withdrawal` table
- `notifyDepartmentHead()` - Updated to query department from normalized schema

#### dbController.js
- `getDebtBalance()` - Updated to use normalized tables for payment model, living arrangement, enrollment status, and withdrawal information

#### registrarRoutes.js
- `PUT /api/registrar/students/:id/enrollment` - Updated to use `enrollment_statuses` table
- `PUT /api/registrar/students/:id/clearance` - Updated to use `student_clearance` table
- `POST /api/registrar/students/:id/clear` - Updated to use `student_clearance` table
- Withdrawal status updates - Updated to use `student_withdrawal` table

#### departmentRoutes.js
- `GET /api/department/students` - Updated to use normalized tables with joins
- `PUT /api/department/students/:id/clearance` - Updated to use `student_clearance` table
- `POST /api/department/students/:id/withdrawal/approve` - Updated to use `student_withdrawal` table

#### adminRoutes.js
- `GET /api/admin/students` - Updated to use normalized tables with joins
- `POST /api/admin/students` - Updated to insert into multiple normalized tables (students, student_contact_info, student_academic_info, student_clearance, student_withdrawal, student_payment_preferences)

## Flutter App Changes

**No changes required** - The Flutter app only consumes API endpoints. Since all API endpoints maintain backward compatibility through the view and conditional schema detection, the Flutter app will continue to work without modification.

## Verification Steps

### 1. Verify Migration Success
```sql
-- Check that new tables exist
SELECT table_name FROM information_schema.tables 
WHERE table_schema = 'public' 
AND table_name IN ('departments', 'campuses', 'enrollment_statuses', 'payment_models', 'living_arrangements',
                   'student_contact_info', 'student_academic_info', 'student_clearance', 'student_withdrawal', 'student_payment_preferences');

-- Check that view exists
SELECT table_name FROM information_schema.views 
WHERE table_schema = 'public' AND table_name = 'students_view';

-- Verify data migration
SELECT COUNT(*) FROM students;
SELECT COUNT(*) FROM student_contact_info;
SELECT COUNT(*) FROM student_academic_info;
SELECT COUNT(*) FROM student_clearance;
SELECT COUNT(*) FROM student_withdrawal;
SELECT COUNT(*) FROM student_payment_preferences;
```

### 2. Test API Endpoints
- Test student login and authentication
- Test cost breakdown retrieval
- Test debt balance retrieval
- Test withdrawal request submission
- Test department clearance operations
- Test registrar operations
- Test admin student creation

### 3. Verify Data Integrity
```sql
-- Check foreign key constraints
SELECT 
  tc.table_name, 
  tc.constraint_name, 
  tc.constraint_type
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
  ON tc.constraint_name = kcu.constraint_name
WHERE tc.table_schema = 'public'
  AND tc.constraint_type = 'FOREIGN KEY'
ORDER BY tc.table_name;

-- Verify all students have related records
SELECT s.student_id, 
       CASE WHEN sci.student_id IS NULL THEN 'Missing contact_info' END,
       CASE WHEN sai.academic_id IS NULL THEN 'Missing academic_info' END,
       CASE WHEN sc.clearance_id IS NULL THEN 'Missing clearance' END,
       CASE WHEN sw.withdrawal_id IS NULL THEN 'Missing withdrawal' END,
       CASE WHEN spp.preference_id IS NULL THEN 'Missing payment_preferences' END
FROM students s
LEFT JOIN student_contact_info sci ON s.student_id = sci.student_id
LEFT JOIN student_academic_info sai ON s.student_id = sai.academic_id
LEFT JOIN student_clearance sc ON s.student_id = sc.clearance_id
LEFT JOIN student_withdrawal sw ON s.student_id = sw.withdrawal_id
LEFT JOIN student_payment_preferences spp ON s.student_id = spp.preference_id
WHERE sci.student_id IS NULL 
   OR sai.academic_id IS NULL 
   OR sc.clearance_id IS NULL 
   OR sw.withdrawal_id IS NULL 
   OR spp.preference_id IS NULL;
```

### 4. Performance Testing
- Compare query performance before and after normalization
- Verify that indexes are being used effectively
- Check for any slow queries in the normalized schema

## Rollback Plan

If issues arise after migration, use the backup tables created during migration:

```sql
-- Drop new tables and view
DROP VIEW IF EXISTS students_view;
DROP TABLE IF EXISTS student_payment_preferences;
DROP TABLE IF EXISTS student_withdrawal;
DROP TABLE IF EXISTS student_clearance;
DROP TABLE IF EXISTS student_academic_info;
DROP TABLE IF EXISTS student_contact_info;
DROP TABLE IF EXISTS students_new;
DROP TABLE IF EXISTS living_arrangements;
DROP TABLE IF EXISTS payment_models;
DROP TABLE IF EXISTS enrollment_statuses;
DROP TABLE IF EXISTS campuses;
DROP TABLE IF EXISTS departments;

-- Rename backup tables back to original names
ALTER TABLE students_backup RENAME TO students;
ALTER TABLE debt_records_backup RENAME TO debt_records;
ALTER TABLE payment_history_backup RENAME TO payment_history;
ALTER TABLE contracts_backup RENAME TO contracts;
ALTER TABLE cost_shares_backup RENAME TO cost_shares;
ALTER TABLE historical_payments_backup RENAME TO historical_payments;
ALTER TABLE cost_sharing_statement_audit_backup RENAME TO cost_sharing_statement_audit;

-- Recreate old triggers (if needed)
```

## Benefits of Normalization

1. **Data Integrity** - Foreign key constraints ensure referential integrity
2. **Reduced Redundancy** - Reference data stored once and referenced by ID
3. **Easier Maintenance** - Changes to reference data (e.g., department names) only need to be made in one place
4. **Better Performance** - Smaller tables with proper indexes can improve query performance
5. **Scalability** - Easier to add new fields to specific categories without affecting the main table
6. **Clearer Data Model** - Logical separation of concerns makes the database structure easier to understand

## Next Steps

1. **Run migration script in development environment**
2. **Test all API endpoints thoroughly**
3. **Verify data integrity and performance**
4. **Run migration in staging environment**
5. **Monitor for any issues**
6. **Plan production deployment with appropriate downtime window**
7. **Document any production-specific considerations**

## Support

If you encounter any issues during migration or testing:
1. Check the PostgreSQL logs for any errors
2. Verify that all reference data was migrated correctly
3. Ensure that foreign key constraints are not violated
4. Check that the view is returning expected results
5. Review the migration script logs for any warnings or errors
