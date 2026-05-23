# Security and Data Privacy Documentation

## Overview

This document outlines the comprehensive security and data privacy measures implemented in the HU Student Debt Management System, ensuring full compliance with Ethiopia's Personal Data Protection Proclamation No. 1320/2023.

## Compliance Framework

### Ethiopia's Personal Data Protection Proclamation No. 1320/2023

The system implements the following key principles from the proclamation:

1. **Lawfulness, Fairness, and Transparency** - All data processing is based on legal grounds and user consent
2. **Purpose Limitation** - Data is collected and processed only for specified purposes
3. **Data Minimization** - Only necessary data is collected and retained
4. **Accuracy** - Data is kept accurate and up-to-date
5. **Storage Limitation** - Data is retained only for as long as necessary
6. **Integrity and Confidentiality** - Data is protected against unauthorized access
7. **Accountability** - Comprehensive audit trails and logging

## Security Architecture

### 1. End-to-End Encryption

#### Transport Layer Security (HTTPS)
- **Implementation**: TLS 1.2/1.3 with strong cipher suites
- **HSTS**: HTTP Strict Transport Security enabled with 1-year max-age
- **Certificate**: Valid SSL/TLS certificates from trusted CAs
- **Configuration**: Enhanced security headers in `backend/api/server.js`

#### Encryption at Rest
- **Algorithm**: AES-256-GCM (Authenticated Encryption)
- **Key Management**: PBKDF2 key derivation with 100,000 iterations
- **Implementation**: `backend/api/utils/encryption.js`
- **Protected Fields**:
  - Student numbers
  - Phone numbers
  - Tax Identification Numbers (TIN)
  - Email addresses
  - Payment transaction references
  - Payment notes

### 2. Firebase Authentication

#### Secure Authentication Flow
- **Provider**: Firebase Authentication
- **Token Verification**: JWT token validation on every request
- **Session Management**: Secure token handling with automatic refresh
- **Multi-Factor Support**: Ready for MFA implementation
- **Configuration**: `backend/api/config/firebaseAdmin.js`

#### Security Features
- Password reset links with expiration
- Secure password generation for admin-created accounts
- Email verification support
- Account disable capabilities
- Firebase UID to database user mapping

### 3. Role-Based Access Control (RBAC)

#### User Roles
- **admin**: Full system access, can manage all data and users
- **finance**: Payment processing, financial data access
- **registrar**: Academic records, clearance processing
- **department_head**: Department-level student management
- **student**: Own data access only

#### Permission Matrix
See `backend/api/utils/enhancedRbac.js` for detailed permission definitions.

#### Security Controls
- Principle of least privilege
- Separation of duties
- Department-level restrictions
- Self-only data access for students
- Sensitive operation verification

### 4. Data Minimization and Purpose Limitation

#### Data Categories
- **IDENTITY**: Student numbers, names, TIN
- **CONTACT**: Email, phone numbers
- **ACADEMIC**: Department, campus, enrollment data
- **FINANCIAL**: Debt amounts, payment records
- **CLEARANCE**: Clearance status, department clearance
- **ENROLLMENT**: Enrollment status, withdrawal status

#### Purpose-Based Access
- DEBT_MANAGEMENT: Identity, contact, academic, financial, enrollment
- PAYMENT_PROCESSING: Identity, financial, contact
- ACADEMIC_RECORDS: Identity, academic, enrollment
- CLEARANCE_PROCESSING: Identity, academic, clearance, financial
- NOTIFICATIONS: Contact, identity

#### Implementation
- `backend/api/utils/dataMinimization.js`
- Automatic data filtering based on purpose
- Consent verification before data access
- Data category access validation

### 5. User Consent Management

#### Consent Types
- DATA_COLLECTION: Collection of personal data
- DATA_PROCESSING: Processing for debt management
- DATA_SHARING: Sharing with authorized parties
- PAYMENT_PROCESSING: Payment gateway integration
- COST_SHARING: Cost-sharing obligation management
- NOTIFICATIONS: Push notification delivery
- IDENTITY_VERIFICATION: Fayda national ID verification
- ACADEMIC_RECORDS: Academic record management
- FINANCIAL_RECORDS: Financial record management

