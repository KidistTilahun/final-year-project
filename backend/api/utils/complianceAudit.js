const pool = require('../config/db');
const { recordSystemLog } = require('./systemLog');

/**
 * Comprehensive Audit Logging for Compliance
 * Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
 * Provides detailed audit trails for all data access and modifications
 */

// Audit event categories
const AUDIT_CATEGORIES = {
  DATA_ACCESS: 'DATA_ACCESS',
  DATA_MODIFICATION: 'DATA_MODIFICATION',
  AUTHENTICATION: 'AUTHENTICATION',
  AUTHORIZATION: 'AUTHORIZATION',
  CONSENT_MANAGEMENT: 'CONSENT_MANAGEMENT',
  PAYMENT_PROCESSING: 'PAYMENT_PROCESSING',
  WITHDRAWAL_PROCESSING: 'WITHDRAWAL_PROCESSING',
  CLEARANCE_PROCESSING: 'CLEARANCE_PROCESSING',
  EXPORT_OPERATION: 'EXPORT_OPERATION',
  BULK_OPERATION: 'BULK_OPERATION',
  ENCRYPTION_OPERATION: 'ENCRYPTION_OPERATION',
  CONFIGURATION_CHANGE: 'CONFIGURATION_CHANGE'
};

// Severity levels
const SEVERITY_LEVELS = {
  CRITICAL: 'critical',
  HIGH: 'high',
  MEDIUM: 'medium',
  LOW: 'low',
  INFO: 'info'
};

/**
 * Log comprehensive audit event
 * @param {Object} params - Audit parameters
 * @returns {Promise<Object>} - Audit log record
 */
async function logAuditEvent({
  userId,
  actorUserId,
  category,
  action,
  resourceType,
  resourceId,
  severity = 'info',
  success = true,
  errorMessage = null,
  ipAddress,
  userAgent,
  metadata = {},
  dataCategoriesAccessed = [],
  consentVerified = false,
  consentType = null
}) {
  try {
    // Log to system log for immediate visibility
    await recordSystemLog({
      req: { 
        requestId: metadata.requestId,
        originalUrl: metadata.endpoint,
        method: metadata.method,
        headers: { 
          'x-forwarded-for': ipAddress,
          'user-agent': userAgent 
        }
      },
      action: `audit.${category.toLowerCase()}.${action.toLowerCase()}`,
      severity,
      success,
      errorMessage,
      metadata: {
        ...metadata,
        userId,
        actorUserId,
        resourceType,
        resourceId,
        dataCategoriesAccessed,
        consentVerified,
        consentType
      }
    });

    // Log to data_access_log for compliance tracking
    await pool.query(
      `INSERT INTO public.data_access_log (
        user_id,
        actor_user_id,
        resource_type,
        resource_id,
        action_type,
        access_purpose,
        data_categories_accessed,
        ip_address,
        user_agent,
        success,
        failure_reason,
        created_at
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, NOW())`,
      [
        userId,
        actorUserId,
        resourceType,
        resourceId,
        action,
        metadata.purpose || 'System operation',
        dataCategoriesAccessed,
        ipAddress,
        userAgent,
        success,
        errorMessage
      ]
    );

    return { success: true };
  } catch (error) {
    console.error('Failed to log audit event:', error);
    // Don't throw to avoid disrupting main operation
    return { success: false, error: error.message };
  }
}

/**
 * Log data access event
 * @param {Object} params - Access parameters
 */
async function logDataAccess({
  userId,
  actorUserId,
  resourceType,
  resourceId,
  action = 'READ',
  dataCategories,
  purpose,
  ipAddress,
  userAgent,
  requestId
}) {
  return logAuditEvent({
    userId,
    actorUserId,
    category: AUDIT_CATEGORIES.DATA_ACCESS,
    action,
    resourceType,
    resourceId,
    severity: 'info',
    success: true,
    ipAddress,
    userAgent,
    dataCategoriesAccessed: dataCategories,
    metadata: {
      purpose,
      requestId
    }
  });
}

/**
 * Log data modification event
 * @param {Object} params - Modification parameters
 */
