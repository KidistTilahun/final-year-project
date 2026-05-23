# Full Database Changes Documentation

## Overview
This document provides a comprehensive overview of all database changes made to the HU Student Debt Management system, including the original schema, incremental migrations, and the recent normalization effort.

---

## Database Files Overview

### Core Schema Files
- **`schema.sql`** - Original baseline schema (denormalized students table)
- **`complete_schema.sql`** - Consolidated baseline schema for fresh deployments
- **`normalized_schema.sql`** - New normalized schema following 3NF principles
- **`migrate_to_normalized.sql`** - Migration script to transition from denormalized to normalized structure

### Incremental Migration Files
- **`add_campus_support.sql`** - Added campus support
- **`add_consent_tracking.sql`** - Added consent tracking functionality
- **`add_contracts_table.sql`** - Added contracts table
- **`add_cost_shares_table.sql`** - Added cost_shares table
- **`add_credit_load_adjustment.sql`** - Added credit load adjustment
- **`add_data_retention.sql`** - Added data retention policies
- **`add_department_clearance.sql`** - Added department clearance workflow
- **`add_encryption_fields.sql`** - Added encryption fields
- **`add_erca_fields.sql`** - Added ERCA-specific fields
- **`add_fayda_config.sql`** - Added Fayda payment configuration
- **`add_fcm_token_column.sql`** - Added FCM token for push notifications
- **`add_payment_model_fields.sql`** - Added payment model fields
- **`add_proof_url_to_payment_history.sql`** - Added proof URL to payment history
- **`add_rbac_roles.sql`** - Added RBAC role definitions
- **`add_semester_amounts_table.sql`** - Added semester amounts table
- **`add_soft_delete.sql`** - Implemented soft delete mechanism
- **`add_withdrawal_status_field.sql`** - Added withdrawal status field
- **`add_withdrawal_workflow_fields.sql`** - Added withdrawal workflow fields
- **`migrate_legacy_to_rbac_schema.sql`** - Migrated legacy schema to RBAC

### Utility Files
- **`notifications_schema.sql`** - Notifications schema
- **`seed_test_data.sql`** - Test data seeding
- **`verify_sd_logic.sql`** - Soft delete verification logic

### Documentation
- **`NORMALIZATION_SUMMARY.md`** - Detailed normalization implementation summary
- **`FULL_DATABASE_CHANGES.md`** - This document

---

## Original Schema Structure (Denormalized)

### Core Tables

#### users
```sql
- user_id (SERIAL PRIMARY KEY)
- firebase_uid (VARCHAR UNIQUE)
- email (VARCHAR UNIQUE)
- full_name (VARCHAR)
- role (VARCHAR) - CHECK constraint for valid roles
- department (VARCHAR)
- fcm_token (TEXT)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### students (Denormalized)
```sql
- student_id (SERIAL PRIMARY KEY)
- user_id (INTEGER REFERENCES users)
- student_number (VARCHAR UNIQUE)
- full_name (VARCHAR)
- email (VARCHAR)
- phone (VARCHAR)
- tin (VARCHAR)
- department (VARCHAR)
- campus (VARCHAR)
- living_arrangement (VARCHAR)
- enrollment_year (INTEGER)
- batch_year (INTEGER)
- enrollment_date (TIMESTAMP)
- enrollment_status (VARCHAR)
- clearance_status (VARCHAR)
- department_clearance (VARCHAR)
- credit_load (NUMERIC)
- credits_registered (INTEGER)
- tuition_share_percent (NUMERIC)
- payment_model (VARCHAR)
- pre_payment_amount (DECIMAL)
- pre_payment_date (TIMESTAMP)
- pre_payment_clearance (BOOLEAN)
- graduation_date (DATE)
- repayment_start_date (TIMESTAMP)
- withdrawal_requested_at (TIMESTAMP)
- department_withdrawal_approved (BOOLEAN)
- finance_withdrawal_approved (BOOLEAN)
- registrar_withdrawal_processed (BOOLEAN)
- withdrawal_status (VARCHAR)
- preparatory_school (VARCHAR)
- cost_sharing_statement_accepted (BOOLEAN)
- cost_sharing_accepted_date (TIMESTAMP)
- cost_sharing_statement_generated_date (TIMESTAMP)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### debt_records
```sql
- debt_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students)
- initial_amount (DECIMAL)
- current_balance (DECIMAL)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### payment_history
```sql
- payment_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students)
- amount (DECIMAL)
- payment_date (TIMESTAMP)
- transaction_ref (VARCHAR)
- proof_url (VARCHAR)
- created_at (TIMESTAMP)
```

#### contracts
```sql
- contract_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students)
- university_name (VARCHAR)
- program (VARCHAR)
- academic_year (INTEGER)
- tuition_share_percent (NUMERIC)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### cost_shares
```sql
- share_id (SERIAL PRIMARY KEY)
- program (VARCHAR)
- academic_year (INTEGER)
- tuition_cost_per_year (DECIMAL)
- boarding_cost_per_year (DECIMAL)
- food_cost_per_month (DECIMAL)
- health_insurance_fee (DECIMAL)
- other_fees (DECIMAL)
```

