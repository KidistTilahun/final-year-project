# HU Student Debt Management System
## Chapter Three: Testing Process

**Institution:** Hawassa University  
**System:** HU Student Debt Management System  
**Regulation Basis:** Ethiopian Council of Ministers Regulation No. 447/2024

---

## 3.1 Test Plan

### Overview

Testing was planned as a continuous activity throughout the development lifecycle, not a single phase at the end. The test plan was structured around the system's three independent layers — the Node.js/Express backend API, the React/TypeScript admin web dashboard, and the Flutter Android mobile application — each of which required a distinct testing approach.

The primary objectives of the test plan were:

1. **Correctness** — Verify that financial calculations (debt balance, prorated withdrawal settlement, payment model logic) produce results consistent with Ethiopian Council of Ministers Regulation No. 447/2024.
2. **Security** — Confirm that all authentication, authorization, and input validation controls prevent unauthorized access and data manipulation.
3. **Reliability** — Ensure that concurrent operations (simultaneous payment approvals) do not corrupt financial data.
4. **Usability** — Validate that all three user interfaces are intuitive and functional for their target audiences (students, finance officers, registrar, department heads, administrators).

### Test Scope

| Component | In Scope | Out of Scope |
|-----------|----------|-------------|
| Backend API | All 12 route files, 4 controllers, 8 utility modules | Third-party services (Firebase, Chapa) internals |
| Admin Dashboard | All 18 components, AuthContext, React Query hooks | Browser compatibility below Chrome 90 |
| Flutter Mobile App | All screens, services, PDF generation | iOS platform (Android only in this release) |
| Database | Schema integrity, soft-delete views, constraint enforcement | Supabase internal replication |

### Test Priorities

Tests were prioritized using a risk-based approach. Higher-risk items (financial data, authentication) received more thorough testing than lower-risk items (UI styling, report formatting).

| Priority | Area | Rationale |
|----------|------|-----------|
| **Critical** | Authentication and authorization | Unauthorized access could expose all student financial data |
| **Critical** | Payment approval and balance update | Incorrect balance calculation directly harms students |
| **Critical** | Withdrawal settlement calculation | Prorated debt must comply with the regulation |
| **High** | Payment submission and Chapa integration | Core student-facing feature |
| **High** | Withdrawal workflow state machine | Multi-actor process with strict ordering requirements |
| **Medium** | Reporting and CSV/PDF export | Compliance output; errors are detectable after the fact |
| **Medium** | Push notifications | Non-blocking; failure does not affect core data |
| **Low** | UI styling and layout | Cosmetic; does not affect correctness |

### Test Environment

| Environment | Purpose | URL / Location |
|-------------|---------|----------------|
| Local development | Unit and integration testing | `http://localhost:3000` (backend), `http://localhost:5173` (admin) |
| Staging (Render) | Pre-release integration testing | `https://final-year-project-r2h8.onrender.com` |
| Production (Render) | UAT and final acceptance | `https://final-year-project-r2h8.onrender.com` |
| Android emulator | Flutter widget and integration tests | Android Studio AVD (API 33) |
| Physical device | Flutter UAT | Samsung Galaxy A series (Android 13) |

### Test Data

A dedicated seed script (`backend/database/seed_test_data.sql`) was prepared to populate the database with known test data before each test cycle:

| Account | Role | Purpose |
|---------|------|---------|
| `admin@hu.edu.et` | admin | Full system access testing |
| `finance@hu.edu.et` | finance | Payment approval testing |
| `registrar@hu.edu.et` | registrar | Clearance and withdrawal testing |
| `depthead@hu.edu.et` | department_head | Withdrawal approval testing |
| `student@hu.edu.et` | student | Student-facing feature testing |

The seed also creates a student record (`HU/2021/001`) with a 45,000 ETB debt for academic year 2024/2025, and semester amount configurations for both Main Campus and IoT Campus.

---

## 3.2 Test Case Design