#### Consent Features
- Granular consent per data processing purpose
- Consent versioning and tracking
- Revocation capability
- IP address and user agent logging
- Consent history audit trail
- Purpose description and retention period

#### Implementation
- Database schema: `backend/database/add_consent_tracking.sql`
- Service: `backend/api/utils/consentManager.js`

### 6. Comprehensive Audit Logging

#### Audit Categories
- DATA_ACCESS: All data read operations
- DATA_MODIFICATION: Create, update, delete operations
- AUTHENTICATION: Login attempts, failures
- AUTHORIZATION: Permission checks, denials
- CONSENT_MANAGEMENT: Consent grants, revocations
- PAYMENT_PROCESSING: Payment submissions, approvals
- WITHDRAWAL_PROCESSING: Withdrawal requests, approvals
- CLEARANCE_PROCESSING: Clearance status changes
- EXPORT_OPERATION: Data exports
- BULK_OPERATION: Bulk data operations
- ENCRYPTION_OPERATION: Encryption key operations
- CONFIGURATION_CHANGE: System configuration changes

#### Logging Features
- User and actor tracking
- Resource type and ID
- Action type and purpose
- Data categories accessed
- IP address and user agent
- Success/failure status
- Severity levels (critical, high, medium, low, info)
- Compliance report generation

#### Implementation
- Database schema: `backend/database/add_consent_tracking.sql`
- Service: `backend/api/utils/complianceAudit.js`

### 7. Data Retention Policies

#### Retention Periods
- **Financial Records**: 7 years (84 months)
- **Academic Records**: 10 years (120 months)
- **Contact Data**: 2 years (24 months)
- **Audit Logs**: 10 years (120 months)
- **Consent Records**: 10 years (120 months)
- **General Data**: 5 years (60 months)

#### Automated Cleanup
- Automatic deletion based on retention periods
- Retention date calculation on record creation
- Scheduled cleanup jobs
- Deletion logging and audit trail
- Data anonymization option

#### Implementation
- Database schema: `backend/database/add_data_retention.sql`
- Service: `backend/api/utils/dataRetention.js`

### 8. Security Headers and HTTPS Enforcement

#### Implemented Headers
- Content-Security-Policy (CSP)
- HTTP Strict Transport Security (HSTS)
- X-Content-Type-Options
- X-Frame-Options (DENY)
- X-XSS-Protection
- Referrer-Policy
- Cross-Origin-Embedder-Policy
- Cross-Origin-Opener-Policy
- Cross-Origin-Resource-Policy
- Permissions-Policy
- Strict-Transport-Security

#### HTTPS Enforcement
- Automatic redirect to HTTPS in production
- Proxy detection (Render, Heroku, etc.)
- X-Forwarded-Proto header handling
- Secure cookie attributes

#### Implementation
- Configuration: `backend/api/server.js`

## Database Security

### Encryption at Rest
- Sensitive fields encrypted using AES-256-GCM
- Hash columns for secure comparison
- Encryption version tracking
- Key rotation support

### Access Controls
- Row-level security via application logic
- Role-based table access
- Department-level data isolation
- Student self-only data access

### Audit Triggers
- Automatic logging of data modifications
- Access log triggers on sensitive tables
- Consent verification triggers
- Retention date calculation triggers

## API Security

### Authentication Middleware
- Firebase token verification
- User identity resolution
- Role normalization
- Client identity header rejection

### Authorization Middleware
- Role-based permission checks
- Ownership validation
- Sensitive operation verification
- Consent requirement checks

### Rate Limiting
- Global rate limiting
- Authentication endpoint limiting
- Report endpoint limiting
- Per-IP tracking

### CORS Configuration
- Strict origin allowlist
- Credential support
- Method and header restrictions
- Security logging for blocked requests

## Firebase Security

### Authentication
- Secure Firebase Admin SDK configuration
- Environment variable-based credentials
- Service account JSON support
- Base64 encoding support

### Cloud Messaging
- FCM token management
- Secure token storage
- Token synchronization
- Notification delivery logging