#### semester_amounts
```sql
- amount_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students)
- academic_year (INTEGER)
- semester (VARCHAR)
- tuition_share_percent (NUMERIC)
- tuition_cost_per_semester (DECIMAL)
- boarding_cost_per_semester (DECIMAL)
- food_cost_per_semester (DECIMAL)
- health_insurance_fee (DECIMAL)
- other_fees (DECIMAL)
```

#### notifications
```sql
- notification_id (SERIAL PRIMARY KEY)
- user_id (INTEGER REFERENCES users)
- title (VARCHAR)
- body (TEXT)
- type (VARCHAR)
- data (JSONB)
- read (BOOLEAN)
- created_at (TIMESTAMP)
```

#### fayda_config
```sql
- config_id (SERIAL PRIMARY KEY)
- merchant_code (VARCHAR)
- api_key (VARCHAR)
- api_secret (VARCHAR)
- is_active (BOOLEAN)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### historical_payments
```sql
- historical_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students)
- amount (DECIMAL)
- payment_date (TIMESTAMP)
- transaction_ref (VARCHAR)
- created_at (TIMESTAMP)
```

#### cost_sharing_statement_audit
```sql
- audit_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students)
- generated_at (TIMESTAMP)
- generated_by (INTEGER REFERENCES users)
- statement_data (JSONB)
```

---

## Normalized Schema Structure (3NF)

### Reference Tables (Lookup Tables)

#### departments
```sql
- department_id (SERIAL PRIMARY KEY)
- department_name (VARCHAR UNIQUE)
- department_code (VARCHAR UNIQUE)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### campuses
```sql
- campus_id (SERIAL PRIMARY KEY)
- campus_name (VARCHAR UNIQUE)
- campus_code (VARCHAR UNIQUE)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### enrollment_statuses
```sql
- status_id (SERIAL PRIMARY KEY)
- status_name (VARCHAR UNIQUE)
- status_description (TEXT)
- is_active (BOOLEAN)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### payment_models
```sql
- model_id (SERIAL PRIMARY KEY)
- model_name (VARCHAR UNIQUE)
- model_description (TEXT)
- is_active (BOOLEAN)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### living_arrangements
```sql
- arrangement_id (SERIAL PRIMARY KEY)
- arrangement_name (VARCHAR UNIQUE)
- arrangement_description (TEXT)
- is_active (BOOLEAN)
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

### Student-Related Tables

#### students (Core)
```sql
- student_id (SERIAL PRIMARY KEY)
- user_id (INTEGER REFERENCES users)
- student_number (VARCHAR UNIQUE)
- department_id (INTEGER REFERENCES departments)
- campus_id (INTEGER REFERENCES campuses)
- enrollment_status_id (INTEGER REFERENCES enrollment_statuses)
- enrollment_year (INTEGER)
- batch_year (INTEGER)
- enrollment_date (TIMESTAMP)
- preparatory_school (VARCHAR)
- deleted_at (TIMESTAMP) - Soft delete support
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
```

#### student_contact_info
```sql
- contact_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students ON DELETE CASCADE)
- phone (VARCHAR)
- tin (VARCHAR)
- living_arrangement_id (INTEGER REFERENCES living_arrangements)
- deleted_at (TIMESTAMP) - Soft delete support
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
- CONSTRAINT uq_student_contact UNIQUE (student_id)
```

