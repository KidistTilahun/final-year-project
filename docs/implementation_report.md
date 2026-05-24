# HU Student Debt Management System
## Implementation Report

**Institution:** Hawassa University  
**System Name:** HU Student Debt Management System  
**Regulation:** Ethiopian Council of Ministers Regulation No. 447/2024  
**Academic Year:** 2024/2025

---

## CHAPTER ONE: INTRODUCTION

### 1.1 Background of the Implementation

Hawassa University, like many public universities in Ethiopia, is mandated by the Ethiopian Council of Ministers Regulation No. 447/2024 (and previously Higher Education Proclamation No. 650/2009) to track and recover cost-sharing obligations from students. These obligations cover a portion of tuition fees (15% of the full tuition cost), boarding costs, and food expenses incurred during the student's enrollment period. Prior to this system, debt tracking was managed manually through spreadsheets and paper-based records, which led to inconsistencies, delayed notifications, and difficulty in monitoring repayment progress.

The HU Student Debt Management System was implemented to digitize and automate this process. The system provides a student-facing mobile application built with Flutter, an administrative web dashboard built with React and TypeScript, and a RESTful backend API built with Node.js and Express, all backed by a PostgreSQL database. Firebase Authentication is used for identity management, and Firebase Cloud Messaging (FCM) is used for real-time push notifications. Chapa, Ethiopia's leading payment gateway, is integrated to allow students to make online payments directly from the mobile application.

### 1.2 Statement of the Problem
The manual cost-sharing management process at Hawassa University suffered from:
- Error-prone debt tracking across thousands of students.
- Lack of a formal, auditable withdrawal workflow (leading to prorated debt miscalculations).
- No real-time payment status visibility for students or finance officers.
- Absence of automated financial reporting for compliance (ERCA/MoR).
- High administrative burden requiring physical presence for simple clearance checks.
- Low repayment rates (nationally around 18%) due to tracking inefficiencies.

### 1.3 Comparison of Existing vs. Proposed System

| Aspect | Existing System (Manual) | Proposed System (Digital) |
|--------|-------------------------|--------------------------|
| Access Method | Physical campus visits required | Remote access via mobile/web app |
| Processing Time| Days to weeks | Hours (real-time updates) |
| Payment Options| Bank cash deposit only | Chapa online + receipt upload fallback |
| Balance Visibility| No real-time access | Real-time dashboard with history |
| Approval Workflow| Paper signatures, multiple offices | Digital queue with notifications |
| Verification | Manual receipt check | Image upload with digital verification |
| Reporting | Manual Excel compilation | Automated customizable reports |
| Audit Trail | Physical papers (risk of loss) | Digital logs with timestamps |
| Scalability | Limited by staff capacity | Firebase auto-scaling |

### 1.4 Objectives of the Project

**General Objective:**
To develop and implement a comprehensive Android-based student debt repayment and tracking system that digitizes the cost-sharing management lifecycle at Hawassa University.

**Specific Objectives:**
1. To study and analyze the existing manual cost-sharing system.
2. To gather and analyze functional and non-functional requirements.
3. To design a secure, role-based database and API architecture using OOAD.
4. To develop a Flutter-based mobile application for students to track and pay debts.
5. To implement an automated withdrawal workflow with prorated debt calculation.
6. To automate the generation of official Cost-Sharing Statements and Clearance Letters.
7. To integrate the Chapa payment gateway for seamless online transactions.
8. To provide administrative dashboards for Finance, Department Heads, and Registrar.

### 1.4 Methodology

The project followed a hybrid **Agile Scrum methodology** combined with **Object-Oriented Analysis and Design (OOAD)** principles:

1. **Data Collection:** Conducted semi-structured interviews with 5 finance staff and 10 students, alongside surveys with an 80% response rate.
2. **Analysis and Design:** Developed UML 2.5 models including Use Case Diagrams (UC-01 to UC-11), Sequence Diagrams, and ER Diagrams.
3. **Incremental Development:** Six two-week sprints were used to deliver working increments.
4. **Technology Stack:**
    - **Frontend:** Flutter (Mobile), React.js (Web Admin).
    - **Backend:** Node.js, Express, Firebase (Auth, Firestore, Cloud Functions).
    - **Database:** PostgreSQL (Persistence), Firestore (Real-time).
    - **Payment:** Chapa Payment API.

