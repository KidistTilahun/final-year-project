# HU Student Debt Management System
## Implementation Report

**Institution:** Hawassa University  
**System Name:** HU Student Debt Management System  
**Academic Year:** 2024/2025

---

## CHAPTER ONE: INTRODUCTION

### 1.1 Background of the implementation

Hawassa University, like many public universities in Ethiopia, is mandated by the Ethiopian Council of Ministers Regulation No. 447/2024 to track and recover cost-sharing obligations from students. These obligations cover tuition fees (15% share), boarding, and food expenses. Prior to this implementation, debt tracking was managed through manual spreadsheets and paper-based records, leading to inconsistencies, delayed notifications, and difficulty in monitor repayment progress.

The HU Student Debt Management System digitizes this process using a modern stack: a Flutter mobile application for students, a React/TypeScript web dashboard for administrators, and a Node.js/Express RESTful API backed by a PostgreSQL database. The system integrates Chapa for online payments and complies with the Personal Data Protection Proclamation No. 1320/2023.

The project addresses the following critical needs:
- **General Objective:** To develop a comprehensive Android-based student debt repayment and tracking system.
- **Problem Statement:** Manual processes suffered from high error rates, lack of auditable withdrawal workflows, and zero real-time visibility for students.
- **Significance:** Enhanced convenience for students, increased productivity for university staff, and alignment with the "Digital Ethiopia 2025" strategy.

### 1.2 Methods of Implementation

The system implementation followed a **phased approach strategy** combined with **Agile Scrum methodology**, allowing for incremental delivery and feedback:

1. **Phase 1 — Core Infrastructure:** Design of the master database schema (`general_structure_db.sql`) and setup of the Node.js backend.
2. **Phase 2 — Mobile Development:** Implementation of the student dashboard and Firebase push notifications.
3. **Phase 3 — Admin Dashboards:** Development of role-based views for Registrar, Finance, and Department Heads.
4. **Phase 4 — Workflow Automation:** Implementation of the 4-stage withdrawal approval process (Student → Dept → Finance → Registrar).
5. **Phase 5 — Payment Integration:** Full Chapa gateway integration and automated generation of Cost-Sharing Statements.
6. **Phase 6 — Reporting:** Development of automated CSV/PDF export tools for compliance reporting to the Ministry of Revenue.

---

## CHAPTER TWO: NAMING, CODING STANDARDS AND CODING PROCESS

### 2.1 Algorithms

The system utilizes several core algorithms to ensure accuracy in financial and administrative workflows:

**Debt Balance Calculation Algorithm**
- `post_graduation`: `balance = initial_amount - total_approved_payments`
- `pre_payment`: `balance = pre_payment_cleared ? 0 : pre_payment_amount`
- `hybrid`: `total_paid = (initial_amount - current_balance) + pre_payment_amount`

**Prorated Withdrawal Settlement Algorithm**
Calculates final obligations based on enrollment duration (Academic Year = 300 days):
```
daysEnrolled = withdrawalDate - enrollmentDate
proratedTuition = (tuitionCostPerYear × share%) × (daysEnrolled / 300)
proratedBoarding = boardingCostPerYear × (daysEnrolled / 300) 
proratedFood = foodCostPerMonth × ceil(daysEnrolled / 30)
finalSettlement = proratedTuition + proratedBoarding + proratedFood
```

**Cost-Sharing Automation (v2.3)**
Automatically populates PDF statements using mapped data from `_students_data`, including names, TIN, department, and the newly added `region` and `kebele` fields.

### 2.2 Coding Standards

**File Naming**
- Backend: `camelCase` with suffixes (e.g., `registrarRoutes.js`).
- Frontend (React): `PascalCase` components (e.g., `CostSharingDialog.tsx`).
- Mobile (Flutter): `snake_case` screens (e.g., `home_screen.dart`).

**Variable Declarations**
- TypeScript/JS: Use `const` and `let`; avoid `var`.
- SQL: Mandatory use of parameterized queries (`$1, $2...`) to prevent injection.

**Database Conventions**
- All schema changes are consolidated in `general_structure_db.sql`.
- Follows a **soft-delete pattern** using physical `_data` tables and public views filtering `deleted_at IS NULL`.

### 2.3 Coding Process

**Incremental Coding Strategy**
Features were delivered in two-week sprints. The system evolved from a basic debt viewer to a complex multi-role workflow manager.

**Schema-Safe Coding**
The backend uses `schemaCache.js` to check for column existence before queries, ensuring compatibility across different deployment versions without process crashes.

---

## CHAPTER THREE: TESTING PROCESS

### 3.1 Test Plan

The test plan prioritizes functional areas mapped to formal Use Cases:
- **Critical Priority:** Authentication (UC-01), Chapa Payment (UC-04), Finance Sign-off (UC-07), Clearance Export (UC-10).
- **High Priority:** Balance Inquiries (UC-02), Payment Request (UC-03), Admin Approvals (UC-06).
- **Medium Priority:** Reporting (UC-08), Notifications (UC-09).

### 3.2 Test Case Design

**Example Case 1: UC-04 Chapa Integration**
- **Valid Input:** Valid payment amount and active session token.
- **Expected:** Receipt of Chapa webhook updates balance and sends push notification.
- **Invalid Input:** Negative payment amount.
- **Expected:** Error 400 "Valid amount required".