### Storage
- Firebase Storage integration
- Secure URL generation
- Access control via Firebase rules

## Compliance Monitoring

### Audit Reports
- Data access logs
- Modification logs
- Authentication logs
- Authorization failures
- Consent changes
- Payment processing logs

### Compliance Reports
- Periodic compliance summaries
- Data retention status
- Consent compliance status
- Access pattern analysis
- Security incident tracking

### Automated Checks
- Retention policy compliance
- Consent requirement verification
- Data minimization validation
- Access control verification

## Deployment Security

### Environment Variables
- Sensitive credentials in environment variables
- No hardcoded secrets
- Base64 encoding for complex credentials
- Production-specific configurations

### Production Hardening
- HTTPS enforcement
- Security headers enabled
- Rate limiting active
- Audit logging enabled
- Error message sanitization

### Backup and Recovery
- Database encryption at rest (Supabase)
- Automated backups
- Point-in-time recovery
- Disaster recovery procedures

## Security Best Practices

### Development
- Code review for security issues
- Dependency vulnerability scanning
- Secure coding guidelines
- Regular security updates

### Operations
- Regular security audits
- Penetration testing
- Incident response plan
- Security training for staff

### Monitoring
- Real-time security alerts
- Log aggregation and analysis
- Anomaly detection
- Performance monitoring

## Incident Response

### Security Incident Types
- Unauthorized data access
- Data breach
- System compromise
- Denial of service
- Authentication bypass

### Response Procedures
1. Immediate containment
2. Impact assessment
3. Notification of authorities
4. User notification
5. Remediation
6. Post-incident review

## Data Subject Rights

### Implemented Rights
- **Right to Access**: Users can view their data
- **Right to Rectification**: Users can update their data
- **Right to Erasure**: Data retention and deletion policies
- **Right to Portability**: Data export functionality
- **Right to Withdraw Consent**: Consent revocation mechanism
- **Right to Information**: Privacy policy and consent documentation

## Configuration

### Required Environment Variables

```bash
# Encryption
ENCRYPTION_KEY=<32-byte hex string>

# Firebase
FIREBASE_PROJECT_ID=<project-id>
FIREBASE_CLIENT_EMAIL=<service-account-email>
FIREBASE_PRIVATE_KEY=<private-key>
# OR
FIREBASE_SERVICE_ACCOUNT_JSON=<base64-encoded-json>

# Database
SUPABASE_DATABASE_URL=<postgresql-connection-string>

# Security
SYNC_SECRET=<random-secret-string>
NODE_ENV=production
```

### Database Migrations

Run migrations in order:

```bash
# 1. Add encryption fields
psql -d database -f backend/database/add_encryption_fields.sql

# 2. Add consent tracking
psql -d database -f backend/database/add_consent_tracking.sql

# 3. Add data retention policies
psql -d database -f backend/database/add_data_retention.sql
```

## Maintenance

### Regular Tasks
- Review audit logs weekly
- Check retention policy compliance monthly
- Update encryption keys annually
- Review and update consent templates
- Security audit quarterly

### Automated Tasks
- Data cleanup job (daily)
- Compliance report generation (monthly)
- Security scan (weekly)
- Backup verification (daily)

## Contact and Support

For security-related questions or concerns:
- Security Team: security@hawassa.edu.et
- Data Protection Officer: dpo@hawassa.edu.et
- System Administrator: admin@hawassa.edu.et

## References

- Ethiopia's Personal Data Protection Proclamation No. 1320/2023
- Council of Ministers Regulation No. 447/2024 (Cost-sharing)
- OWASP Security Guidelines
- NIST Cybersecurity Framework
- GDPR Best Practices (for reference)

## Version History

- **v1.0** (2025): Initial security implementation
  - Field-level encryption
  - Consent management
  - Data minimization
  - Enhanced RBAC
  - Comprehensive audit logging
  - Data retention policies
  - Security headers and HTTPS enforcement

---

**Document Version**: 1.0  
**Last Updated**: 2025  
**Next Review**: 2026  
**Approved By**: Data Protection Officer, Hawassa University