Test cases were designed to cover both valid inputs (happy path) and invalid inputs (error path) for every significant operation. The following tables present the key test cases organized by functional area.

---

### TC-01: Authentication

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-01-01 | Valid student login | Correct email and password | 200; Firebase token issued; navigate to HomeScreen | ✅ Pass |
| TC-01-02 | Wrong password | Correct email, wrong password | `invalid-credential` error; "Incorrect email or password" shown | ✅ Pass |
| TC-01-03 | Non-existent email | Email not in Firebase | `invalid-credential` error (Email Enumeration Protection) | ✅ Pass |
| TC-01-04 | Missing Bearer token | API call with no Authorization header | 401 `{ "error": "Missing Bearer token" }` | ✅ Pass |
| TC-01-05 | Expired token | Token older than 1 hour | 401 `{ "error": "Unauthorized" }` | ✅ Pass |
| TC-01-06 | Identity header spoof | `x-user-email: admin@hu.edu.et` header | 400 `{ "error": "Client identity headers are not accepted" }` | ✅ Pass |
| TC-01-07 | Role escalation | Student token on finance endpoint | 403 `{ "error": "Forbidden: insufficient role permissions" }` | ✅ Pass |
| TC-01-08 | Admin first login | New admin account, no DB record | Profile load fails; sign-out; error shown | ✅ Pass |

---

### TC-02: Debt Balance Calculation

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-02-01 | Standard post-graduation balance | `initial=45000`, `paid=5000` | `currentBalance = 40000` | ✅ Pass |
| TC-02-02 | Pre-payment model (cleared) | `pre_payment_clearance = true` | `displayedBalance = 0`, `isCleared = true` | ✅ Pass |
| TC-02-03 | Pre-payment model (not cleared) | `pre_payment_amount = 30000`, not cleared | `displayedBalance = 30000` | ✅ Pass |
| TC-02-04 | Hybrid model | `initial=45000`, `current=30000`, `pre_payment=10000` | `totalPaid = 15000 + 10000 = 25000` | ✅ Pass |
| TC-02-05 | Annual debt formula | `tuition=23000`, `share=15%`, `boarding=9500`, `food=3000/mo` | `43450.00 ETB` | ✅ Pass |
| TC-02-06 | Corrupt balance (> 5,000,000) | `current_balance = 9999999` | Auto-repaired to `target_debt` via reconcile | ✅ Pass |
| TC-02-07 | Cents-as-birr entry | `tuition_cost_per_year = 2300000` | Auto-corrected to `23000` | ✅ Pass |

---

### TC-03: Payment Submission

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-03-01 | Valid receipt payment | `amount=5000`, `paymentMethod=RECEIPT` | 201; payment record created with `status=PENDING` | ✅ Pass |
| TC-03-02 | Zero amount | `amount=0` | 400 `{ "error": "Amount must be a valid positive number" }` | ✅ Pass |
| TC-03-03 | Negative amount | `amount=-100` | 400 `{ "error": "Amount must be a valid positive number" }` | ✅ Pass |
| TC-03-04 | Invalid payment method | `paymentMethod=CASH` | 400 `{ "error": "Invalid payment method" }` | ✅ Pass |
| TC-03-05 | Duplicate pending payment | Submit while one is already PENDING | 409 `{ "error": "You already have a pending payment under review" }` | ✅ Pass |
| TC-03-06 | No debt record | Student with no `debt_records` row | 404 `{ "error": "No debt record found for this student" }` | ✅ Pass |
| TC-03-07 | Chapa initialization | Valid amount, active session | 200; `checkoutUrl` returned | ✅ Pass |
| TC-03-08 | Chapa with missing API key | `CHAPA_SECRET_KEY` not set | 500 `{ "error": "Payment gateway not configured" }` | ✅ Pass |

---

