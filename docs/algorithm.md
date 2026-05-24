# HU Student Debt System — Algorithm Reference

This document describes every significant algorithm used across the backend (Node.js), admin dashboard (React/TypeScript), and mobile app (Flutter/Dart). Algorithms are grouped by domain.

---

## Table of Contents

1. [Cost-Sharing Debt Calculation](#1-cost-sharing-debt-calculation)
2. [Prorated Withdrawal Settlement](#2-prorated-withdrawal-settlement)
3. [Debt Reconciliation (Batch Repair)](#3-debt-reconciliation-batch-repair)
4. [Department Cost Configuration Resolution](#4-department-cost-configuration-resolution)
5. [Academic Year Resolution](#5-academic-year-resolution)
6. [Payment Model Logic](#6-payment-model-logic)
7. [Role Normalization](#7-role-normalization)
8. [Money Arithmetic & Validation](#8-money-arithmetic--validation)
9. [Cost Field Clamping (Corruption Guard)](#9-cost-field-clamping-corruption-guard)
10. [Schema Cache (Query Deduplication)](#10-schema-cache-query-deduplication)
11. [Authentication Flow](#11-authentication-flow)
12. [Secure Password Generation](#12-secure-password-generation)
13. [Firebase Sync Secret Comparison](#13-firebase-sync-secret-comparison)
14. [Rate Limiting](#14-rate-limiting)
15. [Payment Approval (Optimistic Locking)](#15-payment-approval-optimistic-locking)
16. [Chapa Webhook Signature Verification](#16-chapa-webhook-signature-verification)
17. [Number-to-Words Conversion (ETB)](#17-number-to-words-conversion-etb)
18. [Cost-Sharing Statement PDF Generation](#18-cost-sharing-statement-pdf-generation)
19. [Audit Log Write](#19-audit-log-write)
20. [In-Memory / Redis Cache](#20-in-memory--redis-cache)
21. [Notification Delivery](#21-notification-delivery)
22. [Supabase View Detection (Write-Target Resolution)](#22-supabase-view-detection-write-target-resolution)
23. [Credit-Load Tuition Share Adjustment](#23-credit-load-tuition-share-adjustment)
24. [Withdrawal Workflow State Machine](#24-withdrawal-workflow-state-machine)
25. [Clearance Validation](#25-clearance-validation)

---

## 1. Cost-Sharing Debt Calculation

**File:** `backend/api/utils/costSharingConfig.js` → `calculateAnnualStudentDebt()`  
**Policy basis:** Ethiopian Council of Ministers Regulation No. 447/2024

### Formula

```
tuition_debt   = tuition_cost_per_year × (tuition_share_percent / 100)
food_debt      = food_cost_per_month × food_months_per_year          (default: 10)
annual_debt    = tuition_debt + boarding_cost_per_year + food_debt
                 + health_insurance_fee + other_fees
annual_debt    = min(annual_debt, MAX_ANNUAL_DEBT_ETB)               (cap: 250,000 ETB)
```

### Constants

| Constant | Value | Purpose |
|----------|-------|---------|
| `FOOD_MONTHS_PER_YEAR` | 10 | Months food obligation applies per academic year |
| `MAX_ANNUAL_DEBT_ETB` | 250,000 | Hard cap to prevent corrupt config producing absurd balances |
| `MAX_TUITION_PER_YEAR` | 500,000 | Sanity clamp on raw DB values |
| `MAX_BOARDING_PER_YEAR` | 200,000 | Sanity clamp |
| `MAX_FOOD_PER_MONTH` | 20,000 | Sanity clamp |

### Steps

1. Sanitize all cost fields through `clampCostField()` (see §9).
2. Normalize `tuition_share_percent`: if value > 100 and ≤ 10,000, divide by 100 (handles legacy percent-as-integer storage).
3. Clamp months to `[0, FOOD_MONTHS_PER_YEAR]`.
4. Sum all components.
5. Apply `MAX_ANNUAL_DEBT_ETB` cap.
6. Round to 2 decimal places.

---

## 2. Prorated Withdrawal Settlement

**File:** `backend/api/utils/costSharingConfig.js` → `calculateProratedWithdrawalDebt()`  
**Also:** `backend/api/routes/registrarRoutes.js` → `calculateFinalWithdrawalSettlement()`

When a student withdraws mid-year, their debt obligation is prorated by days enrolled.

### Formula

```
annual_debt    = calculateAnnualStudentDebt(config, tuition_share_percent)
capped_days    = min(max(1, days_enrolled), MAX_ACADEMIC_YEAR_DAYS)   (cap: 300 days)
proration_factor = capped_days / MAX_ACADEMIC_YEAR_DAYS
settlement_debt  = round(annual_debt × proration_factor, 2)
```

### Days Enrolled Calculation

```
days_enrolled = ceil((withdrawal_date - enrollment_date) / 86,400,000 ms)
days_enrolled = max(1, days_enrolled)
```

### Months Enrolled (for food)

```
months_enrolled = max(1, ceil(days_enrolled / 30))
prorated_food   = food_cost_per_month × months_enrolled
```

The financial-statement endpoint uses a slightly different split:

```
prorated_tuition  = tuition_share × (days_enrolled / 300)
prorated_boarding = boarding_cost × (days_enrolled / 300)
prorated_food     = food_cost_per_month × months_enrolled
settlement_amount = prorated_tuition + prorated_boarding + prorated_food
settlement_balance = max(0, settlement_amount - total_paid)
```

---

## 3. Debt Reconciliation (Batch Repair)

**File:** `backend/api/utils/costSharingConfig.js` → `syncStudentDebtFromDepartmentConfig()`  
**Triggered by:** `POST /api/admin/debt/reconcile`

Repairs corrupt `debt_records` rows where the stored balance is implausibly large.

### Algorithm

```
for each active/graduated student:
  1. Resolve department cost config (§4)
  2. Resolve academic year (§5)
  3. target_debt = calculateAnnualStudentDebt(config, tuition_share_percent)
  4. paid_total  = SUM(payment_history.amount WHERE status IN ('APPROVED','SUCCESS'))
  5. needs_repair = (
       current_balance > SUSPICIOUS_BALANCE_ETB (5,000,000)
       OR initial_amount > SUSPICIOUS_BALANCE_ETB
       OR current_balance > target_debt × 1.25 + 500
       OR initial_amount  > target_debt × 1.25 + 500
     )
  6. if needs_repair:
       new_initial  = target_debt
       new_balance  = max(0, target_debt - paid_total)
       UPDATE debt_records SET initial_amount = new_initial,
                               current_balance = new_balance
```

### Trigger Conditions

A balance is considered suspicious if it exceeds 5,000,000 ETB or is more than 25% above the computed target plus a 500 ETB tolerance buffer.

---

## 4. Department Cost Configuration Resolution

**File:** `backend/api/utils/costSharingConfig.js` → `fetchDepartmentCostConfig()` and `resolveDepartmentCostConfig()`

Resolves the cost configuration for a student's department using a priority chain.

### Resolution Chain (in order)

```
1. semester_amounts WHERE academic_year = year
                      AND campus = campus
                      AND program_type = department     ← exact match
2. semester_amounts WHERE academic_year = year
                      AND program_type = department     ← campus-agnostic fallback
3. cost_shares      WHERE academic_year = year
                      AND campus = campus
                      AND program = department          ← legacy table exact
4. cost_shares      WHERE academic_year = year
                      AND program = department          ← legacy campus-agnostic
5. semester_amounts (latest by effective_from, no year filter)  ← latest template
6. cost_shares      (latest by academic_year, no year filter)   ← latest legacy
7. null → error: "No cost-sharing configuration for department X"
```

### Key Normalization

All comparisons are case-insensitive and whitespace-trimmed:

```javascript
normalizeDepartmentKey(value) = value.trim().toLowerCase()
normalizeCampus(value)        = value.trim() || 'Main Campus'
```

---

## 5. Academic Year Resolution

**File:** `backend/api/utils/costSharingConfig.js` → `resolveAcademicYearForStudent()`

```
1. Use contract.academic_year if non-empty
2. Else query debt_records.academic_year (latest non-null row)
3. Else use current calendar year: "${year}/${year+1}"
```

---

## 6. Payment Model Logic

**File:** `backend/api/routes/adminRoutes.js`, `backend/api/controllers/dbController.js`

Three payment models affect how the displayed balance is computed:

| Model | Balance Displayed | Cleared When |
|-------|-------------------|--------------|
| `post_graduation` | `debt_records.current_balance` | balance ≤ 0 |
| `pre_payment` | `pre_payment_amount` if not cleared, else 0 | `pre_payment_clearance = true` |
| `hybrid` | `current_balance` + `pre_payment_amount` counted as paid | balance ≤ 0 |

### Normalization

```javascript
normalizePaymentModel(value):
  normalized = value.trim().toLowerCase().replace(/[-\s]+/g, '_')
  if 'pre_payment'  → 'pre_payment'
  if 'hybrid'       → 'hybrid'
  else              → 'post_graduation'
```

---

## 7. Role Normalization

**File:** `backend/api/utils/roles.js` → `normalizeRole()`

Converts any raw role string from the database into one of five canonical strings.

```
Input → Uppercase + trim + collapse spaces to _

'ADMIN' | 'ADMINISTRATOR' | 'SUPER_ADMIN'          → 'admin'
'FINANCE' | 'FINANCE_OFFICER' | 'FINANCE_MANAGER'  → 'finance'
'REGISTRAR' | 'REGISTRY'                           → 'registrar'
'DEPARTMENT_HEAD' | 'DEPT_HEAD' | 'DEPARTMENT_CHAIR' → 'department_head'
anything else                                       → 'student'
```

---

## 8. Money Arithmetic & Validation

**File:** `backend/api/utils/money.js`

### `parseMoney(value)`
Strips commas, converts to `Number`. Returns `null` for non-finite values.

### `clampMoney(value, { min=0, max=99,999,999.99 })`
Clamps to `[min, max]`. Returns `min` if parse fails.

### `roundMoney(value)`
`clampMoney(value).toFixed(2)` cast to `Number`. All monetary values in the system pass through this before storage.

### `validateMoneyInput(value, options)`
Used at API boundaries:
```
1. Parse value
2. Reject null (not a number)
3. Reject ≤ 0 unless allowZero=true
4. Reject < 0 if allowZero=true
5. Reject > max
6. Return { ok: true, value: roundMoney(parsed) }
```

### `computeTotalPaid(initialAmount, currentBalance)`
```
paid = initial - balance
if paid < 0 or paid > MAX_MONEY_ETB or not finite:
  return max(0, min(initial, MAX_MONEY_ETB))
return roundMoney(paid)
```

---

## 9. Cost Field Clamping (Corruption Guard)

**File:** `backend/api/utils/costSharingConfig.js` → `clampCostField()`

Handles a common data entry error where amounts are entered in cents instead of birr (e.g., `2300000` instead of `23000`).

```
n = Number(value)
if not finite or n < 0: return 0
if n > max:
  if n > max × 50 AND n % 100 == 0:
    n = n / 100          ← auto-correct cents-as-birr
  n = min(n, max)        ← hard cap
return n
```

---

## 10. Schema Cache (Query Deduplication)

**File:** `backend/api/utils/schemaCache.js`

Eliminates repeated `information_schema.columns` queries that were adding 5–15 ms per request.

### Algorithm

```
_cache: Map<tableName, Promise<Set<columnName>>>

getColumns(tableName, wantedColumns?):
  if tableName not in _cache:
    _cache[tableName] = pool.query(
      SELECT column_name FROM information_schema.columns
      WHERE table_schema='public' AND table_name=$1
    ).then(rows → new Set(column_names))
     .catch(err → _cache.delete(tableName); throw err)

  allColumns = await _cache[tableName]

  if wantedColumns:
    return intersection(allColumns, wantedColumns)
  return allColumns
```

**Key property:** Storing the `Promise` (not the resolved value) means concurrent requests that arrive before the first DB query completes all share the same Promise — only one DB round-trip fires regardless of concurrency.

---

## 11. Authentication Flow

**Files:** `backend/api/middleware/auth.js`, `frontend/mobile_app/lib/services/auth_service.dart`, `student-debt-admin/src/contexts/AuthContext.tsx`

### Backend (per-request)

```
1. Reject x-firebase-uid / x-user-email headers → 400
2. Extract Bearer token from Authorization header
3. firebaseAdmin.auth().verifyIdToken(token) → decoded JWT
4. resolveAppUserByIdentity(decoded.uid, decoded.email):
   SELECT FROM users WHERE firebase_uid=$1 OR LOWER(email)=LOWER($2)
5. Attach req.auth = { uid, email, name }
       req.user = { user_id, email, role (normalized), department, full_name }
6. next()
```

### Frontend (admin dashboard)

```
1. onAuthStateChanged fires
2. getIdToken(force=false on attempt 1, force=true on retry)
3. setAuthToken(idToken) → localStorage + axios default header
4. GET /api/user/me → UserProfile
5. setProfileReady(true) → routes render
6. On failure after 2 retries: signOut + resetProfileState
```

### Mobile (Flutter)

```
1. signInWithEmailAndPassword(email, password)
2. user.getIdToken() → Bearer token
3. POST /api/user/fcm-token with { fcmToken } (best-effort, non-blocking)
4. Navigate to HomeScreen
```

---

## 12. Secure Password Generation

**File:** `backend/api/utils/securePassword.js`

Used when admin creates a student account in Firebase.

```
password = crypto.randomBytes(32).toString('base64url').slice(0, 32)
```

`base64url` encoding uses characters `[A-Za-z0-9_-]`, producing a 32-character URL-safe string with ~190 bits of entropy. The password is never stored — only used to satisfy Firebase's minimum password requirement. A password reset link is immediately generated and returned to the admin.

---

## 13. Firebase Sync Secret Comparison

**File:** `backend/api/routes/authRoutes.js` → `syncSecretMatches()`

Uses constant-time comparison to prevent timing attacks on the sync secret.

```
providedBuf = Buffer.from(provided)
expectedBuf = Buffer.from(expected)
if providedBuf.length !== expectedBuf.length: return false
return crypto.timingSafeEqual(providedBuf, expectedBuf)
```

In production, `SYNC_SECRET` must be set as an environment variable. The server throws at startup if it is missing.

---

## 14. Rate Limiting

**File:** `backend/api/middleware/rateLimit.js`

Three tiers using `express-rate-limit`:

| Limiter | Window | Max Requests | Applied To |
|---------|--------|-------------|------------|
| `globalLimiter` | 60 s | 300 | All `/api/` routes |
| `authLimiter` | 15 min | 20 | `/api/auth/` routes |
| `reportLimiter` | 60 s | 30 | Expensive endpoints (analytics, ERCA export, reconcile) |

All limiters use `standardHeaders: true` (RateLimit-* headers) and return `{ error: 'Too many requests', retryAfter }` on 429.

---

## 15. Payment Approval (Optimistic Locking)

**File:** `backend/api/routes/adminRoutes.js` → `POST /api/admin/payments/:id/approve`

Prevents double-approval of the same payment using `SELECT ... FOR UPDATE` inside a transaction.

```
BEGIN
  SELECT payment_id, debt_id, amount, status
  FROM payment_history
  WHERE payment_id = $1
  FOR UPDATE                          ← row-level lock

  if status IN ('SUCCESS','APPROVED'):
    COMMIT; return { idempotent: true }

  if status != 'PENDING':
    ROLLBACK; return 400

  UPDATE payment_history SET status='SUCCESS' WHERE payment_id=$1
    AND UPPER(status)='PENDING'       ← double-check guard

  if rowsAffected == 0:
    ROLLBACK; return 409 "Payment is no longer pending"

  SELECT current_balance FROM debt_records WHERE debt_id=$1 FOR UPDATE
  new_balance = max(0, current_balance - payment.amount)
  UPDATE debt_records SET current_balance = new_balance

COMMIT
invalidatePaymentCaches()
```

The same `FOR UPDATE` pattern is used in `verificationController.js` and `chapaController.js`.

---

## 16. Chapa Webhook Signature Verification

**File:** `backend/api/controllers/chapaController.js` → `verifyChapaWebhookSignature()`

```
secret = CHAPA_WEBHOOK_SECRET || CHAPA_SECRET_KEY
signature = req.headers['x-chapa-signature']
payload = JSON.stringify(req.body)
expected = HMAC-SHA256(payload, secret).hexdigest()

received = Buffer.from(signature, 'utf8')
computed = Buffer.from(expected, 'utf8')
if received.length != computed.length: return false
return crypto.timingSafeEqual(received, computed)
```

Timing-safe comparison prevents length-based oracle attacks.

---

## 17. Number-to-Words Conversion (ETB)

**File:** `student-debt-admin/src/utils/numberToWords.ts` → `amountToWords()`

Converts an ETB amount to English words for the cost-sharing statement PDF.

### Algorithm

```
integerToWords(n):
  split n into 3-digit chunks from right
  for each chunk (ones, thousands, millions, billions):
    convertHundreds(chunk) + scale label
  join with spaces

convertHundreds(n):
  if n >= 100: ones[n/100] + " Hundred"
  if n >= 20:  tens[n/10] + (n%10 > 0 ? "-" + ones[n%10] : "")
  else:        ones[n]

amountToWords(amount):
  whole = floor(amount)
  cents = round((amount - whole) × 100)
  result = integerToWords(whole) + " Birr"
  if cents > 0: result += " and " + integerToWords(cents) + " Cents"
```

**Example:** `12345.67` → `"Twelve Thousand Three Hundred Forty-Five Birr and Sixty-Seven Cents"`

---

## 18. Cost-Sharing Statement PDF Generation

### Admin Dashboard (pdfmake)

**File:** `student-debt-admin/src/utils/costSharingStatement.ts`

Generates the official "Beneficiary Cost Sharing Information" form (A4).

```
1. Build historicalMap: EC_year → { amount_in_birr, receipt_no }
2. totalPaid = sum(historical_payments.amount_in_birr)
3. For each EC year 2011–2018:
     row = historicalMap.get(year) || blank line
4. Append total row with amountToWords(totalPaid)
5. Render pdfmake document with:
   - Bilingual header (Amharic + English)
   - Fields 1–10 auto-filled from student record
   - Payment table (EC years × amount)
   - Signature lines
```

### Mobile App (Flutter pdf package)

**File:** `frontend/mobile_app/lib/utils/cost_statement_pdf.dart`

Generates a simpler A4 statement for the student's own records.

```
1. Header: "HAWASSA UNIVERSITY / Cost-Sharing Statement"
2. Student info box: name, program, campus
3. Cost breakdown table:
   - Full Tuition Cost
   - Student Share (tuition × share%)
   - Boarding (full)
   - Food Monthly
   - Food Annual (monthly × 10)
   - TOTAL DEBT (bold)
4. Footer: "Issued by Hawassa University Cost-Sharing Office"
```

---

## 19. Audit Log Write

**File:** `backend/api/utils/auditLog.js` → `auditLog()`

All sensitive mutations (payment approve/reject, student create, password change, sync) write to `public.audit_logs`.

```
ensureAuditLogsTable()   ← CREATE TABLE IF NOT EXISTS (once per process)

INSERT INTO audit_logs (
  actor_user_id,   ← req.user.user_id
  actor_email,     ← req.user.email
  ip,              ← req.ip (INET type)
  user_agent,      ← req.get('user-agent')
  action,          ← e.g. 'payment.approve'
  entity_type,     ← e.g. 'payment'
  entity_id,       ← e.g. '42'
  old_value,       ← JSONB snapshot before change
  new_value,       ← JSONB snapshot after change
  metadata         ← JSONB extra context
)
```

Errors are swallowed with `console.error` — audit failures never block the main operation.

---

## 20. In-Memory / Redis Cache

**File:** `backend/api/utils/cache.js`

Two-tier cache: Redis when `REDIS_URL` is set, in-memory `Map` otherwise.

### `cacheGet(key)`

```
redis available:
  value = redis.get(key)
  return value ? JSON.parse(value) : null

in-memory:
  entry = map.get(key)
  if not entry: return null
  if entry.expiresAt <= Date.now(): map.delete(key); return null
  return entry.value
```

### `cacheSet(key, value, ttlSeconds)`

```
redis: redis.setEx(key, ttlSeconds, JSON.stringify(value))
in-memory: map.set(key, { value, expiresAt: now + ttl×1000 })
```

### Cached Keys

| Key | TTL | Invalidated By |
|-----|-----|----------------|
| `analytics:debt-overview` | 60 s | Payment approve/reject, reconcile |
| `semester_amounts:all` | 120 s | Semester amount create/update/delete |
| `fayda:config:meta` | — | Fayda config update |

---

## 21. Notification Delivery

**File:** `backend/api/utils/notifications.js` → `sendPaymentNotification()`

```
1. ensureUsersFcmTokenColumn()   ← ALTER TABLE ADD COLUMN IF NOT EXISTS
2. ensureNotificationsTable()    ← CREATE TABLE IF NOT EXISTS app_notifications
3. getRecipientFromDatabase(userId):
   SELECT firebase_uid, fcm_token FROM users WHERE user_id=$1
   if firebase_uid starts with 'local-':
     try firebaseAdmin.auth().getUserByEmail(email)
     UPDATE users SET firebase_uid = real_uid
4. storeNotification(firebase_uid, title, body, data)
   INSERT INTO app_notifications ...
5. if fcm_token exists:
   admin.messaging().send({
     notification: { title, body },
     data: { ...data, click_action: 'FLUTTER_NOTIFICATION_CLICK' },
     token: fcm_token
   })
```

Notification errors are caught and logged — they never fail the parent operation.

---

## 22. Supabase View Detection (Write-Target Resolution)

**File:** `backend/api/routes/semesterAmountsRoutes.js`, `backend/api/routes/adminRoutes.js`

Supabase wraps application tables as views (e.g., `students` → `_students_data`). INSERTs into views fail with `42809`. The system detects this at startup and routes writes to the raw backing table.

```
resolveWriteTable(logicalName):
  SELECT relkind FROM pg_class
  JOIN pg_namespace ON ...
  WHERE nspname='public' AND relname=logicalName

  relkind = 'v' → use rawMap[logicalName]  (e.g., '_students_data')
  relkind = 'r' → use logicalName          (ordinary table)
```

The result is cached in a module-level variable — one DB query per process lifetime.

---

## 23. Credit-Load Tuition Share Adjustment

**File:** `backend/api/routes/registrarRoutes.js` (student import)

When importing students via Excel, the tuition share percentage is automatically computed from the student's registered credit load:

```
credits >= 15 → tuition_share_percent = 15.00%   (full load)
credits >= 12 → tuition_share_percent = 11.25%   (75% of full)
credits >= 8  → tuition_share_percent = 7.50%    (50% of full)
credits >= 1  → tuition_share_percent = 3.75%    (25% of full)
credits == 0  → tuition_share_percent = 0.00%
```

This implements the proportional cost-sharing rule where students taking fewer credits pay a proportionally smaller share.

---

## 24. Withdrawal Workflow State Machine

**Files:** `backend/api/routes/studentRoutes.js`, `backend/api/routes/departmentRoutes.js`, `backend/api/routes/registrarRoutes.js`

A student withdrawal passes through four sequential approval stages:

```
ACTIVE
  │
  ▼ student requests withdrawal
WITHDRAWAL_REQUESTED
  │
  ▼ department_head approves
ACADEMIC_APPROVED  (department_withdrawal_approved = true)
  │
  ▼ finance confirms full payment / settlement
FINANCE_APPROVED   (finance_withdrawal_approved = true)
  │
  ▼ registrar processes clearance
CLEARED            (clearance_status = 'CLEARED')
```

Each transition is guarded:
- Student can only request if `enrollment_status = 'ACTIVE'`
- Department head can only approve if withdrawal was requested
- Finance can only approve if department approved AND settlement amount is confirmed
- Registrar can only clear if finance approved AND `current_balance = 0`

---

## 25. Clearance Validation

**File:** `backend/api/routes/registrarRoutes.js` → `validateClearanceAllowed()`

```
student = SELECT enrollment_status, department_withdrawal_approved,
                 withdrawal_status, finance_withdrawal_approved
          FROM students WHERE student_id=$1

if enrollment_status == 'ACTIVE':
  return { allowed: false, message: 'Active students cannot be cleared' }

debt = SELECT current_balance, is_final_settlement
       FROM debt_records WHERE student_id=$1

if enrollment_status == 'WITHDRAWN':
  if NOT dept_approved:
    return { allowed: false, message: 'Department Head must approve first' }
  if NOT finance_approved:
    return { allowed: false, message: 'Finance must approve after confirming payment' }
  if NOT is_final_settlement:
    auto-run calculateFinalWithdrawalSettlement(studentId)
    re-read balance
    if balance > 0:
      return { allowed: false, message: 'Must settle final balance first' }
  elif balance > 0:
    return { allowed: false, message: 'Must settle final balance' }

if enrollment_status == 'GRADUATED' AND balance > 0:
  return { allowed: false, message: 'Zero balance required for graduation clearance' }

return { allowed: true }
```

---

## Summary Table

| # | Algorithm | Location | Complexity |
|---|-----------|----------|------------|
| 1 | Annual debt calculation | `costSharingConfig.js` | O(1) |
| 2 | Prorated withdrawal settlement | `costSharingConfig.js`, `registrarRoutes.js` | O(1) |
| 3 | Batch debt reconciliation | `costSharingConfig.js` | O(n students) |
| 4 | Cost config resolution | `costSharingConfig.js` | O(log n) DB |
| 5 | Academic year resolution | `costSharingConfig.js` | O(1) DB |
| 6 | Payment model logic | `dbController.js` | O(1) |
| 7 | Role normalization | `roles.js` | O(1) |
| 8 | Money arithmetic | `money.js` | O(1) |
| 9 | Cost field clamping | `costSharingConfig.js` | O(1) |
| 10 | Schema cache | `schemaCache.js` | O(1) amortized |
| 11 | Authentication | `auth.js`, `AuthContext.tsx` | O(1) DB |
| 12 | Secure password generation | `securePassword.js` | O(1) |
| 13 | Timing-safe secret compare | `authRoutes.js` | O(n) constant-time |
| 14 | Rate limiting | `rateLimit.js` | O(1) per request |
| 15 | Payment approval locking | `adminRoutes.js` | O(1) DB + lock |
| 16 | Chapa HMAC verification | `chapaController.js` | O(n) constant-time |
| 17 | Number to words | `numberToWords.ts` | O(log n) |
| 18 | PDF generation | `costSharingStatement.ts`, `cost_statement_pdf.dart` | O(n payments) |
| 19 | Audit log write | `auditLog.js` | O(1) DB |
| 20 | Two-tier cache | `cache.js` | O(1) |
| 21 | FCM notification delivery | `notifications.js` | O(1) |
| 22 | Supabase view detection | `semesterAmountsRoutes.js` | O(1) amortized |
| 23 | Credit-load share adjustment | `registrarRoutes.js` | O(1) |
| 24 | Withdrawal state machine | multiple routes | O(1) per transition |
| 25 | Clearance validation | `registrarRoutes.js` | O(1) DB |
