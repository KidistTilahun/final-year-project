# HU Student Debt Management System
## Chapter Six: System Maintenance Strategy

**Institution:** Hawassa University
**System:** HU Student Debt Management System
**Regulation Basis:** Ethiopian Council of Ministers Regulation No. 447/2024

---

## Table of Contents

1. [6.1 System Modification Strategy](#61-system-modification-strategy)
2. [6.2 Backup and Recovery Strategy](#62-backup-and-recovery-strategy)

---

## 6.1 System Modification Strategy

### Overview

The HU Student Debt System is designed for long-term evolution. It will need to grow as the university expands from the IoT Campus pilot to a full university-wide rollout, as Ethiopian regulations change, and as new payment methods and integrations become available. The modification strategy is built on three principles:

1. **Additive changes only** — new features add to the system without breaking existing functionality
2. **Schema migrations are append-only** — database changes are never made by editing existing files
3. **Backward compatibility** — the API and mobile app are versioned so older app installs continue to work during transition periods

---

### 6.1.1 Database Modification Strategy

All database changes follow the **incremental migration pattern**. The `backend/database/` directory contains 36 migration files accumulated over the project lifetime, each representing one discrete change:

```
backend/database/
  schema.sql                          ← baseline schema (fresh install)
  complete_schema.sql                 ← consolidated current state
  add_campus_support.sql              ← added campus field
  add_contracts_table.sql             ← added contracts
  add_withdrawal_workflow_fields.sql  ← added withdrawal state machine
  add_semester_amounts_table.sql      ← added per-semester cost config
  add_soft_delete.sql                 ← added soft-delete views
  add_encryption_fields.sql           ← added AES-256 encrypted columns
  add_must_reset_password.sql         ← added first-login password flag
  rename_semester_amounts.sql         ← renamed table to avoid Supabase collision
  ... (36 files total)
```

**Rules for database modifications:**

| Rule | Rationale |
|------|-----------|
| Never edit an existing migration file | Existing deployments have already applied it |
| Name new files descriptively with `add_`, `fix_`, or `migrate_` prefix | Makes the history readable |
| Use `IF NOT EXISTS` / `IF EXISTS` in all DDL | Makes migrations idempotent (safe to re-run) |
| Use `ALTER TABLE ... ADD COLUMN IF NOT EXISTS` | Never fails on already-migrated databases |
| Wrap each migration in `BEGIN; ... COMMIT;` | Atomic — either fully applied or fully rolled back |
| Update `complete_schema.sql` after each migration | Keeps the consolidated schema current for fresh installs |

**Example: Adding a new column for a future feature**

```sql
-- backend/database/add_graduation_clearance_date.sql
BEGIN;

ALTER TABLE public.students
  ADD COLUMN IF NOT EXISTS graduation_clearance_date
    TIMESTAMP WITHOUT TIME ZONE DEFAULT NULL;

CREATE INDEX IF NOT EXISTS idx_students_graduation_clearance_date
  ON public.students (graduation_clearance_date);

COMMENT ON COLUMN public.students.graduation_clearance_date
  IS 'Date when registrar granted graduation clearance. NULL = not yet cleared.';

COMMIT;
```

**Applying a migration:**
```bash
# Apply to production (Supabase SQL Editor or psql)
psql -d $SUPABASE_DATABASE_URL -f backend/database/add_graduation_clearance_date.sql

# Verify it applied
psql -d $SUPABASE_DATABASE_URL -c "\d public.students" | grep graduation_clearance_date
```

---

### 6.1.2 Backend API Modification Strategy

The backend follows a **route-per-resource** pattern. Adding a new feature means:

1. Create a new route file in `backend/api/routes/` (e.g., `scholarshipRoutes.js`)
2. Create a controller in `backend/api/controllers/` if business logic is complex
3. Mount the route in `server.js`:
   ```javascript
   const scholarshipRoutes = require('./routes/scholarshipRoutes');
   app.use('/api/scholarship', scholarshipRoutes);
   ```
4. Apply the corresponding database migration
5. Deploy — Render auto-deploys on push to `main`

**Modifying an existing endpoint:**

- **Non-breaking changes** (adding optional fields to a response, adding optional query params): deploy directly
- **Breaking changes** (removing fields, changing field types): version the endpoint as `/api/v2/...` and keep the old version running until all clients have updated

**Schema-safe coding** — the backend checks column existence before using new columns, so a new feature can be deployed before its migration is applied:

```javascript
const hasNewColumn = await hasColumn('students', 'graduation_clearance_date');
const expr = hasNewColumn ? 's.graduation_clearance_date' : 'NULL::timestamp';
```

This means the API and database migration can be deployed independently without downtime.

---

### 6.1.3 Admin Dashboard Modification Strategy

The React admin dashboard uses **component-based architecture**. Adding a new feature means:

1. Create a new component in `student-debt-admin/src/components/`
2. Add a route in `App.tsx`
3. Add a navigation item in `AdminLayout.tsx` for the appropriate role
4. Create a React Query hook in `src/hooks/` for any new API calls
5. Run `npm run build` to verify the build passes
6. Push to `main` — Render auto-deploys the static site

**Modifying an existing component:**

- Use `str_replace` or targeted edits — never rewrite a component from scratch unless necessary
- Run `npx tsc --noEmit` and `npm run lint` before committing to catch type errors early
- Test in the dev server (`npm run dev`) against the staging API before pushing

---

### 6.1.4 Flutter Mobile App Modification Strategy

The Flutter app uses **screen-based architecture**. Adding a new feature means:

1. Create a new screen in `frontend/mobile_app/lib/screens/`
2. Add a service method in `lib/services/` for any new API calls
3. Add navigation from the appropriate existing screen
4. Run `flutter analyze` to check for lint errors
5. Build and test on a physical device: `flutter build apk --release`
6. Distribute the new APK through the university portal

**Versioning:** Update `version` in `pubspec.yaml` for every release:
```yaml
version: 1.1.0+2   # format: major.minor.patch+buildNumber
```

Students are notified of updates through the university portal and in-app banners.

---

### 6.1.5 Planned Future Modifications

The following enhancements are planned for future releases, in priority order:

| Priority | Feature | Description |
|----------|---------|-------------|
| High | SIS Integration | Direct API link with the university's Student Information System to automate enrollment data sync and eliminate manual student import |
| High | University-wide rollout | Expand from IoT Campus pilot to all 8 Hawassa University campuses (40,000+ students) |
| High | Fayda National ID verification | Complete the Fayda integration stub to verify student identity against the national ID database |
| Medium | iOS mobile app | Extend the Flutter app to iOS for students using iPhones |
| Medium | Redis cache | Add Redis for shared rate-limit state and cache across multiple backend instances |
| Medium | Biometric authentication | Add fingerprint/face authentication to the mobile app |
| Medium | Ministry of Revenue API | Direct ERCA submission via API instead of CSV export |
| Low | Progressive Web App (PWA) | Web version of the student app for students without Android devices |
| Low | SMS notifications | Fallback notifications via SMS for students without smartphones |

**Modification process for each planned feature:**

```
1. Write a feature specification (requirements + API design)
2. Create the database migration file(s)
3. Implement backend route(s) with authentication and tests
4. Implement admin dashboard component(s)
5. Implement Flutter screen(s)
6. Test end-to-end in staging environment
7. Deploy backend and dashboard (auto-deploy on push)
8. Distribute updated APK to students
```

---

### 6.1.6 Dependency Upgrade Strategy

All three codebases pin exact or near-exact dependency versions to prevent unexpected breaking changes:

```json
// backend/package.json — pinned minor versions
"express": "^4.18.2",
"firebase-admin": "^13.8.0",
"pg": "^8.11.3"

// student-debt-admin/package.json
"react": "^19.2.4",
"@tanstack/react-query": "^5.90.5"
```

**Upgrade procedure:**
1. Run `npm outdated` (backend/dashboard) or `flutter pub outdated` (mobile) to identify available upgrades
2. Upgrade one dependency at a time in a feature branch
3. Run the full test suite and lint checks
4. Test manually in the dev environment
5. Merge to `main` only after all checks pass

**Security patches** — dependencies with known CVEs are upgraded immediately, regardless of the normal release cycle.

---

### 6.1.7 Environment Configuration Management

Environment variables are managed in Render's dashboard and never stored in source code. When adding a new configuration variable:

1. Add it to `backend/render.yaml` as a comment (with `sync: false` for secrets):
   ```yaml
   # - key: NEW_FEATURE_API_KEY
   #   sync: false
   ```
2. Set the actual value in Render → Environment tab
3. Document it in `README.md` under the environment variables table
4. Add a startup check in `startupChecks.js` if it is required in production:
   ```javascript
   if (!process.env.NEW_FEATURE_API_KEY?.trim()) {
     console.error('[startup] NEW_FEATURE_API_KEY is required in production.');
   }
   ```

---

## 6.2 Backup and Recovery Strategy

### Overview

The backup strategy operates at three independent levels — database, application code, and configuration — so that any component can be restored independently without affecting the others.

```
┌─────────────────────────────────────────────────────────────┐
│  BACKUP LAYERS                                              │
│                                                             │
│  Layer 1: Database (Supabase)                               │
│  ├─ Continuous WAL archiving (point-in-time recovery)       │
│  ├─ Daily automated snapshots (7-day retention)             │
│  └─ Manual export via pg_dump                               │
│                                                             │
│  Layer 2: Application Code (GitHub)                         │
│  ├─ Full git history on every push                          │
│  ├─ Tagged releases for each production deployment          │
│  └─ Complete schema reconstruction from migration files     │
│                                                             │
│  Layer 3: Configuration (Render + local)                    │
│  ├─ Environment variables stored in Render dashboard        │
│  ├─ render.yaml committed to git (non-secret values)        │
│  └─ Firebase service account backed up securely offline     │
└─────────────────────────────────────────────────────────────┘
```

---

### 6.2.1 Database Backup Strategy

#### Automated Backups (Supabase)

Supabase provides two levels of automated database backup:

| Backup Type | Frequency | Retention | Recovery Granularity |
|-------------|-----------|-----------|---------------------|
| Daily snapshots | Every 24 hours | 7 days | Restore to any daily snapshot |
| Point-in-time recovery (PITR) | Continuous WAL archiving | 7 days | Restore to any minute within the window |

**How to restore from a Supabase snapshot:**
1. Go to Supabase → Project Settings → Backups
2. Select the snapshot date/time to restore to
3. Click **Restore** — Supabase creates a new database instance from the snapshot
4. Update `SUPABASE_DATABASE_URL` in Render to point to the restored instance
5. Trigger a Render redeploy

#### Manual Database Export

For additional protection, a full database dump can be exported at any time:

```bash
# Export full database (schema + data)
pg_dump $SUPABASE_DATABASE_URL \
  --no-owner \
  --no-acl \
  --format=custom \
  --file=hu_debt_backup_$(date +%Y%m%d_%H%M%S).dump

# Export schema only (for documentation)
pg_dump $SUPABASE_DATABASE_URL \
  --schema-only \
  --no-owner \
  --file=hu_debt_schema_$(date +%Y%m%d).sql

# Export data only (for migration)
pg_dump $SUPABASE_DATABASE_URL \
  --data-only \
  --no-owner \
  --file=hu_debt_data_$(date +%Y%m%d).sql
```

The `backend/database/full_dump.sql` file in the repository is a reference dump of the complete database state at a known-good point.

#### Pre-Migration Backup

Before applying any database migration, a backup is taken:

```bash
# 1. Take a backup before the migration
pg_dump $SUPABASE_DATABASE_URL --format=custom --file=pre_migration_$(date +%Y%m%d).dump

# 2. Apply the migration
psql -d $SUPABASE_DATABASE_URL -f backend/database/add_new_feature.sql

# 3. Verify the migration succeeded
psql -d $SUPABASE_DATABASE_URL -c "SELECT COUNT(*) FROM public.students;"

# 4. If the migration failed, restore from the pre-migration backup
pg_restore --clean --no-owner -d $SUPABASE_DATABASE_URL pre_migration_$(date +%Y%m%d).dump
```

#### Data Migration Tool

The `backend/migrate-db.js` script migrates data between two PostgreSQL databases. This is used when moving from one Supabase project to another (e.g., upgrading to a paid plan or changing regions):

```bash
# Migrate all tables from source to target database
SOURCE_DATABASE_URL=postgres://... \
TARGET_DATABASE_URL=postgres://... \
node backend/migrate-db.js

# Migrate specific tables only
SOURCE_DATABASE_URL=postgres://... \
TARGET_DATABASE_URL=postgres://... \
MIGRATION_TABLES=users,students,debt_records,payment_history \
node backend/migrate-db.js
```

The script:
1. Reads the column list from the source database (not hardcoded)
2. Copies all rows using parameterized INSERT statements
3. Resets all SERIAL sequences to the correct next value after migration
4. Skips tables that don't exist in the source (safe for partial migrations)

---

### 6.2.2 Application Code Backup Strategy

The entire application codebase is stored in a Git repository on GitHub. Every commit is a complete snapshot of the code at that point in time.

**Tagging releases:**

```bash
# Tag every production deployment
git tag -a v1.2.0 -m "Release v1.2.0: Add withdrawal workflow"
git push origin v1.2.0
```

**Rolling back to a previous version:**

```bash
# View available tags
git tag -l

# Roll back to a specific release
git checkout v1.1.0

# Or roll back the last N commits
git revert HEAD~3..HEAD
git push origin main
# Render auto-deploys the reverted code
```

**Schema reconstruction from migrations:**

If the database is completely lost, the full schema can be reconstructed from the migration files:

```bash
# Create a fresh database and apply the complete schema
psql -d $NEW_DATABASE_URL -f backend/database/complete_schema.sql

# Then restore data from the most recent backup
pg_restore --no-owner -d $NEW_DATABASE_URL latest_backup.dump
```

---

### 6.2.3 Configuration Backup Strategy

#### Environment Variables

All environment variables are documented in `render.yaml` (non-secret values) and `README.md`. Secret values (`SUPABASE_DATABASE_URL`, `SYNC_SECRET`, `CHAPA_SECRET_KEY`, Firebase credentials) are stored only in Render's encrypted environment store.

**Backup procedure for secrets:**
1. Export all environment variable names and non-secret values from Render → Environment
2. Store secret values in a password manager (e.g., Bitwarden, 1Password) accessible to the IT department
3. Keep a printed copy of critical secrets in a physically secured location at the university

#### Firebase Service Account

The Firebase service account JSON is the most critical credential — losing it means the backend cannot verify tokens or send push notifications.

**Backup procedure:**
1. Download the service account JSON from Firebase Console → Project Settings → Service Accounts
2. Store an encrypted copy in the university's secure file storage
3. Keep a second copy with the IT department head
4. Rotate the service account key annually or immediately if a breach is suspected

---

### 6.2.4 Recovery Procedures

#### Scenario 1: Database Corruption or Accidental Data Deletion

**Symptoms:** Missing records, incorrect balances, constraint violations in logs

**Recovery steps:**
```
1. Identify the time of corruption from system_logs:
   SELECT * FROM public.system_logs
   WHERE severity IN ('error', 'critical')
   ORDER BY occurred_at DESC LIMIT 50;

2. Use Supabase PITR to restore to 5 minutes before the corruption:
   Supabase → Settings → Backups → Point-in-time recovery → Select timestamp

3. Verify data integrity after restore:
   SELECT COUNT(*) FROM public.students;
   SELECT COUNT(*) FROM public.debt_records WHERE current_balance < 0;
   SELECT COUNT(*) FROM public.payment_history WHERE status IS NULL;

4. Update SUPABASE_DATABASE_URL in Render if a new database instance was created

5. Trigger Render redeploy to reconnect the backend
```

**Recovery Time Objective (RTO):** 30–60 minutes
**Recovery Point Objective (RPO):** Up to 1 minute (PITR) or up to 24 hours (daily snapshot)

---

#### Scenario 2: Backend API Failure (Render Service Down)

**Symptoms:** API returns 502/503, students cannot log in or view balances

**Recovery steps:**
```
1. Check Render dashboard for deployment status and error logs

2. If a bad deployment caused the failure, roll back:
   Render → Service → Deploys → Select last working deploy → Rollback

3. If the issue is a code bug, revert in git:
   git revert HEAD
   git push origin main
   (Render auto-deploys the revert)

4. If the database connection is the issue, verify SUPABASE_DATABASE_URL:
   curl https://final-year-project-r2h8.onrender.com/api/health/full
   Check "database" status in the response

5. If Firebase is the issue, verify the service account credentials in Render environment
```

**RTO:** 5–15 minutes (Render rollback is near-instant)

---

#### Scenario 3: Complete System Loss (All Services Down)

**Symptoms:** Both Render services down, database inaccessible

**Recovery steps:**
```
1. Create a new Supabase project (EU West region)

2. Apply the complete schema:
   psql -d $NEW_SUPABASE_URL -f backend/database/complete_schema.sql

3. Restore data from the most recent backup:
   pg_restore --no-owner -d $NEW_SUPABASE_URL latest_backup.dump

4. Create new Render services from the GitHub repository:
   - Backend: Web Service, rootDir=backend, buildCommand=npm install, startCommand=node api/server.js
   - Dashboard: Static Site, rootDir=student-debt-admin, buildCommand=npm run build, publishDir=build

5. Set all environment variables in Render from the backup record

6. Verify with health check:
   curl https://new-backend-url.onrender.com/api/health/full

7. Update DNS / notify users of the new URL if it changed
```

**RTO:** 2–4 hours
**RPO:** Up to 24 hours (last daily snapshot)

---

#### Scenario 4: Mobile App Corruption (APK Issue)

**Symptoms:** Students cannot install or run the app after an update

**Recovery steps:**
```
1. Identify the last working APK version from git tags:
   git tag -l | sort -V | tail -5

2. Check out the last working version:
   git checkout v1.x.x

3. Build the recovery APK:
   cd frontend/mobile_app
   flutter build apk --release

4. Upload the recovery APK to the university portal

5. Notify students via SMS or email to download the recovery version

6. Fix the issue in a new branch, test thoroughly, then release v1.x.x+1
```

---

### 6.2.5 Backup Schedule Summary

| Component | Backup Method | Frequency | Retention | Responsible |
|-----------|--------------|-----------|-----------|-------------|
| PostgreSQL database | Supabase automated snapshots | Daily | 7 days | Supabase (automatic) |
| PostgreSQL database | Supabase PITR (WAL) | Continuous | 7 days | Supabase (automatic) |
| PostgreSQL database | Manual `pg_dump` | Before each migration | Indefinite | IT Department |
| Application code | Git commits + tags | Every push | Indefinite | GitHub (automatic) |
| Environment variables | Password manager | When changed | Indefinite | IT Department |
| Firebase service account | Encrypted file storage | Annually + on rotation | Indefinite | IT Department |
| APK releases | University portal + git tags | Each release | Indefinite | IT Department |

---

### 6.2.6 Disaster Recovery Testing

The backup and recovery procedures are tested at the start of each academic year:

| Test | Procedure | Pass Criteria |
|------|-----------|--------------|
| Database restore | Restore from daily snapshot to a test Supabase project | All tables present, row counts match |
| PITR restore | Restore to a specific minute using WAL | Data matches expected state at that timestamp |
| Code rollback | Roll back to previous git tag on Render | Health check passes, API responds correctly |
| Data migration | Run `migrate-db.js` from source to test database | All rows migrated, sequences reset correctly |
| Schema reconstruction | Apply `complete_schema.sql` to empty database | All tables, indexes, and triggers created |

Results of each test are recorded in the IT department's maintenance log.