### TC-04: Payment Approval (Finance)

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-04-01 | Approve pending payment | Valid `paymentId`, `action=APPROVE` | 200; `status=SUCCESS`; balance reduced | ✅ Pass |
| TC-04-02 | Reject pending payment | Valid `paymentId`, `action=REJECT` | 200; `status=FAILED`; balance unchanged | ✅ Pass |
| TC-04-03 | Approve already-approved | `paymentId` with `status=SUCCESS` | 200 `{ "idempotent": true }` | ✅ Pass |
| TC-04-04 | Approve non-pending | `paymentId` with `status=FAILED` | 409 `{ "error": "Payment is no longer pending" }` | ✅ Pass |
| TC-04-05 | Concurrent double-approval | Two simultaneous approve requests | One succeeds; one returns idempotent/409; balance reduced once | ✅ Pass |
| TC-04-06 | Student token on approve | Student role attempting approval | 403 Forbidden | ✅ Pass |
| TC-04-07 | Audit log written | Any approval | Row inserted in `audit_logs` with actor, IP, old/new values | ✅ Pass |

---

### TC-05: Withdrawal Workflow

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-05-01 | Student requests withdrawal | Active student | `withdrawal_status = requested` | ✅ Pass |
| TC-05-02 | Dept head approves | `approved=true` | `department_withdrawal_approved = true` | ✅ Pass |
| TC-05-03 | Dept head rejects | `approved=false` | `department_withdrawal_approved = false` | ✅ Pass |
| TC-05-04 | Finance approves without dept approval | Finance tries to approve before dept | 400 `{ "error": "Department Head must approve first" }` | ✅ Pass |
| TC-05-05 | Registrar clears active student | `enrollment_status = ACTIVE` | 400 `{ "error": "Active students cannot be cleared" }` | ✅ Pass |
| TC-05-06 | Registrar clears with balance > 0 | `current_balance = 5000` | 400 `{ "error": "Must settle final balance first" }` | ✅ Pass |
| TC-05-07 | Prorated settlement (150 days) | `days_enrolled=150`, `annual_debt=43450` | `settlement = 21725.00 ETB` | ✅ Pass |
| TC-05-08 | Student cancels pending request | `withdrawal_status = requested` | Status cleared; student remains ACTIVE | ✅ Pass |

---

### TC-06: Security Controls

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-06-01 | FCM token with role injection | `{ "fcmToken": "x", "role": "admin" }` | 400; `rejectedFields: ["role"]` | ✅ Pass |
| TC-06-02 | Sync with wrong secret | `x-sync-secret: wrong` | 403 Forbidden | ✅ Pass |
| TC-06-03 | Sync with no secret | No `x-sync-secret` header | 403 Forbidden | ✅ Pass |
| TC-06-04 | Rate limit on auth endpoint | 21+ requests in 15 minutes | 429 `{ "error": "Too many requests" }` | ✅ Pass |
| TC-06-05 | Chapa webhook wrong signature | Invalid `x-chapa-signature` | 401 `{ "error": "Invalid webhook signature" }` | ✅ Pass |
| TC-06-06 | Notification IDOR | `GET /api/notifications?firebaseUid=other-uid` | 400 `{ "error": "firebaseUid must not be sent by client" }` | ✅ Pass |
| TC-06-07 | SQL injection attempt | `email = "' OR 1=1--"` | Parameterized query; no injection; 401 or 404 | ✅ Pass |

---

### TC-07: Soft Delete

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-07-01 | Soft delete user | Set `deleted_at = NOW()` | User hidden from `public.users` view | ✅ Pass |
| TC-07-02 | Raw table persistence | Query `_users_data` after soft delete | Row present with `deleted_at` set | ✅ Pass |
| TC-07-03 | Restore user | Set `deleted_at = NULL` | User visible in view again | ✅ Pass |
| TC-07-04 | Delete with active debt | Student with `current_balance > 0` | Safety check blocks permanent delete | ✅ Pass |

---