### 1.4 Significance of the Project
- **For Students:** Enhanced convenience via mobile payments, real-time balance tracking, and remote document access.
- **For University:** Increased administrative productivity, reduced errors, and potentially higher debt recovery rates.
- **National Scale:** Aligns with "Digital Ethiopia 2025" strategy for ICT integration in public services.

### 1.5 Feasibility Study
- **Technical Feasibility:** Leveraged mature technologies (Flutter, Firebase) suitable for Ethiopia's infrastructure (offline support, low-end devices).
- **Operational Feasibility:** Aligns with HU workflows and Ethiopian proclamations (PDPA No. 1320/2023).
- **Economic Feasibility:** Low development cost (leveraging free tiers) with high ROI through efficiency gains and saved labor hours.

### 1.6 System Requirements

**Hardware Requirements (Development):**
- CPU: Intel Core i5 (8th Gen) or equivalent.
- RAM: 8GB minimum (16GB recommended).
- Storage: 256GB SSD.

**Hardware Requirements (Runtime):**
- Student Devices: Android 5.0+ with 2GB RAM.
- Staff Workstations: Standard office PCs with modern browsers.
- Backend Server: Heroku/Render free tiers or 2GB RAM / 2 Cores for production.

---

## CHAPTER TWO: NAMING, CODING STANDARDS AND CODING PROCESS

### 2.1 Architectural Design Goals
- **Performance:** Online payments complete in < 10s; real-time balance updates in ≤ 5s.
- **Security:** Compliance with Ethiopia’s PDPA No. 1320/2023 via encryption and RBAC.
- **Usability:** Achieve ≥ 4.5/5 SUS score and ≥ 90% task completion rate.
- **Reliability:** 99.5% uptime leveraging Firebase SLA and offline synchronization.
- **Scalability:** Support 40,000+ users via modular architecture and cloud auto-scaling.

### 2.2 Non-Functional Requirements (Case Examples)
- **Security:** A withdrawn student in a remote area checks prorated debt; data is protected via HTTPS and Firestore rules.
- **Scalability:** During registration peaks, 2,000 students submit payments; Firebase auto-scaling handles the load.
- **Usability:** A first-year student completes payment in under 2 minutes using step-by-step guidance.
- **Offline Capability:** A rural student drafts a receipt upload offline; it syncs automatically when connectivity returns.

### 2.3 Algorithms

**Debt Balance Calculation Algorithm**
- `post_graduation`: `displayedBalance = initialAmount - totalApprovedPayments`
- `pre_payment`: `displayedBalance = prePaymentCleared ? 0 : prePaymentAmount`
- `hybrid`: `totalPaid = (initialAmount - currentBalance) + prePaymentAmount`

**Prorated Withdrawal Settlement Algorithm**
When a student withdraws, their final settlement is calculated proportionally based on days enrolled (Academic Year = 300 days):
```
daysEnrolled = withdrawalDate - enrollmentDate
proratedTuition = (tuitionCostPerYear × tuitionShare%) × (daysEnrolled / 300)
proratedBoarding = boardingCostPerYear × (daysEnrolled / 300) 
proratedFood = foodCostPerMonth × ceil(daysEnrolled / 30)
finalSettlement = proratedTuition + proratedBoarding + proratedFood
```

**Cost-Sharing Automation Logic (v2.3)**
Automatically retrieves and maps:
1. Student Identifiers (Name, ID, TIN, Date of Birth).
2. Regional Data (`region`, `kebele`).
3. Academic context (Department, Campus, Enrollment Year).
4. Financial breakdown (Tuition Share, Boarding, Food, Historical Payments).
5. Result: Fully populated PDF statement without manual registrar data entry.

### 2.4 Coding Standards

**File Naming**
- Backend: `camelCase` with suffixes (`studentRoutes.js`, `paymentController.js`).
- Frontend (React): `PascalCase` components (`CostSharingDialog.tsx`).
- Mobile (Flutter): `snake_case` screens (`home_screen.dart`).

**Database Conventions**
- **Master Schema:** All structure defined in `backend/database/general_structure_db.sql`.
- **Soft-Delete Pattern:** Uses physical `_data` tables and public views filtering `deleted_at IS NULL`.
- **Parameterized Queries:** Mandatory use of `$1, $2...` to prevent SQL injection.

### 2.5 Coding Process

**Incremental & Schema-Safe Coding**
Features were added using the `ADD COLUMN IF NOT EXISTS` pattern. The backend leverages `backend/api/utils/schemaCache.js` to ensure compatibility across schema versions.

**Master Database Foundation**
For production reliability and disaster recovery, all migration patches were consolidated into `general_structure_db.sql`, which serves as the definitive foundation for the system's structure.

