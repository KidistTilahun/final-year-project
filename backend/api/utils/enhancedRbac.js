const { recordSystemLog } = require('./systemLog');

/**
 * Enhanced Role-Based Access Control (RBAC)
 * Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
 * Implements principle of least privilege and separation of duties
 */

// Define role permissions matrix
const ROLE_PERMISSIONS = {
  admin: {
    can: [
      'read_all_data',
      'write_all_data',
      'delete_all_data',
      'manage_users',
      'manage_roles',
      'manage_system_settings',
      'export_all_reports',
      'view_audit_logs',
      'manage_encryption_keys',
      'override_consents'
    ],
    data_access: ['IDENTITY', 'CONTACT', 'ACADEMIC', 'FINANCIAL', 'CLEARANCE', 'ENROLLMENT'],
    can_access_all_students: true
  },
  finance: {
    can: [
      'read_student_financial_data',
      'process_payments',
      'approve_payments',
      'reject_payments',
      'view_payment_reports',
      'export_financial_reports',
      'manage_payment_records'
    ],
    data_access: ['IDENTITY', 'CONTACT', 'FINANCIAL'],
    can_access_all_students: true,
    department_restriction: null
  },
  registrar: {
    can: [
      'read_student_academic_data',
      'process_withdrawals',
      'approve_clearances',
      'view_academic_reports',
      'manage_enrollment_status',
      'generate_clearance_certificates'
    ],
    data_access: ['IDENTITY', 'ACADEMIC', 'CLEARANCE', 'ENROLLMENT'],
    can_access_all_students: true,
    department_restriction: null
  },
  department_head: {
    can: [
      'read_department_students',
      'approve_withdrawals_department',
      'view_department_reports',
      'manage_department_students'
    ],
    data_access: ['IDENTITY', 'ACADEMIC', 'ENROLLMENT'],
    can_access_all_students: false,
    department_restriction: 'same_department'
  },
  student: {
    can: [
      'read_own_data',
      'submit_payments',
      'request_withdrawal',
      'view_own_debt',
      'view_own_payments',
      'download_own_statements',
      'manage_own_consents'
    ],
    data_access: ['IDENTITY', 'CONTACT', 'FINANCIAL', 'ACADEMIC'],
    can_access_all_students: false,
    department_restriction: null,
    self_only: true
  }
};

// Define sensitive operations requiring additional verification
const SENSITIVE_OPERATIONS = {
  delete_student: ['admin'],
  bulk_export: ['admin', 'finance'],
  override_consents: ['admin'],
  manage_encryption_keys: ['admin'],
  view_audit_logs: ['admin'],
  modify_roles: ['admin'],
  process_large_payments: ['finance'],
  approve_clearances: ['registrar']
};

/**
 * Check if a role has a specific permission
 * @param {string} role - User role
 * @param {string} permission - Permission to check
 * @returns {boolean}
 */
function hasPermission(role, permission) {
  const roleConfig = ROLE_PERMISSIONS[role];
  if (!roleConfig) {
    return false;
  }
  return roleConfig.can.includes(permission);
}

/**
 * Check if a role can access specific data categories
 * @param {string} role - User role
 * @param {Array} dataCategories - Data categories to access
 * @returns {boolean}
 */
function canAccessDataCategories(role, dataCategories) {
  const roleConfig = ROLE_PERMISSIONS[role];
  if (!roleConfig) {
    return false;
  }
  
  return dataCategories.every(category => 
    roleConfig.data_access.includes(category)
  );
}

/**
 * Check if user can access a specific student's data
 * @param {Object} user - User object
 * @param {Object} student - Student object
 * @returns {boolean}
 */
function canAccessStudentData(user, student) {
  const roleConfig = ROLE_PERMISSIONS[user.role];
  if (!roleConfig) {
    return false;
  }

  // Admin can access all students
  if (roleConfig.can_access_all_students) {
    return true;
  }

  // Students can only access their own data
  if (roleConfig.self_only) {
    return user.user_id === student.user_id;
  }

  // Department heads can only access students in their department
  if (roleConfig.department_restriction === 'same_department') {
    return user.department === student.department;
  }

  return false;
}

/**
 * Check if an operation is sensitive and requires additional verification
 * @param {string} operation - Operation to check
 * @param {string} role - User role
 * @returns {Object} - { isSensitive: boolean, allowed: boolean }
 */
function checkSensitiveOperation(operation, role) {
  const allowedRoles = SENSITIVE_OPERATIONS[operation];
  
  if (!allowedRoles) {
    return { isSensitive: false, allowed: true };
  }

  return {
    isSensitive: true,
    allowed: allowedRoles.includes(role)
  };
}

/**
 * Enhanced requireRoles middleware with additional checks
 * @param {Array} allowedRoles - Allowed roles
 * @param {Object} options - Additional options
 * @returns {Function} - Express middleware
 */