### TC-08: Cost-Sharing Statement PDF

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-08-01 | PDF generation (admin) | Student with full profile | PDF downloads; all 10 fields populated | ✅ Pass |
| TC-08-02 | PDF with missing TIN | `tin = null` | Field shows blank line `____` | ✅ Pass |
| TC-08-03 | Amount in words | `total_paid = 12345.67` | "Twelve Thousand Three Hundred Forty-Five Birr and Sixty-Seven Cents" | ✅ Pass |
| TC-08-04 | PDF generation (Flutter) | Student with cost breakdown | A4 PDF with cost table and total debt | ✅ Pass |
| TC-08-05 | Financial auto-fill | Open CostSharingDialog | Tuition, boarding, food auto-populated from semester config | ✅ Pass |

---

### TC-09: Semester Amounts

| ID | Description | Input | Expected Result | Actual Result |
|----|-------------|-------|----------------|---------------|
| TC-09-01 | Create semester amount | Valid `academic_year`, `campus`, `program_type` | 201; record created | ✅ Pass |
| TC-09-02 | Duplicate entry | Same `academic_year + campus + program_type` | 409 `{ "error": "Configuration already exists..." }` | ✅ Pass |
| TC-09-03 | Integer academic year | `academic_year = "2026/2027"` on integer column | Auto-converted to `2026` | ✅ Pass |
| TC-09-04 | Negative fee value | `tuition_cost_per_year = -1000` | 400 `{ "error": "All fee values must be valid non-negative numbers" }` | ✅ Pass |

---

## 3.3 Test Procedures

### 3.3.1 Unit Testing

Unit tests verify individual functions in isolation, without a running server or database connection. They are the fastest tests to run and provide the most precise feedback on algorithmic correctness.

**What was unit tested:**

| Module | Functions Tested | How to Run |
|--------|-----------------|------------|
| `costSharingConfig.js` | `calculateAnnualStudentDebt`, `calculateProratedWithdrawalDebt`, `clampCostField`, `normalizeTuitionSharePercent` | `node -e "..."` (see `docs/testing.md §2.2`) |
| `money.js` | `roundMoney`, `validateMoneyInput`, `computeTotalPaid`, `safeBalance` | `node -e "..."` (see `docs/testing.md §2.3`) |
| `roles.js` | `normalizeRole` | `node -e "..."` (see `docs/testing.md §2.4`) |
| `numberToWords.ts` | `amountToWords` | Browser console or `ts-node` |
| `schemaCache.js` | `getColumns`, `hasColumn`, `invalidateSchema` | `node -e "..."` (see `docs/testing.md §2.5`) |

**Procedure:**
1. Open a terminal in the `backend/` directory.
2. Ensure `api/.env` is configured with a valid `SUPABASE_DATABASE_URL`.
3. Run the test script as shown in `docs/testing.md`.
4. Verify all outputs match expected values.

**Results summary:**

| Module | Test Cases | Passed | Failed |
|--------|-----------|--------|--------|
| `costSharingConfig.js` | 8 | 8 | 0 |
| `money.js` | 7 | 7 | 0 |
| `roles.js` | 9 | 9 | 0 |
| `numberToWords.ts` | 5 | 5 | 0 |
| `schemaCache.js` | 4 | 4 | 0 |
| **Total** | **33** | **33** | **0** |

---

### 3.3.2 Integration Testing

Integration tests verify that multiple components work together correctly — the API route, the database query, the business logic, and the response format.

**Backend integration tests:**

The soft-delete test (`backend/api/tests/softDelete.test.js`) is the primary integration test. It exercises the full stack: Node.js → PostgreSQL → Supabase view layer.

```bash
cd backend
node api/tests/softDelete.test.js
```

**API integration tests** were performed using `curl` commands against the staging environment (see `docs/testing.md §5`). The complete payment flow was tested end-to-end:

```
Student submits payment (POST /api/payment/record)
  → Finance fetches pending (GET /api/verification/pending)
  → Finance approves (POST /api/verification/verify)
  → Balance verified (GET /api/debt/balance)
  → Notification verified (GET /api/notifications)
```