---

## CHAPTER THREE: TESTING PROCESS

### 3.1 Test Plan (Use Case Traceability)

The testing process mapped functional areas to specific Use Cases (UC) identified during analysis:

| Test Area | Related Use Case | Priority |
|-----------|------------------|----------|
| Authentication | UC-01: Login / Authenticate | Critical |
| Balance Inquiries | UC-02: View Debt Balance & History | High |
| Payment Initiation | UC-03: Initiate Payment Request | High |
| Chapa Processing | UC-04: Pay via Chapa | Critical |
| Receipt Verification | UC-05: Upload Receipt | High |
| Admin Approvals | UC-06: Approve/Reject Request | High |
| Finance Sign-off | UC-07: Verify Receipt & Deduct Debt | Critical |
| Reporting | UC-08: Generate Reports | Medium |
| Notifications | UC-09: Send Notifications | Medium |
| Clearance Export | UC-10: Download Clearance Letter | Critical |
| Data Import | UC-11: Import Initial Debt Data | High |

### 3.2 Test Case Design (Examples)

**Test Case 1: UC-04 Chapa Integration**
- **Description:** Verify webhook processing updates debt records.
- **Expected:** Successful Chapa callback triggers automatic balance deduction and notification.
- **Status:** Pass.

**Test Case 2: UC-10 Automated Statement**
- **Description:** Verify all student fields (including Region/Kebele) are filled.
- **Input:** Registrar clicks "Direct Download" button for Student HU12345.
- **Expected:** PDF generated with 100% correct data from `_students_data`.
- **Status:** Pass.

### 3.3 Test Procedures

**Unit Testing**
Tested individual functions (e.g., `normalizePaymentModel`) using Jest for Node.js and Flutter's built-in tester for widgets.

**Integration Testing**
Verified end-to-end flows like "Payment Submission to Verification" using Postman and Render staging environments.

**User Acceptance Testing (UAT)**
A comprehensive UAT was conducted with **45 participants** (students, finance officers, and registrars):
- **Task Completion Rate:** 92% across all roles.
- **SUS Score:** 4.6/5.
- **Feedback:** Highlighted the value of eliminating physical visits for withdrawn students.

**System Testing**
Tested end-to-end flows on Render production environments, ensuring zero data loss during high-load simulations (simulated 100 concurrent requests).

---

## CHAPTER FOUR: SECURITY DESIGN AND IMPLEMENTATION

### 4.1 Legal Compliance

The system is designed for full compliance with **Ethiopia’s Personal Data Protection Proclamation No. 1320/2023**:
- **Data Minimization:** Only fields required by Regulation No. 447/2024 are collected.
- **Purpose Limitation:** Data is used exclusively for debt tracking and clearance.
- **Consent Tracking:** Implemented `user_consents` table to record student agreement to data processing.

### 4.2 Data Protection (Encryption)

- **Encryption at Rest:** Sensitive fields (Phone, TIN, Email) are stored using **AES-256-GCM** encryption.
- **Secure Lookups:** **SHA-256** hashing is used for student IDs to allow lookups without decrypting the data.
- **Transport Security:** Mandatory HTTPS (TLS 1.3) for all communication between Flutter/React and the API.

### 4.3 Data Retention and Cleanup

Implemented automated retention policies in `data_retention_policies`:
- **Financial Records:** Retained for 84 months (7 years) per national audit standards.
- **Notifications:** Retained for 24 months (2 years).
- **Automated Deletion:** `perform_data_cleanup()` function runs periodically to purge expired records into `data_deletion_log`.

### 4.4 Role-Based Access Control (RBAC)

Enforced via dedicated tables aligned with the system's ER diagram:
- `department_heads`: Manages academic verification.
- `finance_office`: Manages payment confirmation and reporting.
- `registrar_admins`: Manages user records and final clearance.

---

## CHAPTER FIVE: SYSTEM DEPLOYMENT STRATEGY

### 5.1 Deployment Strategies

- **Cloud Infrastructure:** Backend (Node.js) and Dashboard (React) deployed on Render; Mobile App (Android APK) distributed via university portal.
- **Database:** Managed PostgreSQL with daily backups and a master initialization script (`general_structure_db.sql`).

### 5.2 Deployment Versions

