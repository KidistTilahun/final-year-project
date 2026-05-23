const pool = require('../config/db');

/**
 * User Consent Management Service
 * Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
 * Manages user consent for data collection, processing, and sharing
 */

// Consent types as per PDPA requirements
const CONSENT_TYPES = {
  DATA_COLLECTION: 'DATA_COLLECTION',
  DATA_PROCESSING: 'DATA_PROCESSING',
  DATA_SHARING: 'DATA_SHARING',
  PAYMENT_PROCESSING: 'PAYMENT_PROCESSING',
  COST_SHARING: 'COST_SHARING',
  NOTIFICATIONS: 'NOTIFICATIONS',
  IDENTITY_VERIFICATION: 'IDENTITY_VERIFICATION',
  ACADEMIC_RECORDS: 'ACADEMIC_RECORDS',
  FINANCIAL_RECORDS: 'FINANCIAL_RECORDS'
};

// Default consent versions
const CONSENT_VERSIONS = {
  DATA_COLLECTION: '1.0',
  DATA_PROCESSING: '1.0',
  DATA_SHARING: '1.0',
  PAYMENT_PROCESSING: '1.0',
  COST_SHARING: '1.0',
  NOTIFICATIONS: '1.0',
  IDENTITY_VERIFICATION: '1.0',
  ACADEMIC_RECORDS: '1.0',
  FINANCIAL_RECORDS: '1.0'
};

// Consent text templates (should be stored in database for versioning)
const CONSENT_TEMPLATES = {
  DATA_COLLECTION: {
    text: 'I consent to the collection of my personal data for student debt management purposes in accordance with Ethiopia\'s Personal Data Protection Proclamation No. 1320/2023.',
    purpose: 'To collect and store personal data necessary for debt management',
    retention: '10 years after graduation'
  },
  DATA_PROCESSING: {
    text: 'I consent to the processing of my personal data for cost-sharing calculation, payment tracking, and debt management.',
    purpose: 'To process personal data for debt management operations',
    retention: '10 years after graduation'
  },
  PAYMENT_PROCESSING: {
    text: 'I consent to the processing of my payment data through Chapa payment gateway and manual payment verification.',
    purpose: 'To process and verify debt payments',
    retention: '7 years'
  },
  COST_SHARING: {
    text: 'I consent to the calculation and management of my cost-sharing obligations under Council of Ministers Regulation No. 447/2024.',
    purpose: 'To calculate and track cost-sharing obligations',
    retention: '10 years after graduation'
  },
  NOTIFICATIONS: {
    text: 'I consent to receive notifications about payment status, clearance updates, and withdrawal requests via Firebase Cloud Messaging.',
    purpose: 'To send important notifications about debt and clearance status',
    retention: '2 years'
  },
  IDENTITY_VERIFICATION: {
    text: 'I consent to identity verification using Fayda national ID system for authentication purposes.',
    purpose: 'To verify identity for secure access',
    retention: '5 years after verification'
  }
};

/**
 * Grant consent for a specific purpose
 * @param {Object} params - Consent parameters
 * @returns {Promise<Object>} - Created consent record
 */
async function grantConsent({
  userId,
  studentId,
  consentType,
  ipAddress,
  userAgent,
  customConsentText = null
}) {
  try {
    const template = CONSENT_TEMPLATES[consentType];
    const consentText = customConsentText || template?.text || '';
    const purposeDescription = template?.purpose || '';
    const dataRetentionPeriod = template?.retention || '';

    const result = await pool.query(
      `INSERT INTO public.user_consents (
        user_id,
        student_id,
        consent_type,
        consent_version,
        is_granted,
        granted_at,
        ip_address,
        user_agent,
        consent_text,
        purpose_description,
        data_retention_period,
        created_at,
        updated_at
      ) VALUES ($1, $2, $3, $4, $5, NOW(), $6, $7, $8, $9, $10, NOW(), NOW())
      RETURNING *`,
      [
        userId,
        studentId,
        consentType,
        CONSENT_VERSIONS[consentType] || '1.0',
        true,
        ipAddress,
        userAgent,
        consentText,
        purposeDescription,
        dataRetentionPeriod
      ]
    );

    return result.rows[0];
  } catch (error) {
    console.error('Failed to grant consent:', error);
    throw new Error('Failed to grant consent');
  }
}

/**
 * Revoke consent for a specific purpose
 * @param {Object} params - Revocation parameters
 * @returns {Promise<Object>} - Updated consent record
 */