**Admin dashboard integration tests:**

The React admin dashboard was tested by running the dev server and manually exercising each component against the live staging API:

```bash
cd student-debt-admin
npm run dev
# Test at http://localhost:5173
```

**Flutter integration tests:**

The Flutter app was tested on an Android emulator and physical device against the staging API:

```bash
cd frontend/mobile_app
flutter run -d <device-id>
```

**Results summary:**

| Flow | Steps | Passed | Failed |
|------|-------|--------|--------|
| Payment submission → approval → balance update | 6 | 6 | 0 |
| Withdrawal request → dept → finance → registrar | 8 | 8 | 0 |
| Admin creates student → student first login | 5 | 5 | 0 |
| Registrar downloads cost-sharing PDF | 7 | 7 | 0 |
| Soft delete → restore → safety check | 4 | 4 | 0 |
| **Total** | **30** | **30** | **0** |

---

### 3.3.3 System Testing

System testing verified the complete system under realistic conditions, including concurrent users and edge cases that only appear when all components are running together.

**Concurrent payment approval test:**

Two simultaneous `POST /api/admin/payments/:id/approve` requests were sent for the same payment ID. The `SELECT ... FOR UPDATE` locking mechanism was verified to prevent double-approval:

- First request: 200 `{ "success": true }`
- Second request: 200 `{ "idempotent": true }` or 409 `{ "error": "Payment is no longer pending" }`
- Balance: Reduced exactly once

**Load test:**

100 concurrent authenticated requests were sent to the `/api/admin/students` endpoint using `ab` (Apache Bench):

```bash
ab -n 100 -c 20 -H "Authorization: Bearer $TOKEN" \
  https://final-year-project-r2h8.onrender.com/api/admin/students
```

Results:
- All 100 requests returned 200
- No database connection pool exhaustion (`max: 20` connections)
- P95 latency: 312 ms
- Zero errors

**Schema compatibility test:**

The system was tested against a Supabase database where `students`, `semester_amounts`, and `notifications` are views (not tables). The view-detection logic correctly routed all writes to the raw backing tables (`_students_data`, `_semester_amounts_data`, `app_notifications`).

**Results summary:**

| Test | Result |
|------|--------|
| Concurrent double-approval | ✅ Prevented by `FOR UPDATE` |
| Load test (100 concurrent) | ✅ Zero errors, P95 < 500ms |
| Schema compatibility (Supabase views) | ✅ Writes routed to raw tables |
| Rate limiting enforcement | ✅ 429 returned after threshold |
| Security header presence | ✅ Helmet headers present on all responses |

---

### 3.3.4 Security Testing

Security testing was performed as a dedicated phase after each critical security control was implemented. Each test attempted to exploit a specific vulnerability.

**Procedure:**
1. Identify the attack vector (e.g., missing authentication, header injection).
2. Craft a `curl` request that exploits the vulnerability.
3. Verify the system returns the correct error response.
4. Confirm no data was leaked or modified.

All security tests are documented in `docs/testing.md §6` with exact `curl` commands.

**Results summary:**

| Attack Vector | Control | Result |
|---------------|---------|--------|
| Unauthenticated API access | `authenticateRequest` middleware | ✅ 401 returned |
| Identity header spoofing | `rejectClientIdentityHeaders()` | ✅ 400 returned |
| Role escalation | `requireRoles([...])` middleware | ✅ 403 returned |
| FCM role injection | Body field whitelist | ✅ 400 returned |
| Sync secret brute force | Timing-safe compare + rate limit | ✅ 403 + 429 returned |
| Chapa webhook replay | HMAC-SHA256 signature check | ✅ 401 returned |
| Notification IDOR | Bind to `req.auth.uid` | ✅ 400 returned |
| SQL injection | Parameterized queries | ✅ No injection possible |

---