#### student_academic_info
```sql
- academic_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students ON DELETE CASCADE)
- credit_load (NUMERIC)
- credits_registered (INTEGER)
- graduation_date (DATE)
- repayment_start_date (TIMESTAMP)
- deleted_at (TIMESTAMP) - Soft delete support
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
- CONSTRAINT uq_student_academic UNIQUE (student_id)
```

#### student_clearance
```sql
- clearance_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students ON DELETE CASCADE)
- clearance_status (VARCHAR)
- department_clearance (VARCHAR)
- cost_sharing_statement_accepted (BOOLEAN)
- cost_sharing_accepted_date (TIMESTAMP)
- cost_sharing_statement_generated_date (TIMESTAMP)
- deleted_at (TIMESTAMP) - Soft delete support
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
- CONSTRAINT uq_student_clearance UNIQUE (student_id)
- CONSTRAINT student_clearance_status_check CHECK (clearance_status IN ('PENDING', 'CLEARED', 'WAIVED'))
- CONSTRAINT student_department_clearance_check CHECK (department_clearance IN ('PENDING', 'APPROVED', 'REJECTED'))
```

#### student_withdrawal
```sql
- withdrawal_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students ON DELETE CASCADE)
- withdrawal_requested_at (TIMESTAMP)
- department_withdrawal_approved (BOOLEAN)
- finance_withdrawal_approved (BOOLEAN)
- registrar_withdrawal_processed (BOOLEAN)
- withdrawal_status (VARCHAR)
- deleted_at (TIMESTAMP) - Soft delete support
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
- CONSTRAINT uq_student_withdrawal UNIQUE (student_id)
```

#### student_payment_preferences
```sql
- preference_id (SERIAL PRIMARY KEY)
- student_id (INTEGER REFERENCES students ON DELETE CASCADE)
- payment_model_id (INTEGER REFERENCES payment_models)
- tuition_share_percent (NUMERIC)
- pre_payment_amount (DECIMAL)
- pre_payment_date (TIMESTAMP)
- pre_payment_clearance (BOOLEAN)
- deleted_at (TIMESTAMP) - Soft delete support
- created_at (TIMESTAMP)
- updated_at (TIMESTAMP)
- CONSTRAINT uq_student_payment_preferences UNIQUE (student_id)
- CONSTRAINT student_tuition_share_percent_check CHECK (tuition_share_percent BETWEEN 0 AND 100)
```

### Backward Compatibility View

#### students_view
A view that mimics the old denormalized students table structure for backward compatibility with existing queries and applications.

---

## Key Changes Summary

### 1. Normalization Changes
- **Split students table** into 6 related tables (students, student_contact_info, student_academic_info, student_clearance, student_withdrawal, student_payment_preferences)
- **Created 5 reference tables** (departments, campuses, enrollment_statuses, payment_models, living_arrangements)
- **Added foreign key constraints** to ensure referential integrity
- **Created backward compatibility view** (students_view) to maintain existing functionality
- **Added soft delete support** to all student-related tables

### 2. Incremental Additions
- **Soft delete mechanism** - Implemented via updatable views for critical tables
- **Campus support** - Added campus field and campus-specific logic
- **Consent tracking** - Added consent management functionality
- **Contracts table** - Added contract management for students
- **Cost sharing** - Added cost_shares and semester_amounts tables
- **Credit load adjustment** - Added credit load tracking
- **Data retention** - Added data retention policies
- **Department clearance** - Added department clearance workflow
- **Encryption fields** - Added encrypted data fields
- **ERCA fields** - Added ERCA-specific reporting fields
- **Fayda configuration** - Added Fayda payment gateway configuration
- **FCM tokens** - Added push notification support
- **Payment models** - Added pre-payment, post-graduation, and hybrid payment models
- **Proof URLs** - Added payment proof document storage
- **RBAC roles** - Added role-based access control
- **Withdrawal workflow** - Added comprehensive withdrawal request workflow

### 3. Backend API Changes
All backend API endpoints updated to support both old and normalized schemas:
- **studentRoutes.js** - withdrawal operations, cost-breakdown
- **dbController.js** - debt balance queries
- **registrarRoutes.js** - enrollment status, clearance operations
- **departmentRoutes.js** - students list, department clearance, withdrawal approval
- **adminRoutes.js** - students list, student creation, student deletion

