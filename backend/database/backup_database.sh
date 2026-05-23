#!/bin/bash

###############################################################################
# HU Student Debt Management - Full Database Backup Script
# This script creates comprehensive backups of the PostgreSQL database
# including schema, data, and all recent changes
###############################################################################

set -e  # Exit on error

# Configuration
DB_NAME="${DB_NAME:-hu_student_debt_management}"
DB_USER="${DB_USER:-postgres}"
DB_HOST="${DB_HOST:-localhost}"
DB_PORT="${DB_PORT:-5432}"
BACKUP_DIR="${BACKUP_DIR:-./backups}"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
RETENTION_DAYS="${RETENTION_DAYS:-30}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Logging function
log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $1"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR:${NC} $1"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING:${NC} $1"
}

# Create backup directory if it doesn't exist
mkdir -p "$BACKUP_DIR"

log "Starting database backup for $DB_NAME"

###############################################################################
# 1. Pre-backup Checks
###############################################################################

log "Running pre-backup checks..."

# Check if database exists
DB_EXISTS=$(PGPASSWORD=$PGPASSWORD psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'" 2>/dev/null || echo "")

if [ -z "$DB_EXISTS" ]; then
    error "Database $DB_NAME does not exist"
    exit 1
fi

log "Database $DB_NAME exists"

# Check database connection
if ! PGPASSWORD=$PGPASSWORD psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -c "SELECT 1" > /dev/null 2>&1; then
    error "Cannot connect to database $DB_NAME"
    exit 1
fi

log "Database connection successful"

###############################################################################
# 2. Full Database Backup (Schema + Data)
###############################################################################

log "Creating full database backup (schema + data)..."

FULL_BACKUP_FILE="$BACKUP_DIR/${DB_NAME}_full_${TIMESTAMP}.sql"

if PGPASSWORD=$PGPASSWORD pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
    -d "$DB_NAME" \
    --format=plain \
    --verbose \
    --no-owner \
    --no-acl \
    --file="$FULL_BACKUP_FILE" 2>&1; then
    log "Full backup created: $FULL_BACKUP_FILE"
    
    # Compress the backup
    gzip "$FULL_BACKUP_FILE"
    log "Backup compressed: ${FULL_BACKUP_FILE}.gz"
else
    error "Failed to create full backup"
    exit 1
fi

###############################################################################
# 3. Schema-only Backup
###############################################################################

log "Creating schema-only backup..."

SCHEMA_BACKUP_FILE="$BACKUP_DIR/${DB_NAME}_schema_${TIMESTAMP}.sql"

if PGPASSWORD=$PGPASSWORD pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
    -d "$DB_NAME" \
    --format=plain \
    --schema-only \
    --no-owner \
    --no-acl \
    --file="$SCHEMA_BACKUP_FILE" 2>&1; then
    log "Schema backup created: $SCHEMA_BACKUP_FILE"
    
    # Compress the backup
    gzip "$SCHEMA_BACKUP_FILE"
    log "Schema backup compressed: ${SCHEMA_BACKUP_FILE}.gz"
else
    warn "Failed to create schema-only backup (continuing...)"
fi

###############################################################################
# 4. Data-only Backup
###############################################################################

log "Creating data-only backup..."

DATA_BACKUP_FILE="$BACKUP_DIR/${DB_NAME}_data_${TIMESTAMP}.sql"

if PGPASSWORD=$PGPASSWORD pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
    -d "$DB_NAME" \
    --format=plain \
    --data-only \
    --no-owner \
    --no-acl \
    --file="$DATA_BACKUP_FILE" 2>&1; then
    log "Data backup created: $DATA_BACKUP_FILE"
    
    # Compress the backup
    gzip "$DATA_BACKUP_FILE"
    log "Data backup compressed: ${DATA_BACKUP_FILE}.gz"
else
    warn "Failed to create data-only backup (continuing...)"
fi

###############################################################################
# 5. Table-specific Backups (Critical Tables)
###############################################################################

log "Creating table-specific backups for critical tables..."

CRITICAL_TABLES=(
    "users"
    "students"
    "student_contact_info"
    "student_academic_info"
    "student_clearance"
    "student_withdrawal"
    "student_payment_preferences"
    "departments"
    "campuses"
    "enrollment_statuses"
    "payment_models"
    "living_arrangements"
    "debt_records"
    "payment_history"
    "contracts"
    "cost_shares"
    "semester_amounts"
    "notifications"
)

for table in "${CRITICAL_TABLES[@]}"; do
    TABLE_BACKUP_FILE="$BACKUP_DIR/${table}_${TIMESTAMP}.sql"
    
    # Check if table exists
    TABLE_EXISTS=$(PGPASSWORD=$PGPASSWORD psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
        -d "$DB_NAME" -tAc "SELECT 1 FROM information_schema.tables WHERE table_name='$table' AND table_schema='public'" 2>/dev/null || echo "")
    
    if [ "$TABLE_EXISTS" = "1" ]; then
        if PGPASSWORD=$PGPASSWORD pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
            -d "$DB_NAME" \
            --format=plain \
            --table="public.$table" \
            --no-owner \
            --no-acl \
            --file="$TABLE_BACKUP_FILE" 2>&1; then
            log "Table backup created: $TABLE_BACKUP_FILE"
            
            # Compress the backup
            gzip "$TABLE_BACKUP_FILE"
        else
            warn "Failed to create backup for table $table"
        fi
    else
        log "Table $table does not exist (skipping)"
    fi
done

###############################################################################
# 6. Backup Metadata and Statistics
###############################################################################

log "Creating metadata backup..."

METADATA_FILE="$BACKUP_DIR/${DB_NAME}_metadata_${TIMESTAMP}.txt"

{
    echo "========================================"
    echo "Database Backup Metadata"
    echo "========================================"
    echo "Backup Date: $(date)"
    echo "Database: $DB_NAME"
    echo "Host: $DB_HOST:$DB_PORT"
    echo "User: $DB_USER"
    echo ""
    echo "========================================"
    echo "Database Size"
    echo "========================================"
    PGPASSWORD=$PGPASSWORD psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
        -d "$DB_NAME" -c "SELECT pg_size_pretty(pg_database_size('$DB_NAME')) AS database_size;"
    echo ""
    echo "========================================"
    echo "Table Sizes"
    echo "========================================"
    PGPASSWORD=$PGPASSWORD psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
        -d "$DB_NAME" -c "SELECT schemaname, tablename, pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) AS size FROM pg_tables WHERE schemaname='public' ORDER BY pg_total_relation_size(schemaname||'.'||tablename) DESC;"
    echo ""
    echo "========================================"
    echo "Table Row Counts"
    echo "========================================"
    PGPASSWORD=$PGPASSWORD psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
        -d "$DB_NAME" -c "SELECT schemaname, tablename, n_tup_ins AS row_count FROM pg_stat_user_tables WHERE schemaname='public' ORDER BY n_tup_ins DESC;"
    echo ""
    echo "========================================"
    echo "Schema Version"
    echo "========================================"
    PGPASSWORD=$PGPASSWORD psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" \
        -d "$DB_NAME" -c "SELECT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'departments') AS has_normalized_schema;"
    echo ""
    echo "========================================"
    echo "Backup Files"
    echo "========================================"
    ls -lh "$BACKUP_DIR"/*_${TIMESTAMP}* 2>/dev/null || echo "No backup files found"
} > "$METADATA_FILE"

log "Metadata backup created: $METADATA_FILE"

###############################################################################
# 7. Clean Old Backups
###############################################################################

log "Cleaning backups older than $RETENTION_DAYS days..."

find "$BACKUP_DIR" -name "*.sql.gz" -type f -mtime +$RETENTION_DAYS -delete
find "$BACKUP_DIR" -name "*.txt" -type f -mtime +$RETENTION_DAYS -delete

DELETED_COUNT=$(find "$BACKUP_DIR" -name "*.gz" -type f -mtime +$RETENTION_DAYS | wc -l)
log "Deleted $DELETED_COUNT old backup files"

###############################################################################
# 8. Generate Backup Summary
###############################################################################

log "Generating backup summary..."

SUMMARY_FILE="$BACKUP_DIR/backup_summary_${TIMESTAMP}.txt"

{
    echo "========================================"
    echo "Backup Summary"
    echo "========================================"
    echo "Timestamp: $TIMESTAMP"
    echo "Database: $DB_NAME"
    echo "Host: $DB_HOST:$DB_PORT"
    echo ""
    echo "========================================"
    echo "Backup Files Created"
    echo "========================================"
    ls -lh "$BACKUP_DIR"/*_${TIMESTAMP}* 2>/dev/null | awk '{print $9, "-", $5}'
    echo ""
    echo "========================================"
    echo "Total Backup Size"
    echo "========================================"
    du -sh "$BACKUP_DIR"/*_${TIMESTAMP}* 2>/dev/null | awk '{print $1}'
    echo ""
    echo "========================================"
    echo "Retention Policy"
    echo "========================================"
    echo "Backups older than $RETENTION_DAYS days will be deleted"
    echo ""
    echo "========================================"
    echo "Next Scheduled Backup"
    echo "========================================"
    echo "Run this script again to create the next backup"
} > "$SUMMARY_FILE"

log "Backup summary created: $SUMMARY_FILE"

###############################################################################
# 9. Final Summary
###############################################################################

log "========================================"
log "Backup Completed Successfully"
log "========================================"
log "Backup Directory: $BACKUP_DIR"
log "Timestamp: $TIMESTAMP"
log ""
log "Backup Files:"
ls -lh "$BACKUP_DIR"/*_${TIMESTAMP}* 2>/dev/null | awk '{print "  -", $9, "("$5")"}'
log ""
log "To restore from backup:"
echo "  gunzip -c ${FULL_BACKUP_FILE}.gz | psql -h $DB_HOST -p $DB_PORT -U $DB_USER -d $DB_NAME"
log ""
log "To restore specific table:"
echo "  gunzip -c ${BACKUP_DIR}/students_${TIMESTAMP}.sql.gz | psql -h $DB_HOST -p $DB_PORT -U $DB_USER -d $DB_NAME"
log ""

exit 0