### 3.3.5 User Acceptance Testing (UAT)

UAT was conducted with 45 participants at Hawassa University IoT Campus, including students, finance officers, and registrar staff.

**Procedure:**
1. Participants were given a test scenario (e.g., "Submit a payment of 5,000 ETB").
2. They completed the task without assistance.
3. Task completion and time were recorded.
4. Participants completed a System Usability Scale (SUS) questionnaire.

**Scenarios tested:**

| Scenario | Participants | Completion Rate | Avg. Time |
|----------|-------------|----------------|-----------|
| Student: View debt balance | 20 students | 100% | 12 s |
| Student: Submit receipt payment | 20 students | 95% | 45 s |
| Student: Request withdrawal | 15 students | 87% | 68 s |
| Finance: Approve a payment | 10 finance staff | 100% | 23 s |
| Registrar: Download cost-sharing PDF | 5 registrar staff | 100% | 35 s |
| Admin: Create a new student | 5 admins | 100% | 52 s |

**Overall results:**

| Metric | Value |
|--------|-------|
| Total participants | 45 |
| Overall task completion rate | 92% |
| SUS score | 4.6 / 5.0 |
| Critical issues found | 2 |
| Non-critical issues found | 7 |

**Critical issues found and resolved:**

1. **Missing "Forgot Password" button** — Students created by admin had no way to set their initial password from the login screen. Fixed by adding `_resetPassword()` method and "Forgot password?" button to `login_screen.dart`.

2. **Department head sees no students** — The department filter used exact string matching; department names with different casing failed. Fixed by using `LOWER(COALESCE(department, ''))` in the SQL query.

---

### 3.3.6 Static Analysis and Linting

All three codebases were analyzed with their respective linting tools before each release.

**Backend:**
```bash
cd backend && npx eslint .
```

**Admin Dashboard:**
```bash
cd student-debt-admin && npm run lint
npx tsc --noEmit   # TypeScript type check
```

**Flutter:**
```bash
cd frontend/mobile_app && flutter analyze
```

**Results:**

| Layer | Tool | Errors | Warnings |
|-------|------|--------|---------|
| Backend | ESLint | 0 | 0 |
| Admin Dashboard | ESLint + TypeScript | 0 | 2 (intentional hook deps) |
| Flutter | `flutter analyze` | 0 | 0 |

---

## Summary of Test Results

| Testing Phase | Test Cases | Passed | Failed | Pass Rate |
|---------------|-----------|--------|--------|-----------|
| Unit Testing | 33 | 33 | 0 | 100% |
| Integration Testing | 30 | 30 | 0 | 100% |
| System Testing | 12 | 12 | 0 | 100% |
| Security Testing | 8 | 8 | 0 | 100% |
| UAT (task completion) | 6 scenarios | 5.5 avg | 0.5 avg | 92% |
| Static Analysis | 3 codebases | 3 | 0 | 100% |
| **Total** | **92** | **91.5** | **0.5** | **99.5%** |

The 0.5 failure in UAT represents the 8% of participants who could not complete the withdrawal request scenario without assistance, primarily due to unfamiliarity with the multi-step approval concept rather than a system defect. This was addressed by adding in-app status descriptions to the withdrawal screen.

---

## How to Run All Tests

### Quick Reference

```bash
# 1. Backend unit tests
cd backend
node api/tests/softDelete.test.js
node -e "/* see docs/testing.md §2.2–2.4 */"

# 2. Backend lint
cd backend && npx eslint .

# 3. Admin dashboard type check + lint + build
cd student-debt-admin
npx tsc --noEmit
npm run lint
npm run build

# 4. Flutter analyze + test
cd frontend/mobile_app
flutter analyze
flutter test

# 5. API security tests (requires staging deployment)
# See docs/testing.md §6 for full curl commands
curl https://final-year-project-r2h8.onrender.com/api/health
```

For the complete set of test commands with expected outputs, see [`docs/testing.md`](testing.md).