### 4. Soft Delete Implementation
The soft delete mechanism uses updatable views to automatically filter deleted records:
- Original tables renamed to `_table_name_data`
- Views created with original table names
- Views automatically filter `WHERE deleted_at IS NULL`
- Indexes created on `deleted_at` for performance
- Applied to: users, students, debt_records, notifications, semester_amounts, fayda_config

---

## Migration Path

### From Original to Normalized Schema

1. **Backup existing data** - Creates backup tables for all dependent tables
2. **Create new normalized tables** - Creates all new tables with proper constraints
3. **Populate reference tables** - Inserts reference data from existing values
4. **Migrate student data** - Transforms and migrates data to new structure
5. **Update foreign keys** - Updates dependent tables to use new foreign key structure
6. **Drop old tables** - Removes old denormalized tables
7. **Create view** - Creates backward compatibility view
8. **Recreate triggers** - Recreates triggers for the new schema

### Rollback Plan
If issues arise:
1. Drop new tables and view
2. Rename backup tables back to original names
3. Recreate old triggers
4. Verify data integrity

---

## Data Integrity Features

### Foreign Key Constraints
- All student-related tables have proper foreign key constraints
- ON DELETE CASCADE for dependent student tables
- ON DELETE SET NULL for reference tables

### Check Constraints
- Clearance status validation
- Department clearance validation
- Tuition share percentage range validation
- Payment model validation

### Unique Constraints
- Student numbers are unique
- Email addresses are unique
- Firebase UIDs are unique
- One-to-one relationships enforced via unique constraints

### Indexes
- Foreign key columns indexed
- Frequently queried columns indexed
- Composite indexes for common query patterns
- Partial indexes for soft delete filtering

---

## Performance Considerations

### Normalization Benefits
- Reduced data redundancy
- Smaller table sizes for faster scans
- Better cache utilization
- More efficient updates (less data to modify)
- Easier to maintain and extend

### Potential Performance Impact
- More JOINs required for complex queries
- Need to ensure proper indexing on foreign keys
- View-based soft delete adds a layer of abstraction

### Mitigation Strategies
- Created comprehensive indexes on all foreign keys
- Used backward compatibility view for gradual migration
- Implemented conditional schema detection in API
- Can use materialized views for complex reporting queries

---

## Security Features

### Soft Delete
- Records are never actually deleted
- Can recover deleted data if needed
- Audit trail maintained
- GDPR compliance support

### Encryption
- Sensitive fields can be encrypted
- Encryption fields added for PII
- Key management through encryption utility

### Data Retention
- Configurable retention policies
- Automated cleanup of old data
- Compliance with data protection regulations

---

## Backup and Recovery

### Recommended Backup Strategy
1. **Full database backup** before any schema changes
2. **Incremental backups** during migration
3. **Point-in-time recovery** capability
4. **Test restore procedures** regularly

### Backup Script
See `backup_database.sh` for automated backup procedures.

---

## Testing Checklist

### Schema Validation
- [ ] All tables created successfully
- [ ] All foreign key constraints valid
- [ ] All check constraints valid
- [ ] All indexes created
- [ ] View returns expected results

### Data Migration
- [ ] All student data migrated
- [ ] Reference data populated correctly
- [ ] Foreign key relationships maintained
- [ ] No data loss during migration
- [ ] Data integrity verified

### API Functionality
- [ ] Student login works
- [ ] Cost breakdown retrieval works
- [ ] Debt balance retrieval works
- [ ] Withdrawal request submission works
- [ ] Department clearance operations work
- [ ] Registrar operations work
- [ ] Admin student creation works
- [ ] Admin student deletion works

### Performance
- [ ] Query performance acceptable
- [ ] Indexes being used effectively
- [ ] No slow queries identified
- [ ] Response times within SLA

---

## Maintenance Notes

### Regular Maintenance Tasks
1. Monitor table sizes and growth patterns
2. Review and optimize indexes periodically
3. Analyze slow query logs
4. Update statistics regularly
5. Check for orphaned records

### Schema Evolution
- Use migration scripts for all schema changes
- Maintain backward compatibility when possible
- Document all changes thoroughly
- Test changes in development first
- Plan for rollback scenarios

---

## Contact and Support

For questions or issues related to the database schema:
- Review the NORMALIZATION_SUMMARY.md for detailed normalization information
- Check the migration script for specific implementation details
- Consult the original schema.sql for baseline structure
- Review individual migration files for incremental changes