async function revokeConsent({
  userId,
  studentId,
  consentType,
  ipAddress,
  userAgent
}) {
  try {
    const result = await pool.query(
      `UPDATE public.user_consents
       SET is_granted = false,
           revoked_at = NOW(),
           updated_at = NOW()
       WHERE (user_id = $1 OR student_id = $2)
       AND consent_type = $3
       AND is_granted = true
       AND revoked_at IS NULL
       RETURNING *`,
      [userId, studentId, consentType]
    );

    if (result.rows.length === 0) {
      throw new Error('No active consent found to revoke');
    }

    return result.rows[0];
  } catch (error) {
    console.error('Failed to revoke consent:', error);
    throw new Error('Failed to revoke consent');
  }
}

/**
 * Check if consent is granted for a specific purpose
 * @param {Object} params - Check parameters
 * @returns {Promise<boolean>} - Whether consent is granted
 */
async function hasConsent({
  userId,
  studentId,
  consentType
}) {
  try {
    const result = await pool.query(
      `SELECT is_granted FROM public.user_consents
       WHERE (user_id = $1 OR student_id = $2)
       AND consent_type = $3
       AND is_granted = true
       AND (revoked_at IS NULL OR revoked_at > NOW())
       ORDER BY granted_at DESC
       LIMIT 1`,
      [userId, studentId, consentType]
    );

    return result.rows.length > 0 && result.rows[0].is_granted;
  } catch (error) {
    console.error('Failed to check consent:', error);
    return false;
  }
}

/**
 * Get all consents for a user
 * @param {Object} params - Query parameters
 * @returns {Promise<Array>} - User consents
 */
async function getUserConsents({
  userId,
  studentId,
  includeRevoked = false
}) {
  try {
    const query = `
      SELECT * FROM public.user_consents
      WHERE (user_id = $1 OR student_id = $2)
      ${includeRevoked ? '' : 'AND is_granted = true AND (revoked_at IS NULL OR revoked_at > NOW())'}
      ORDER BY granted_at DESC
    `;

    const result = await pool.query(query, [userId, studentId]);
    return result.rows;
  } catch (error) {
    console.error('Failed to get user consents:', error);
    throw new Error('Failed to retrieve user consents');
  }
}

/**
 * Grant all required consents for a new user
 * @param {Object} params - User parameters
 * @returns {Promise<Array>} - Created consent records
 */
async function grantDefaultConsents({
  userId,
  studentId,
  ipAddress,
  userAgent
}) {
  const requiredConsents = [
    'DATA_COLLECTION',
    'DATA_PROCESSING',
    'PAYMENT_PROCESSING',
    'COST_SHARING',
    'NOTIFICATIONS'
  ];

  const consents = [];

  for (const consentType of requiredConsents) {
    try {
      const consent = await grantConsent({
        userId,
        studentId,
        consentType,
        ipAddress,
        userAgent
      });
      consents.push(consent);
    } catch (error) {
      console.error(`Failed to grant consent ${consentType}:`, error);
    }
  }

  return consents;
}

/**
 * Get consent history for audit purposes
 * @param {Object} params - Query parameters
 * @returns {Promise<Array>} - Consent history
 */
async function getConsentHistory({
  userId,
  studentId,
  consentType = null,
  limit = 50
}) {
  try {
    let query = `
      SELECT * FROM public.user_consents
      WHERE (user_id = $1 OR student_id = $2)
    `;
    const params = [userId, studentId];
    let paramIndex = 3;

    if (consentType) {
      query += ` AND consent_type = $${paramIndex}`;
      params.push(consentType);
      paramIndex++;
    }

    query += ` ORDER BY granted_at DESC LIMIT $${paramIndex}`;
    params.push(limit);

    const result = await pool.query(query, params);
    return result.rows;
  } catch (error) {
    console.error('Failed to get consent history:', error);
    throw new Error('Failed to retrieve consent history');
  }
}

/**
 * Check if user has all required consents for an operation
 * @param {Object} params - Check parameters
 * @returns {Promise<Object>} - Consent status
 */
async function checkRequiredConsents({
  userId,
  studentId,
  requiredConsents
}) {
  const consentStatus = {};
  let allGranted = true;

  for (const consentType of requiredConsents) {
    const granted = await hasConsent({ userId, studentId, consentType });
    consentStatus[consentType] = granted;
    if (!granted) {
      allGranted = false;
    }
  }

  return {
    allGranted,
    consentStatus,
    missingConsents: requiredConsents.filter(c => !consentStatus[c])
  };
}

module.exports = {
  grantConsent,
  revokeConsent,
  hasConsent,
  getUserConsents,
  grantDefaultConsents,
  getConsentHistory,
  checkRequiredConsents,
  CONSENT_TYPES,
  CONSENT_TEMPLATES
};