function requireRolesEnhanced(allowedRoles, options = {}) {
  const {
    requireConsent = false,
    consentType = null,
    dataCategories = [],
    operation = null,
    logAccess = true
  } = options;

  return async (req, res, next) => {
    const user = req.user;
    if (!user) {
      return res.status(401).json({ error: 'Unauthorized' });
    }

    const userRole = user.role || 'student';

    // Check basic role permission
    if (userRole !== 'admin' && !allowedRoles.includes(userRole)) {
      if (logAccess) {
        recordSystemLog({
          req,
          action: 'security.rbac_failure',
          severity: 'warning',
          success: false,
          errorMessage: `Forbidden: role ${userRole} tried to access ${req.originalUrl}`,
          metadata: { requiredRoles: allowedRoles, actualRole: userRole }
        });
      }
      return res.status(403).json({ error: 'Forbidden: insufficient role permissions' });
    }

    // Check sensitive operations
    if (operation) {
      const operationCheck = checkSensitiveOperation(operation, userRole);
      if (operationCheck.isSensitive && !operationCheck.allowed) {
        if (logAccess) {
          recordSystemLog({
            req,
            action: 'security.sensitive_operation_denied',
            severity: 'critical',
            success: false,
            errorMessage: `Sensitive operation ${operation} denied for role ${userRole}`,
            metadata: { operation, role: userRole }
          });
        }
        return res.status(403).json({ error: 'Forbidden: operation requires elevated privileges' });
      }
    }

    // Check data category access
    if (dataCategories.length > 0) {
      if (!canAccessDataCategories(userRole, dataCategories)) {
        if (logAccess) {
          recordSystemLog({
            req,
            action: 'security.data_category_denied',
            severity: 'warning',
            success: false,
            errorMessage: `Role ${userRole} cannot access data categories: ${dataCategories.join(', ')}`,
            metadata: { role: userRole, dataCategories }
          });
        }
        return res.status(403).json({ error: 'Forbidden: insufficient data access permissions' });
      }
    }

    // Check consent if required
    if (requireConsent && consentType) {
      const { validateConsent } = require('./dataMinimization');
      const hasRequiredConsent = await validateConsent(
        user.user_id,
        req.params.studentId || req.body.studentId,
        consentType
      );

      if (!hasRequiredConsent) {
        if (logAccess) {
          recordSystemLog({
            req,
            action: 'security.consent_required',
            severity: 'warning',
            success: false,
            errorMessage: `Consent ${consentType} required but not granted`,
            metadata: { userId: user.user_id, consentType }
          });
        }
        return res.status(403).json({ 
          error: 'Forbidden: user consent required',
          consentType: consentType
        });
      }
    }

    // Log successful access
    if (logAccess) {
      recordSystemLog({
        req,
        action: 'security.rbac_success',
        severity: 'info',
        success: true,
        errorMessage: null,
        metadata: { role: userRole, endpoint: req.originalUrl }
      });
    }

    next();
  };
}

/**
 * Validate ownership with enhanced checks
 * @param {Object} req - Express request
 * @param {Object} res - Express response
 * @param {Function} next - Express next function
 */
function validateOwnershipEnhanced(req, res, next) {
  const { user } = req;
  if (!user) return res.status(401).json({ error: 'Unauthorized' });

  const roleConfig = ROLE_PERMISSIONS[user.role];
  
  // Privileged roles bypass ownership checks
  if (roleConfig && roleConfig.can_access_all_students) {
    return next();
  }

  // Students can only access their own data
  if (roleConfig && roleConfig.self_only) {
    const requestedStudentId = req.params.studentId || req.body.studentId;
    
    if (!requestedStudentId) {
      return next();
    }

    const pool = require('../config/db');
    pool.query('SELECT student_id FROM students WHERE user_id = $1 LIMIT 1', [user.user_id])
      .then(result => {
        const actualStudentId = result.rows[0]?.student_id;
        if (String(actualStudentId) !== String(requestedStudentId)) {
          recordSystemLog({
            req,
            action: 'security.ownership_failure',
            severity: 'critical',
            success: false,
            errorMessage: `User ${user.user_id} tried to access resource for student ${requestedStudentId}`
          });
          return res.status(403).json({ error: 'Forbidden: you do not own this resource' });
        }
        next();
      })
      .catch(err => {
        console.error('Ownership validation error:', err);
        res.status(500).json({ error: 'Internal server error during validation' });
      });
  } else {
    next();
  }
}

/**
 * Get all permissions for a role
 * @param {string} role - User role
 * @returns {Array} - Array of permissions
 */
function getRolePermissions(role) {
  const roleConfig = ROLE_PERMISSIONS[role];
  return roleConfig ? roleConfig.can : [];
}

/**
 * Check if role can perform bulk operations
 * @param {string} role - User role
 * @returns {boolean}
 */
function canPerformBulkOperations(role) {
  return ['admin', 'finance'].includes(role);
}

module.exports = {
  hasPermission,
  canAccessDataCategories,
  canAccessStudentData,
  checkSensitiveOperation,
  requireRolesEnhanced,
  validateOwnershipEnhanced,
  getRolePermissions,
  canPerformBulkOperations,
  ROLE_PERMISSIONS,
  SENSITIVE_OPERATIONS
};
