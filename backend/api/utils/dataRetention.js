const pool = require('../config/db');
const { logAuditEvent } = require('./complianceAudit');

/**
 * Data Retention and Automated Cleanup Service
 * Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
 * Manages automated data deletion based on retention policies
 */

// Retention periods (in months) per data category
const RETENTION_PERIODS = {
  FINANCIAL: 84, // 7 years for payment records
  ACADEMIC: 120, // 10 years for academic records
  CONTACT: 24, // 2 years for notifications
  AUDIT: 120, // 10 years for audit logs
  CONSENT: 120, // 10 years for consent records
  GENERAL: 60 // 5 years default
};

/**
 * Get all active retention policies
 * @returns {Promise<Array>} - Retention policies
 */
async function getRetentionPolicies() {
  try {
    const result = await pool.query(
      `SELECT * FROM public.data_retention_policies 
       WHERE is_active = true 
       ORDER BY table_name, data_category`
    );
    return result.rows;
  } catch (error) {
    console.error('Failed to get retention policies:', error);
    throw new Error('Failed to retrieve retention policies');
  }
}

/**
 * Add or update a retention policy
 * @param {Object} params - Policy parameters
 * @returns {Promise<Object>} - Created/updated policy
 */
async function upsertRetentionPolicy({
  tableName,
  dataCategory,
  retentionPeriodMonths,
  retentionBasis,
  isActive = true
}) {
  try {
    const result = await pool.query(
      `INSERT INTO public.data_retention_policies (
        table_name, data_category, retention_period_months, 
        retention_basis, is_active, created_at, updated_at
      ) VALUES ($1, $2, $3, $4, $5, NOW(), NOW())
      ON CONFLICT (table_name, data_category) 
      DO UPDATE SET
        retention_period_months = EXCLUDED.retention_period_months,
        retention_basis = EXCLUDED.retention_basis,
        is_active = EXCLUDED.is_active,
        updated_at = NOW()
      RETURNING *`,
      [tableName, dataCategory, retentionPeriodMonths, retentionBasis, isActive]
    );

    // Log the policy change
    await logAuditEvent({
      userId: null,
      actorUserId: null,
      category: 'CONFIGURATION_CHANGE',
      action: 'UPDATE_RETENTION_POLICY',
      resourceType: 'RETENTION_POLICY',
      resourceId: result.rows[0].policy_id,
      severity: 'medium',
      success: true,
      metadata: {
        tableName,
        dataCategory,
        retentionPeriodMonths,
        retentionBasis
      }
    });

    return result.rows[0];
  } catch (error) {
    console.error('Failed to upsert retention policy:', error);
    throw new Error('Failed to update retention policy');
  }
}

/**
 * Perform automated data cleanup based on retention policies
 * @returns {Promise<Object>} - Cleanup results
 */
async function performAutomatedCleanup() {
  try {
    const results = {
      startTime: new Date(),
      tablesProcessed: [],
      totalRecordsDeleted: 0,
      errors: []
    };

    // Call the SQL function for cleanup
    const cleanupResult = await pool.query(
      'SELECT * FROM public.perform_data_cleanup()'
    );

    results.tablesProcessed = cleanupResult.rows;
    results.totalRecordsDeleted = cleanupResult.rows.reduce(
      (sum, row) => sum + row.records_deleted, 0
    );

    results.endTime = new Date();
    results.duration = results.endTime - results.startTime;

    // Log the cleanup operation
    await logAuditEvent({
      userId: null,
      actorUserId: null,
      category: 'CONFIGURATION_CHANGE',
      action: 'AUTOMATED_DATA_CLEANUP',
      resourceType: 'SYSTEM',
      resourceId: null,
      severity: 'info',
      success: true,
      metadata: {
        totalRecordsDeleted: results.totalRecordsDeleted,
        tablesProcessed: results.tablesProcessed.length,
        duration: results.duration
      }
    });

    return results;
  } catch (error) {
    console.error('Failed to perform automated cleanup:', error);
    throw new Error('Failed to perform automated cleanup');
  }
}

/**
 * Anonymize student data after extended retention period
 * @param {number} studentId - Student ID to anonymize
 * @returns {Promise<Object>} - Anonymization result
 */
async function anonymizeStudentData(studentId) {
  try {
    const result = await pool.query(
      'SELECT public.anonymize_student_data($1) as success',
      [studentId]
    );

    const success = result.rows[0].success;

    // Log the anonymization
    await logAuditEvent({
      userId: null,
      actorUserId: null,
      category: 'DATA_MODIFICATION',
      action: 'ANONYMIZE_STUDENT',
      resourceType: 'STUDENT',
      resourceId: studentId,
      severity: 'high',
      success,
      metadata: { studentId }
    });

    return { success, studentId };
  } catch (error) {
    console.error('Failed to anonymize student data:', error);
    throw new Error('Failed to anonymize student data');
  }
}

/**
 * Get data deletion log
 * @param {Object} params - Query parameters
 * @returns {Promise<Array>} - Deletion log entries
 */
async function getDeletionLog({
  tableName,
  startDate,
  endDate,
  limit = 100
}) {
  try {
    let query = `
      SELECT * FROM public.data_deletion_log
      WHERE 1=1
    `;
    const params = [];
    let paramIndex = 1;

    if (tableName) {
      query += ` AND table_name = $${paramIndex}`;
      params.push(tableName);
      paramIndex++;
    }

    if (startDate) {
      query += ` AND deleted_at >= $${paramIndex}`;
      params.push(startDate);
      paramIndex++;
    }

    if (endDate) {
      query += ` AND deleted_at <= $${paramIndex}`;
      params.push(endDate);
      paramIndex++;
    }

    query += ` ORDER BY deleted_at DESC LIMIT $${paramIndex}`;
    params.push(limit);

    const result = await pool.query(query, params);
    return result.rows;
  } catch (error) {
    console.error('Failed to get deletion log:', error);
    throw new Error('Failed to retrieve deletion log');
  }
}

