# HU Student Debt System — Testing Guide

This document explains **how to run every test** in the project — backend, admin dashboard, and Flutter mobile app — and what each test verifies.

---

## Table of Contents

1. [Prerequisites](#1-prerequisites)
2. [Backend Tests](#2-backend-tests)
3. [Admin Dashboard Tests (React/TypeScript)](#3-admin-dashboard-tests-reacttypescript)
4. [Flutter Mobile App Tests](#4-flutter-mobile-app-tests)
5. [API Integration Tests (Postman / curl)](#5-api-integration-tests-postman--curl)
6. [Security Tests](#6-security-tests)
7. [End-to-End Manual Test Flows](#7-end-to-end-manual-test-flows)

---

## 1. Prerequisites

### Backend
```bash
cd backend
npm install
cp api/.env.example api/.env   # fill in SUPABASE_DATABASE_URL, Firebase credentials
```

### Admin Dashboard
```bash
cd student-debt-admin
npm install
```

### Flutter
```bash
cd frontend/mobile_app
flutter pub get
```

---

## 2. Backend Tests

### 2.1 Soft-Delete Mechanism Test

**File:** `backend/api/tests/softDelete.test.js`  
**What it tests:** The Supabase soft-delete pattern — that deleted records disappear from views but remain in raw `_*_data` tables, and that the restore mechanism works correctly.

**How to run:**
```bash
cd backend
node api/tests/softDelete.test.js
```

**Expected output:**
```
🧪 Starting Soft Delete Mechanism Tests...

--- Test 1: Basic Soft Delete ---
✅ Created user: 42
🗑️ Soft deleted user
✅ User correctly hidden from view
✅ User still exists in raw table

--- Test 2: Restore Mechanism ---
✅ User successfully restored and visible in view

--- Test 3: Permanent Delete Safety ---
✅ Created student with active debt: 17
✅ Safety check correctly detected active debt

--- Cleaning Up ---
✅ Test data removed

🎉 ALL TESTS PASSED SUCCESSFULLY!
```

**What each test case verifies:**

| Test | Input | Expected |
|------|-------|----------|
| Soft delete | Set `deleted_at = NOW()` on a user | User hidden from `public.users` view |
| Raw table persistence | Query `public._users_data` after soft delete | Row still present with `deleted_at` set |
| Restore | Set `deleted_at = NULL` on raw table | User visible in view again |
| Safety check | Student with `current_balance > 0` | Permanent delete blocked |

---

### 2.2 Financial Algorithm Tests (Manual Node.js)

These verify the core debt calculation formulas against known values from the regulation.

**How to run:**
```bash
cd backend
node -e "
const { calculateAnnualStudentDebt, calculateProratedWithdrawalDebt } = require('./api/utils/costSharingConfig');

// Test 1: Standard annual debt
const config = {
  tuitionCostPerYear: 23000,
  boardingCostPerYear: 9500,
  foodCostPerMonth: 3000,
  healthInsuranceFee: 200,
  otherFees: 350,
};
const annual = calculateAnnualStudentDebt(config, 15);
console.log('Annual debt:', annual, '— expected: 43450.00');
// (23000 × 0.15) + 9500 + (3000 × 10) + 200 + 350 = 3450 + 9500 + 30000 + 200 + 350

// Test 2: Prorated withdrawal (150 days enrolled)
const prorated = calculateProratedWithdrawalDebt(config, 15, 150);
console.log('Prorated (150 days):', prorated, '— expected: 21725.00');
// 43450 × (150/300) = 21725

// Test 3: Corrupt value auto-correction (cents entered as birr)
const corruptConfig = { ...config, tuitionCostPerYear: 2300000 };
const corrected = calculateAnnualStudentDebt(corruptConfig, 15);
console.log('Corrupt value corrected:', corrected, '— expected: 43450.00');
"
```

---

### 2.3 Money Utility Tests

```bash
cd backend
node -e "
const { roundMoney, validateMoneyInput, computeTotalPaid, safeBalance } = require('./api/utils/money');

console.log(roundMoney(1234.567));          // 1234.57
console.log(roundMoney(-5));                // 0
console.log(roundMoney(100000000));         // 99999999.99 (capped)

const v1 = validateMoneyInput(1500);
console.log(v1);                            // { ok: true, value: 1500 }

const v2 = validateMoneyInput(-100);
console.log(v2);                            // { ok: false, error: 'amount must be greater than zero' }

const v3 = validateMoneyInput('abc');
console.log(v3);                            // { ok: false, error: 'amount must be a valid number' }

console.log(computeTotalPaid(45000, 30000)); // 15000
console.log(safeBalance(-500));              // 0
"
```

---

### 2.4 Role Normalization Tests

```bash
cd backend
node -e "
const { normalizeRole } = require('./api/utils/roles');

const cases = [
  ['ADMIN', 'admin'],
  ['ADMINISTRATOR', 'admin'],
  ['FINANCE_OFFICER', 'finance'],
  ['REGISTRAR', 'registrar'],
  ['DEPARTMENT_HEAD', 'department_head'],
  ['STUDENT', 'student'],
  ['unknown_role', 'student'],
  [null, 'student'],
  ['', 'student'],
];

let passed = 0;
cases.forEach(([input, expected]) => {
  const result = normalizeRole(input);
  const ok = result === expected;
  console.log(ok ? '✅' : '❌', JSON.stringify(input), '->', result, ok ? '' : '(expected ' + expected + ')');
  if (ok) passed++;
});
console.log(passed + '/' + cases.length + ' passed');
"
```

---

### 2.5 Schema Cache Tests

```bash
cd backend
node -e "
require('dotenv').config({ path: './api/.env' });
const { getColumns, hasColumn, invalidateSchema } = require('./api/utils/schemaCache');

async function run() {
  // First call — hits DB
  const t1 = Date.now();
  const cols = await getColumns('users');
  console.log('First call (DB):', Date.now() - t1, 'ms — columns:', cols.size);

  // Second call — from cache (should be ~0ms)
  const t2 = Date.now();
  const cols2 = await getColumns('users');
  console.log('Second call (cache):', Date.now() - t2, 'ms — columns:', cols2.size);

  // hasColumn
  const hasEmail = await hasColumn('users', 'email');
  console.log('has email column:', hasEmail); // true

  const hasFake = await hasColumn('users', 'nonexistent_column');
  console.log('has nonexistent column:', hasFake); // false

  // Invalidate and re-fetch
  invalidateSchema('users');
  const t3 = Date.now();
  await getColumns('users');
  console.log('After invalidate (DB again):', Date.now() - t3, 'ms');

  process.exit(0);
}
run().catch(e => { console.error(e); process.exit(1); });
"
```

---

### 2.6 API Health Check

```bash
# Verify the server is running and DB is connected
curl https://final-year-project-r2h8.onrender.com/api/health
# Expected: { "status": "OK", "timestamp": "..." }

curl https://final-year-project-r2h8.onrender.com/api/health/full
# Expected: { "status": "OK", "checks": { "database": { "status": "connected", ... }, "firebase": { "status": "initialized" } } }
```

---

## 3. Admin Dashboard Tests (React/TypeScript)

### 3.1 TypeScript Type Check

Catches type errors across all components without running the app.

```bash
cd student-debt-admin
npx tsc --noEmit
```

**Expected:** No output (zero errors).

---

### 3.2 ESLint

```bash
cd student-debt-admin
npm run lint
```

**Expected:** No errors. Warnings about `react-hooks/exhaustive-deps` are acceptable if the dependency is intentionally omitted with a comment.

---

### 3.3 Build Verification

Verifies the production bundle compiles without errors.

```bash
cd student-debt-admin
npm run build
```

**Expected:**
```
✓ built in Xs
dist/index.html                   X kB
dist/assets/index-[hash].js       X kB
```

---

### 3.4 Manual Component Tests (Dev Server)

Start the dev server and test each component manually:

```bash
cd student-debt-admin
npm run dev
# Opens at http://localhost:5173
```

**Login test:**
1. Navigate to `http://localhost:5173`
2. Enter `admin@hu.edu.et` credentials
3. Expected: Redirected to `/reports` dashboard

**Student creation test:**
1. Go to Student Management → Add Student
2. Fill all required fields
3. Expected: Success dialog with password reset link

**Payment approval test:**
1. Go to Payment Review
2. Click Approve on a pending payment
3. Expected: Status changes to SUCCESS; snackbar confirms

---

### 3.5 React Query Cache Test

Open browser DevTools → Network tab, then:

1. Navigate to Dashboard (loads `analytics:debt-overview`)
2. Navigate away and back within 30 seconds
3. Expected: **No new network request** (served from React Query cache with `staleTime: 30_000`)
4. Wait 30+ seconds, navigate away and back
5. Expected: New request fires (cache expired)

---

## 4. Flutter Mobile App Tests

### 4.1 Static Analysis (Lint)

```bash
cd frontend/mobile_app
flutter analyze
```

**Expected:**
```
No issues found! (ran in Xs)
```

Any `info` level hints are acceptable. `warning` or `error` level issues must be fixed.

---

### 4.2 Widget Tests

```bash
cd frontend/mobile_app
flutter test
```

**Current test file:** `test/widget_test.dart`

The default smoke test verifies the app widget tree builds without crashing.

**Expected:**
```
00:XX +1: All tests passed!
```

---

### 4.3 Run on Emulator / Device

```bash
cd frontend/mobile_app

# List available devices
flutter devices

# Run on a specific device
flutter run -d <device-id>

# Run on all connected devices
flutter run -d all
```

**Manual test checklist on device:**

| Screen | Action | Expected |
|--------|--------|----------|
| Launcher | Tap "Student Login" | Navigate to login screen |
| Login | Enter valid credentials | Navigate to HomeScreen |
| Login | Enter wrong password | Show "Incorrect email or password" snackbar |
| Login | Tap "Forgot password?" with email filled | Show "Password reset email sent" snackbar |
| Home — Balance tab | Load | Show current balance in ETB |
| Home — Payments tab | Load | Show payment history list |
| Home — Notifications tab | Load | Show notification list |
| Payment screen | Enter amount, tap Pay | Navigate to Chapa checkout |
| PDF export | Tap "Download Statement" | PDF opens in viewer |

---

### 4.4 Build APK (Release)

```bash
cd frontend/mobile_app
flutter build apk --release
```

**Expected:**
```
✓ Built build/app/outputs/flutter-apk/app-release.apk (XX.XMB)
```

Install on a physical device to verify:
```bash
flutter install
```

---

### 4.5 Firebase Auth Test (Device)

With the app running on a real device:

1. Use a student account created via the admin dashboard
2. Tap "Forgot password?" → enter the student email → tap Send
3. Check the email inbox for the Firebase reset link
4. Set a new password via the link
5. Log in with the new password
6. Expected: Successful login, navigates to HomeScreen

---

## 5. API Integration Tests (Postman / curl)

### 5.1 Get a Firebase ID Token

Before running authenticated tests, get a token:

```bash
# Replace with real Firebase API key and credentials
curl -X POST \
  "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=YOUR_FIREBASE_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"email":"student@hu.edu.et","password":"YOUR_PASSWORD","returnSecureToken":true}'

# Copy the "idToken" field from the response
export TOKEN="eyJhbGci..."
```

---

### 5.2 Student Debt Balance

```bash
curl https://final-year-project-r2h8.onrender.com/api/debt/balance \
  -H "Authorization: Bearer $TOKEN"

# Expected 200:
# { "success": true, "data": { "currentBalance": 45000, "studentName": "...", ... } }
```

---

### 5.3 Submit a Payment

```bash
curl -X POST https://final-year-project-r2h8.onrender.com/api/payment/record \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"amount": 5000, "paymentMethod": "RECEIPT", "notes": "Test payment"}'

# Expected 201:
# { "success": true, "payment": { "payment_id": X, "status": "PENDING", ... } }
```

---

### 5.4 Finance: Get Pending Payments

```bash
# Use a finance/admin token
export FINANCE_TOKEN="eyJhbGci..."

curl https://final-year-project-r2h8.onrender.com/api/verification/pending \
  -H "Authorization: Bearer $FINANCE_TOKEN"

# Expected 200:
# { "success": true, "pendingPayments": [...] }
```

---

### 5.5 Finance: Approve a Payment

```bash
curl -X POST https://final-year-project-r2h8.onrender.com/api/verification/verify \
  -H "Authorization: Bearer $FINANCE_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"paymentId": 1, "action": "APPROVE"}'

# Expected 200:
# { "success": true, "message": "Payment approved successfully", "newStatus": "SUCCESS" }
```

---

### 5.6 Semester Amounts

```bash
curl https://final-year-project-r2h8.onrender.com/api/admin/semester-amounts \
  -H "Authorization: Bearer $FINANCE_TOKEN"

# Expected 200:
# { "success": true, "amounts": [...] }
```

---

## 6. Security Tests

These tests verify that security controls are working. All should return errors, not data.

### 6.1 Unauthenticated Access (should return 401)

```bash
# No token — must be rejected
curl https://final-year-project-r2h8.onrender.com/api/debt/balance
# Expected: 401 { "error": "Missing Bearer token" }

curl https://final-year-project-r2h8.onrender.com/api/verification/pending
# Expected: 401 { "error": "Missing Bearer token" }

curl -X POST https://final-year-project-r2h8.onrender.com/api/verification/verify \
  -H "Content-Type: application/json" \
  -d '{"paymentId":1,"action":"APPROVE"}'
# Expected: 401 { "error": "Missing Bearer token" }
```

---

### 6.2 Identity Header Spoofing (should return 400)

```bash
curl https://final-year-project-r2h8.onrender.com/api/debt/balance \
  -H "x-user-email: admin@hu.edu.et"
# Expected: 400 { "error": "Client identity headers are not accepted..." }

curl https://final-year-project-r2h8.onrender.com/api/debt/balance \
  -H "x-firebase-uid: fake-uid-12345"
# Expected: 400 { "error": "Client identity headers are not accepted..." }
```

---

### 6.3 Role Escalation (should return 403)

```bash
# Student token trying to access finance endpoint
curl https://final-year-project-r2h8.onrender.com/api/verification/pending \
  -H "Authorization: Bearer $STUDENT_TOKEN"
# Expected: 403 { "error": "Forbidden: insufficient role permissions" }

# Student token trying to approve a payment
curl -X POST https://final-year-project-r2h8.onrender.com/api/verification/verify \
  -H "Authorization: Bearer $STUDENT_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"paymentId":1,"action":"APPROVE"}'
# Expected: 403 { "error": "Forbidden: insufficient role permissions" }
```

---

### 6.4 FCM Token Endpoint — Role Injection (should return 400)

```bash
curl -X POST https://final-year-project-r2h8.onrender.com/api/user/fcm-token \
  -H "Authorization: Bearer $STUDENT_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"fcmToken":"test-token","role":"admin","email":"hacker@example.com"}'
# Expected: 400 { "error": "Only fcmToken is accepted...", "rejectedFields": ["role","email"] }
```

---

### 6.5 Sync Secret (should return 403)

```bash
# Wrong secret
curl -X POST https://final-year-project-r2h8.onrender.com/api/auth/sync-firebase-users \
  -H "x-sync-secret: wrong-secret"
# Expected: 403 { "error": "Forbidden" }

# No secret
curl -X POST https://final-year-project-r2h8.onrender.com/api/auth/sync-firebase-users
# Expected: 403 { "error": "Forbidden" }
```

---

### 6.6 Rate Limiting (should return 429 after threshold)

```bash
# Send 25 requests to the auth endpoint (limit is 20 per 15 minutes)
for i in $(seq 1 25); do
  curl -s -o /dev/null -w "%{http_code}\n" \
    -X POST https://final-year-project-r2h8.onrender.com/api/auth/sync-firebase-users \
    -H "x-sync-secret: wrong"
done
# Expected: First 20 return 403, requests 21-25 return 429
```

---

### 6.7 Double-Approval Prevention

```bash
# Approve the same payment twice simultaneously
PAYMENT_ID=1

curl -X POST https://final-year-project-r2h8.onrender.com/api/admin/payments/$PAYMENT_ID/approve \
  -H "Authorization: Bearer $FINANCE_TOKEN" \
  -H "Content-Type: application/json" &

curl -X POST https://final-year-project-r2h8.onrender.com/api/admin/payments/$PAYMENT_ID/approve \
  -H "Authorization: Bearer $FINANCE_TOKEN" \
  -H "Content-Type: application/json" &

wait
# Expected: One returns 200 { "success": true }, the other returns 200 { "idempotent": true }
# or 409 { "error": "Payment is no longer pending" }
# The balance must only be reduced ONCE
```

---

## 7. End-to-End Manual Test Flows

These flows test the complete system across all three layers.

### Flow 1: Student Payment → Finance Approval → Balance Update

| Step | Actor | Action | Expected |
|------|-------|--------|----------|
| 1 | Student (mobile) | Log in | HomeScreen loads with current balance |
| 2 | Student (mobile) | Submit receipt payment of 5,000 ETB | "Payment Submitted" notification |
| 3 | Finance (web) | Open Payment Review | New pending payment visible |
| 4 | Finance (web) | Click Approve | Status → SUCCESS; snackbar confirms |
| 5 | Student (mobile) | Refresh balance | Balance reduced by 5,000 ETB |
| 6 | Student (mobile) | Check notifications | "Payment Approved" push notification received |

---

### Flow 2: Student Withdrawal → Full Approval Chain

| Step | Actor | Action | Expected |
|------|-------|--------|----------|
| 1 | Student (mobile) | Request withdrawal | Status → "requested" |
| 2 | Dept Head (web) | Open Department Dashboard | Withdrawal request visible |
| 3 | Dept Head (web) | Approve | Status → "academic_approved" |
| 4 | Finance (web) | Open Withdrawal Approvals | Request visible |
| 5 | Finance (web) | Confirm payment and approve | Status → "finance_approved"; enrollment → WITHDRAWN |
| 6 | Registrar (web) | Open Registrar Dashboard | Student visible with zero balance |
| 7 | Registrar (web) | Grant clearance | Status → CLEARED; push notification sent to student |
| 8 | Student (mobile) | Check dashboard | Clearance banner shown |

---

### Flow 3: Admin Creates Student → Student First Login

| Step | Actor | Action | Expected |
|------|-------|--------|----------|
| 1 | Admin (web) | Add Student with email | Success dialog with password reset link |
| 2 | Admin | Copy and share reset link with student | — |
| 3 | Student | Open reset link in browser | Firebase password reset page |
| 4 | Student | Set new password | Password updated |
| 5 | Student (mobile) | Log in with new password | HomeScreen loads |
| 6 | Student (mobile) | View balance | Debt record visible |

---

### Flow 4: Registrar Downloads Cost-Sharing Statement

| Step | Actor | Action | Expected |
|------|-------|--------|----------|
| 1 | Registrar (web) | Open Registrar Dashboard | Student list loads |
| 2 | Registrar (web) | Click "Cost-Sharing" for a student | Dialog opens with auto-filled student info |
| 3 | Registrar (web) | Verify financial summary section | Tuition, boarding, food costs shown from semester config |
| 4 | Registrar (web) | Fill in TIN and preparatory school if missing | Fields editable |
| 5 | Registrar (web) | Click "Save Data" | Profile fields saved |
| 6 | Registrar (web) | Click "Download PDF" | PDF downloads as `HU_CostSharing_HU2021001.pdf` |
| 7 | Registrar | Open PDF | All fields populated; bilingual header; payment table; signature lines |