async function logDataModification({
  userId,
  actorUserId,
  resourceType,
  resourceId,
  action = 'UPDATE',
  changes,
  ipAddress,
  userAgent,
  requestId
}) {
  return logAuditEvent({
    userId,
    actorUserId,
    category: AUDIT_CATEGORIES.DATA_MODIFICATION,
    action,
    resourceType,
    resourceId,
    severity: 'medium',
    success: true,
    ipAddress,
    userAgent,
    metadata: {
      changes,
      requestId
    }
  });
}

/**
 * Log authentication event
 * @param {Object} params - Authentication parameters
 */
async function logAuthentication({
  userId,
  email,
  success,
  failureReason,
  ipAddress,
  userAgent,
  authMethod = 'firebase'
}) {
  const severity = success ? 'info' : 'high';
  
  return logAuditEvent({
    userId,
    actorUserId: userId,
    category: AUDIT_CATEGORIES.AUTHENTICATION,
    action: success ? 'LOGIN_SUCCESS' : 'LOGIN_FAILURE',
    resourceType: 'USER',
    resourceId: userId,
    severity,
    success,
    errorMessage: failureReason,
    ipAddress,
    userAgent,
    metadata: {
      email,
      authMethod
    }
  });
}

/**
 * Log authorization failure
 * @param {Object} params - Authorization parameters
 */
async function logAuthorizationFailure({
  userId,
  role,
  requiredPermission,
  resourceType,
  resourceId,
  ipAddress,
  userAgent,
  endpoint
}) {
  return logAuditEvent({
    userId,
    actorUserId: userId,
    category: AUDIT_CATEGORIES.AUTHORIZATION,
    action: 'PERMISSION_DENIED',
    resourceType,
    resourceId,
    severity: 'high',
    success: false,
    errorMessage: `Role ${role} lacks permission ${requiredPermission}`,
    ipAddress,
    userAgent,
    metadata: {
      role,
      requiredPermission,
      endpoint
    }
  });
}

/**
 * Log consent management event
 * @param {Object} params - Consent parameters
 */
async function logConsentEvent({
  userId,
  studentId,
  consentType,
  action, // GRANT, REVOKE, CHECK
  success,
  ipAddress,
  userAgent,
  requestId
}) {
  const severity = action === 'REVOKE' ? 'medium' : 'info';
  
  return logAuditEvent({
    userId,
    actorUserId: userId,
    category: AUDIT_CATEGORIES.CONSENT_MANAGEMENT,
    action: `CONSENT_${action}`,
    resourceType: 'CONSENT',
    resourceId: studentId,
    severity,
    success,
    ipAddress,
    userAgent,
    metadata: {
      consentType,
      requestId
    }
  });
}

/**
 * Log payment processing event
 * @param {Object} params - Payment parameters
 */
async function logPaymentEvent({
  userId,
  studentId,
  paymentId,
  action, // SUBMIT, APPROVE, REJECT, VERIFY
  amount,
  paymentMethod,
  success,
  failureReason,
  ipAddress,
  userAgent,
  requestId
}) {
  const severity = !success ? 'high' : (action === 'APPROVE' ? 'medium' : 'info');
  
  return logAuditEvent({
    userId,
    actorUserId: userId,
    category: AUDIT_CATEGORIES.PAYMENT_PROCESSING,
    action: `PAYMENT_${action}`,
    resourceType: 'PAYMENT',
    resourceId: paymentId,
    severity,
    success,
    errorMessage: failureReason,
    ipAddress,
    userAgent,
    dataCategoriesAccessed: ['FINANCIAL'],
    metadata: {
      studentId,
      amount,
      paymentMethod,
      requestId
    }
  });
}

/**
 * Log export operation
 * @param {Object} params - Export parameters
 */