/**
 * Calculate retention deletion date for a record
 * @param {string} tableName - Table name
 * @param {string} dataCategory - Data category
 * @returns {Promise<Date|null>} - Retention deletion date
 */
async function calculateRetentionDate(tableName, dataCategory) {
  try {
    const result = await pool.query(
      `SELECT public.calculate_retention_date($1, $2) as retention_date`,
      [tableName, dataCategory]
    );

    return result.rows[0].retention_date;
  } catch (error) {
    console.error('Failed to calculate retention date:', error);
    return null;
  }
}

/**
 * Get records eligible for deletion
 * @param {string} tableName - Table to check
 * @returns {Promise<Array>} - Eligible records
 */
async function getEligibleForDeletion(tableName) {
  try {
    const query = `
      SELECT COUNT(*) as count
      FROM ${tableName}
      WHERE retention_delete_after IS NOT NULL 
      AND retention_delete_after < NOW()
    `;

    const result = await pool.query(query);
    return result.rows[0];
  } catch (error) {
    console.error('Failed to get eligible records for deletion:', error);
    throw new Error('Failed to check eligible records');
  }
}

/**
 * Manually delete specific record with audit logging
 * @param {Object} params - Deletion parameters
 * @returns {Promise<Object>} - Deletion result
 */
async function manualRecordDeletion({
  tableName,
  recordId,
  reason,
  deletedBy
}) {
  try {
    let query;
    let params;
    let deleteCount;

    // Build query based on table
    switch (tableName) {
      case 'payment_history':
        query = 'DELETE FROM public.payment_history WHERE payment_id = $1';
        params = [recordId];
        break;
      case 'notifications':
        query = 'DELETE FROM public.notifications WHERE notification_id = $1';
        params = [recordId];
        break;
      case 'data_access_log':
        query = 'DELETE FROM public.data_access_log WHERE access_id = $1';
        params = [recordId];
        break;
      default:
        throw new Error(`Unsupported table: ${tableName}`);
    }

    const result = await pool.query(query, params);
    deleteCount = result.rowCount;

    // Log the manual deletion
    await pool.query(
      `INSERT INTO public.data_deletion_log (
        table_name, records_deleted, deletion_reason, 
        deleted_by, deleted_at, metadata
      ) VALUES ($1, $2, $3, $4, NOW(), $5)`,
      [
        tableName,
        deleteCount,
        reason,
        deletedBy,
        JSON.stringify({ recordId, manual: true })
      ]
    );

    // Audit log
    await logAuditEvent({
      userId: deletedBy,
      actorUserId: deletedBy,
      category: 'DATA_MODIFICATION',
      action: 'MANUAL_DELETE',
      resourceType: tableName,
      resourceId: recordId,
      severity: 'high',
      success: deleteCount > 0,
      metadata: { reason, deletedBy }
    });

    return { success: deleteCount > 0, recordsDeleted: deleteCount };
  } catch (error) {
    console.error('Failed to manually delete record:', error);
    throw new Error('Failed to delete record');
  }
}

/**
 * Get retention statistics
 * @returns {Promise<Object>} - Retention statistics
 */
async function getRetentionStatistics() {
  try {
    const stats = {};

    // Get records approaching retention
    const approachingResult = await pool.query(`
      SELECT 
        'payment_history' as table_name,
        COUNT(*) FILTER (WHERE retention_delete_after BETWEEN NOW() AND NOW() + INTERVAL '30 days') as approaching
      FROM public.payment_history
      UNION ALL
      SELECT 
        'notifications' as table_name,
        COUNT(*) FILTER (WHERE retention_delete_after BETWEEN NOW() AND NOW() + INTERVAL '30 days') as approaching
      FROM public.notifications
      UNION ALL
      SELECT 
        'data_access_log' as table_name,
        COUNT(*) FILTER (WHERE retention_delete_after BETWEEN NOW() AND NOW() + INTERVAL '30 days') as approaching
      FROM public.data_access_log
    `);

    stats.approachingRetention = approachingResult.rows;

    // Get total records by table
    const totalResult = await pool.query(`
      SELECT 
        'payment_history' as table_name,
        COUNT(*) as total_records
      FROM public.payment_history
      UNION ALL
      SELECT 
        'notifications' as table_name,
        COUNT(*) as total_records
      FROM public.notifications
      UNION ALL
      SELECT 
        'data_access_log' as table_name,
        COUNT(*) as total_records
      FROM public.data_access_log
    `);

    stats.totalRecords = totalResult.rows;

    // Get recent deletions
    const recentDeletions = await pool.query(`
      SELECT table_name, SUM(records_deleted) as total_deleted
      FROM public.data_deletion_log
      WHERE deleted_at >= NOW() - INTERVAL '30 days'
      GROUP BY table_name
    `);

    stats.recentDeletions = recentDeletions.rows;

    return stats;
  } catch (error) {
    console.error('Failed to get retention statistics:', error);
    throw new Error('Failed to retrieve retention statistics');
  }
}

module.exports = {
  getRetentionPolicies,
  upsertRetentionPolicy,
  performAutomatedCleanup,
  anonymizeStudentData,
  getDeletionLog,
  calculateRetentionDate,
  getEligibleForDeletion,
  manualRecordDeletion,
  getRetentionStatistics,
  RETENTION_PERIODS
};
