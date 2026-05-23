const pool = require('../config/db');

/**
 * Data Minimization and Purpose Limitation Service
 * Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
 * Ensures only necessary data is collected and used for specified purposes
 */

// Define data categories and their sensitivity levels
const DATA_CATEGORIES = {
  IDENTITY: ['student_number', 'full_name', 'tin'],
  CONTACT: ['email', 'phone'],
  ACADEMIC: ['department', 'campus', 'enrollment_year', 'graduation_date'],
  FINANCIAL: ['debt_amount', 'payment_amount', 'transaction_ref'],
  CLEARANCE: ['clearance_status', 'department_clearance'],
  ENROLLMENT: ['enrollment_status', 'withdrawal_status']
};

// Define purpose-based data access rules
const PURPOSE_DATA_MAPPING = {
  DEBT_MANAGEMENT: {
    allowed_categories: ['IDENTITY', 'CONTACT', 'ACADEMIC', 'FINANCIAL', 'ENROLLMENT'],
    required_fields: ['student_number', 'full_name', 'debt_amount'],
    optional_fields: ['email', 'phone', 'department']
  },
  PAYMENT_PROCESSING: {
    allowed_categories: ['IDENTITY', 'FINANCIAL', 'CONTACT'],
    required_fields: ['student_number', 'payment_amount'],
    optional_fields: ['transaction_ref', 'email']
  },
  ACADEMIC_RECORDS: {
    allowed_categories: ['IDENTITY', 'ACADEMIC', 'ENROLLMENT'],
    required_fields: ['student_number', 'department', 'enrollment_status'],
    optional_fields: ['full_name', 'graduation_date']
  },
  CLEARANCE_PROCESSING: {
    allowed_categories: ['IDENTITY', 'ACADEMIC', 'CLEARANCE', 'FINANCIAL'],
    required_fields: ['student_number', 'clearance_status', 'debt_amount'],
    optional_fields: ['department_clearance', 'withdrawal_status']
  },
  NOTIFICATIONS: {
    allowed_categories: ['CONTACT', 'IDENTITY'],
    required_fields: ['email', 'phone'],
    optional_fields: ['full_name']
  }
};

/**
 * Filter data based on purpose limitation
 * @param {Object} data - Original data object
 * @param {string} purpose - Purpose of data access
 * @returns {Object} - Filtered data containing only necessary fields
 */
function filterDataByPurpose(data, purpose) {
  if (!data || !purpose) {
    return data;
  }

  const purposeRules = PURPOSE_DATA_MAPPING[purpose];
  if (!purposeRules) {
    // If purpose not defined, return minimal data
    return filterMinimalData(data);
  }

  const filteredData = {};
  const allowedFields = [
    ...purposeRules.required_fields,
    ...purposeRules.optional_fields
  ];

  // Include only allowed fields
  for (const field of allowedFields) {
    if (data[field] !== undefined) {
      filteredData[field] = data[field];
    }
  }

  return filteredData;
}

/**
 * Apply minimal data filtering (most restrictive)
 * @param {Object} data - Original data object
 * @returns {Object} - Minimal filtered data
 */
function filterMinimalData(data) {
  if (!data) return {};

  const minimalFields = ['student_id', 'student_number'];
  const filteredData = {};

  for (const field of minimalFields) {
    if (data[field] !== undefined) {
      filteredData[field] = data[field];
    }
  }

  return filteredData;
}

/**
 * Check if data access is allowed for a specific purpose
 * @param {string} purpose - Purpose of data access
 * @param {Array} requestedFields - Fields being requested
 * @returns {Object} - { allowed: boolean, blockedFields: array }
 */
function checkDataAccessPermission(purpose, requestedFields) {
  const purposeRules = PURPOSE_DATA_MAPPING[purpose];
  
  if (!purposeRules) {
    return {
      allowed: false,
      blockedFields: requestedFields,
      reason: 'Purpose not defined'
    };
  }

  const allowedFields = [
    ...purposeRules.required_fields,
    ...purposeRules.optional_fields
  ];

  const blockedFields = requestedFields.filter(field => !allowedFields.includes(field));

  return {
    allowed: blockedFields.length === 0,
    blockedFields,
    reason: blockedFields.length > 0 ? 'Fields not allowed for this purpose' : null
  };
}

/**
 * Log data access for compliance
 * @param {Object} params - Access parameters
 */
async function logDataAccess({
  userId,
  actorUserId,
  resourceType,
  resourceId,
  actionType,
  accessPurpose,
  dataCategoriesAccessed,
  ipAddress,
  userAgent,
  success = true,
  failureReason = null
}) {
  try {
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
        actionType,
        accessPurpose,
        dataCategoriesAccessed,
        ipAddress,
        userAgent,
        success,
        failureReason
      ]
    );
  } catch (error) {
    console.error('Failed to log data access:', error);
    // Don't throw error to avoid disrupting main operation
  }
}

/**
 * Get data categories for a set of fields
 * @param {Array} fields - Field names
 * @returns {Array} - Data categories
 */
function getDataCategories(fields) {
  const categories = new Set();
  
  for (const field of fields) {
    for (const [category, categoryFields] of Object.entries(DATA_CATEGORIES)) {
      if (categoryFields.includes(field)) {
        categories.add(category);
      }
    }
  }
  
  return Array.from(categories);
}

/**
 * Apply data minimization to API responses
 * @param {Object} data - Response data
 * @param {string} userRole - User role requesting data
 * @param {string} purpose - Purpose of request
 * @returns {Object} - Minimized data
 */
function minimizeResponseData(data, userRole, purpose) {
  if (!data) return data;

  // Admins get full data
  if (userRole === 'admin') {
    return data;
  }

  // Apply purpose-based filtering
  return filterDataByPurpose(data, purpose);
}

/**
 * Validate consent before data access
 * @param {number} userId - User ID
 * @param {number} studentId - Student ID
 * @param {string} consentType - Type of consent required
 * @returns {Promise<boolean>} - Whether consent is granted
 */
async function validateConsent(userId, studentId, consentType) {
  try {
    const result = await pool.query(
      `SELECT is_granted FROM public.user_consents
       WHERE (user_id = $1 OR student_id = $2)
       AND consent_type = $3
       AND (revoked_at IS NULL OR revoked_at > NOW())
       ORDER BY granted_at DESC
       LIMIT 1`,
      [userId, studentId, consentType]
    );

    return result.rows[0]?.is_granted || false;
  } catch (error) {
    console.error('Failed to validate consent:', error);
    return false;
  }
}

module.exports = {
  filterDataByPurpose,
  filterMinimalData,
  checkDataAccessPermission,
  logDataAccess,
  getDataCategories,
  minimizeResponseData,
  validateConsent,
  DATA_CATEGORIES,
  PURPOSE_DATA_MAPPING
};