**Example Case 2: UC-07 Finance Approval**
- **Valid Input:** Student with zero current balance.
- **Expected:** System marks withdrawal as `finance_approved`.
- **Invalid Input:** Student with outstanding balance > 0.
- **Expected:** Approval rejected with "Full payment required".

### 3.3 Test Procedures

**Unit Testing**
Tested isolated functions (e.g., `normalizePaymentModel`) using Jest.

**Integration Testing**
Verified end-to-end flows like "Receipt Upload → Finance Verification → Debt Deduction" using Postman and staging environments.

**User Acceptance Testing (UAT)**
Conducted with **45 participants** (students and staff). Resulted in a **4.6/5 SUS score** and 92% task completion rate.

**System Testing**
Simulated high-load scenarios (100+ concurrent requests) on Render.com to ensure zero data loss during peak registration periods.

---

## CHAPTER FOUR: SECURITY DESIGN & IMPLEMENTATION

### 4.1 Database Level Security

- **Parameterized Queries:** Prevents SQL injection by separating code from data.
- **RBAC Tables:** Access is controlled via `department_heads`, `finance_office`, and `registrar_admins` tables linked to the `users` table.
- **Connection Security:** Credentials stored in environment variables; never exposed in source code.

### 4.2 System Level Security

- **Encryption at Rest:** Sensitive student fields (Phone, TIN, Email) are stored using **AES-256-GCM**.
- **Secure Lookups:** **SHA-256** hashing is used for student IDs to allow lookups without decryption.
- **Transport Security:** Mandatory HTTPS (TLS 1.3) for all communication.
- **Compliance:** Full alignment with Ethiopia’s PDPA No. 1320/2023 via automated data retention and user consent tracking.

---

## CHAPTER FIVE: SYSTEM DEPLOYMENT STRATEGY

### 5.1 Deployment strategies

- **Backend:** Node.js API deployed as a Web Service on Render.com with automatic GitHub integration.
- **Admin Dashboard:** React static site deployed on Render.com.
- **Database:** Managed PostgreSQL instance with automated daily snapshots.
- **Mobile App:** Distributed as a signed Android APK via the university portal.

### 5.2 User Training Strategies

- **Finance Office:** Training on payment verification, Chapa reconciliation, and collection reporting.
- **Department Heads:** Training on the academic approval workflow for withdrawals.
- **Registrar:** Training on user management and final clearance issuance.
- **Students:** In-app tooltips and step-by-step guidance for payment submissions.

### 5.3 User Manual

1. **Students:** Login → View Balance → Select "Pay Now" → Choose Chapa or Receipt → Download Clearance (if balance zero).
2. **Finance:** Sidebar "Payment Review" → Click "Verify & Approve" → Generate Reports.
3. **Registrar:** "Registrar Dashboard" → Review Finance-approved withdrawals → Click "Download Certificate".

### 5.4 Installation Strategies

**Backend Setup**
```bash
git clone [repo_url]
cd backend && npm install
psql -d [db_name] -f database/general_structure_db.sql
node api/server.js
```
**Admin Dashboard**
```bash
cd student-debt-admin
npm install && npm run build
```

---

## CHAPTER SIX: SYSTEM MAINTENANCE STRATEGY

### 6.1 System modification strategy

The system follows an **evolutionary stage** model:
- **Interoperability:** RESTful APIs are ready for integration with the Ministry of Revenue (MoR) and Fayda National ID.
- **Scalability:** Architecture supports transition from IoT pilot to university-wide rollout (40,000+ users).
- **Updates:** New features are added via idempotent SQL migrations and Git-based CI/CD.

### 6.2 Backup and Recovery Strategy

- **Automated Backups:** Daily snapshots with 7-day retention by the cloud provider.
- **Point-in-Time Recovery:** Supports restoration to any minute within the backup window.
- **Disaster Recovery:** The `general_structure_db.sql` script allows for complete recreation of the database structure and triggers in minutes.

---

## CHAPTER SEVEN: CONCLUSION AND RECOMMENDATION

### 7.1 Conclusion

The HU Student Debt Management System successfully digitizes the cost-sharing lifecycle at Hawassa University. By automating debt calculation, payments, and clearances, the system eliminates administrative bottlenecks and ensures compliance with Ethiopian regulations.

### 7.2 Recommendations

1. **SIS Integration:** Establish a direct API link with the university's Student Information System to automate enrollment data sync.
2. **Platform Expansion:** Develop iOS and PWA versions to reach all student demographics.
3. **Enhanced Security:** Implement biometric (fingerprint/face) authentication in the mobile application.

---

## References

1. Ethiopian Council of Ministers Regulation No. 447/2024.
2. Ethiopia Personal Data Protection Proclamation No. 1320/2023.
3. Chapa API Documentation (2025).

## Appendix

### Appendix A: Database Schema (BCNF)
Includes 13+ tables: `users`, `students`, `debt_records`, `payment_requests`, `receipts`, `graduates`, `withdrawn_students`, etc.

### Appendix B: Use Case Traceability (UC-01 to UC-11)
See Section 3.1 for priority mapping and testing results.