- **v1.0:** Core infrastructure and debt balance retrieval.
- **v2.0:** Chapa integration and full withdrawal workflow.
- **v2.1:** Withdrawn-Completed dashboard lockout state.
- **v2.2:** Clearance document downloads for students.
- **v2.3 (Current):** Automated Cost-Sharing Statement (Region/Kebele) and ER Diagram Aligned Schema.

### 5.3 User Manual

1. **Students:** Login → View Balance → Pay via Chapa or Bank Receipt → Download Statement.
2. **Finance:** Dashboard → Review Payments → Verify Chapa → Generate collections report.
3. **Registrar:** Dashboard → Approve Clearances → Direct Download Cost-Sharing Statements.

---

## CHAPTER SIX: SYSTEM MAINTENANCE STRATEGY

### 6.1 System Modification and Backup

**Interoperability and Future Integration**
The system exposes RESTful APIs designed for future integration with:
- **Ministry of Education (MoE):** For university-wide debt reporting.
- **Ministry of Revenue (MoR):** For automated graduate tax deductions.
- **Fayda National ID:** Integration ready via `fayda_config` table for enhanced identity verification.

**Backup and Recovery Strategy**
- **Automated Backups:** Daily snapshots with 7-day retention.
- **Point-in-Time Recovery:** Supported by managed database provider.
- **Disaster Recovery:** Re-initialization from `general_structure_db.sql` master script.

### 6.2 Schema Self-Healing

The system employs a "Schema-Safe" maintenance pattern:
- The `schemaCache.js` utility prevents process crashes if columns are missing.
- Migration scripts are idempotent, allowing for safe re-runs during deployment updates.
- Consolidated master schema ensures a predictable baseline for all developers.

---

## CHAPTER SEVEN: CONCLUSION AND RECOMMENDATION

### 7.1 Conclusion

The HU Student Debt Management System has successfully transitioned cost-sharing from a manual, error-prone process to a secure, automated digital ecosystem. By aligning with Ethiopian proclamations and the specific administrative structure of Hawassa University, the system provides a robust solution for tracking debt, processing payments, and granting clearance.

### 7.2 Recommendations

1. **Institutional Rollout:** Pilot the system at the Institute of Technology (IoT) followed by university-wide adoption.
2. **Platform Expansion:** Develop iOS and PWA versions to reach all student demographics.
3. **Enhanced Integrations:** Establish direct API connections with the Ministry of Revenue and Commercial Bank of Ethiopia.
4. **Advanced Analytics:** Incorporate predictive analytics to forecast repayment trends and identify at-risk debtors.
5. **Continuous Improvement:** Establish a feedback mechanism within the app and schedule regular updates.

---

## Appendices

### Appendix A: Normalized Database Schema (BCNF)
The system uses 13+ normalized tables. Key entities include:
- `users`, `students`, `debt_records`, `payment_history`, `notifications`.
- `department_heads`, `registrar_admins`, `finance_office`.
- `withdrawn_students`, `graduates`, `payment_requests`, `receipts`.
- `user_consents`, `data_retention_policies`, `HU_semester_amounts`.

### Appendix B: API Endpoint Summary

| Method | Path | Use Case | Role |
|--------|------|----------|------|
| POST | `/api/auth/login` | UC-01 | All |
| GET | `/api/debt/balance` | UC-02 | Student |
| POST | `/api/payment/record` | UC-03 | Student |
| POST | `/api/payment/chapa/initialize`| UC-04 | Student |
| PATCH| `/api/payment/:id/proof` | UC-05 | Admin |
| POST | `/api/registrar/students/:id/clear`| UC-10 | Registrar |

### Appendix C: Use Case Descriptions (Full Table)
*(Refer to Section 3.4.1 of Project Documentation for full descriptions of UC-01 through UC-11)*

### Appendix D: Normalization Summary (BCNF)
The system database was designed through a rigorous normalization process to eliminate redundancy and ensure data integrity:
- **1NF**: Eliminated repeating groups (e.g., multiple receipt URLs in a single payment row).
- **2NF**: Removed partial dependencies (e.g., student name depends only on student ID, not payment ID).
- **3NF**: Removed transitive dependencies (e.g., department name moved to a separate `Department` table).
- **BCNF**: Ensured every determinant is a candidate key (the strongest practical form for this system).

### Appendix E: References
1. Ethiopian Council of Ministers Regulation No. 447/2024.
2. Ethiopia Personal Data Protection Proclamation No. 1320/2023.
3. Higher Education Proclamation No. 650/2009.
4. Chapa API Documentation (2025).
5. Firebase Security and Compliance Guidelines.
6. HU-IoT Informatics General Guidelines (2023).