async function logExportOperation({
  userId,
  exportType,
  recordCount,
  format,
  ipAddress,
  userAgent,
  requestId
}) {
  return logAuditEvent({
    userId,
    actorUserId: userId,
    category: AUDIT_CATEGORIES.EXPORT_OPERATION,
    action: 'EXPORT_DATA',
    resourceType: 'EXPORT',
    resourceId: null,
    severity: 'medium',
    success: true,
    ipAddress,
    userAgent,
    metadata: {
      exportType,
      recordCount,
      format,
      requestId
    }
  });
}

/**
 * Get audit logs for compliance reporting
 * @param {Object} params - Query parameters
 * @returns {Promise<Array>} - Audit logs
 */
async function getAuditLogs({
  userId,
  actorUserId,
  category,
  startDate,
  endDate,
  limit = 100,
  offset = 0
}) {
  try {
    let query = `
      SELECT * FROM public.data_access_log
      WHERE 1=1
    `;
    const params = [];
    let paramIndex = 1;

    if (userId) {
      query += ` AND user_id = $${paramIndex}`;
      params.push(userId);
      paramIndex++;
    }

    if (actorUserId) {
      query += ` AND actor_user_id = $${paramIndex}`;
      params.push(actorUserId);
      paramIndex++;
    }

    if (category) {
      query += ` AND action_type LIKE $${paramIndex}`;
      params.push(`%${category}%`);
      paramIndex++;
    }

    if (startDate) {
      query += ` AND created_at >= $${paramIndex}`;
      params.push(startDate);
      paramIndex++;
    }

    if (endDate) {
      query += ` AND created_at <= $${paramIndex}`;
      params.push(endDate);
      paramIndex++;
    }

    query += ` ORDER BY created_at DESC LIMIT $${paramIndex} OFFSET $${paramIndex + 1}`;
    params.push(limit, offset);

    const result = await pool.query(query, params);
    return result.rows;
  } catch (error) {
    console.error('Failed to get audit logs:', error);
    throw new Error('Failed to retrieve audit logs');
  }
}

/**
 * Generate compliance report
 * @param {Object} params - Report parameters
 * @returns {Promise<Object>} - Compliance report
 */
async function generateComplianceReport({
  startDate,
  endDate,
  categories = []
}) {
  try {
    const report = {
      period: { startDate, endDate },
      summary: {},
      details: {}
    };

    // Get summary statistics
    const summaryResult = await pool.query(
      `SELECT 
        COUNT(*) as total_events,
        COUNT(*) FILTER (WHERE success = true) as successful_events,
        COUNT(*) FILTER (WHERE success = false) as failed_events,
        COUNT(DISTINCT user_id) as unique_users,
        COUNT(DISTINCT actor_user_id) as unique_actors
      FROM public.data_access_log
      WHERE created_at >= $1 AND created_at <= $2`,
      [startDate, endDate]
    );

    report.summary = summaryResult.rows[0];

    // Get events by action type
    const actionTypeResult = await pool.query(
      `SELECT 
        action_type,
        COUNT(*) as count,
        COUNT(*) FILTER (WHERE success = true) as successful,
        COUNT(*) FILTER (WHERE success = false) as failed
      FROM public.data_access_log
      WHERE created_at >= $1 AND created_at <= $2
      GROUP BY action_type
      ORDER BY count DESC`,
      [startDate, endDate]
    );

    report.details.byActionType = actionTypeResult.rows;

    // Get events by resource type
    const resourceTypeResult = await pool.query(
      `SELECT 
        resource_type,
        COUNT(*) as count
      FROM public.data_access_log
      WHERE created_at >= $1 AND created_at <= $2
      GROUP BY resource_type
      ORDER BY count DESC`,
      [startDate, endDate]
    );

    report.details.byResourceType = resourceTypeResult.rows;

    return report;
  } catch (error) {
    console.error('Failed to generate compliance report:', error);
    throw new Error('Failed to generate compliance report');
  }
}

module.exports = {
  logAuditEvent,
  logDataAccess,
  logDataModification,
  logAuthentication,
  logAuthorizationFailure,
  logConsentEvent,
  logPaymentEvent,
  logExportOperation,
  getAuditLogs,
  generateComplianceReport,
  AUDIT_CATEGORIES,
  SEVERITY_LEVELS
};
