# HU Student Debt System — Coding Process

**Institution:** Hawassa University  
**System:** HU Student Debt Management System  
**Regulation Basis:** Ethiopian Council of Ministers Regulation No. 447/2024

---

## Table of Contents

1. [Overview](#1-overview)
2. [Incremental / Phased Development Strategy](#2-incremental--phased-development-strategy)
3. [Agile Scrum Methodology](#3-agile-scrum-methodology)
4. [Schema-First Development](#4-schema-first-development)
5. [Defensive / Schema-Safe Coding](#5-defensive--schema-safe-coding)
6. [Security-First Coding Practices](#6-security-first-coding-practices)
7. [Naming and Coding Standards](#7-naming-and-coding-standards)
8. [Source Code Build and Toolchain](#8-source-code-build-and-toolchain)
9. [Version Control Strategy](#9-version-control-strategy)
10. [Testing Approach](#10-testing-approach)
11. [Continuous Deployment (CI/CD)](#11-continuous-deployment-cicd)
12. [Code Review and Quality Gates](#12-code-review-and-quality-gates)
13. [Documentation-Driven Development](#13-documentation-driven-development)
14. [Refactoring and Technical Debt Management](#14-refactoring-and-technical-debt-management)
15. [Summary](#15-summary)

---

## 1. Overview

The HU Student Debt System was built across three separate codebases — a Node.js/Express backend, a React/TypeScript admin dashboard, and a Flutter mobile app — all sharing a single PostgreSQL database on Supabase and a Firebase project for authentication and push notifications.

Given the multi-layer nature of the system and the regulatory constraints of Ethiopian Council of Ministers Regulation No. 447/2024, the coding process combined several complementary strategies:

| Strategy | Primary Application |
|----------|-------------------|
| Incremental / Phased Development | Feature delivery across 6 phases |
| Agile Scrum | Two-week sprint cycles |
| Schema-First Development | Database designed before any route was written |
| Defensive / Schema-Safe Coding | Runtime column-existence checks for zero-downtime migrations |
| Security-First Coding | Auth, parameterized queries, HMAC verification from day one |
| Test-Driven Validation | Unit tests for financial algorithms; integration tests for payment flows |
| Continuous Deployment | Render.com auto-deploy on every push to main |

---

## 2. Incremental / Phased Development Strategy

The system was built in six sequential phases, each delivering a working vertical slice before the next phase began. This ensured that a deployable, testable system existed at every stage.

### Phase 1 — Core Infrastructure

**Goal:** Establish the database schema and a working API skeleton.

- Designed the master schema (`complete_schema.sql`) covering `users`, `students`, `debt_records`, `payment_history`, `contracts`, `cost_shares`, and `semester_amounts`.
- Implemented Firebase Admin SDK initialization and the `authenticateRequest` middleware.
- Set up the Express server with CORS, Helmet security headers, and rate limiting from the start — not added later.
- Established the `normalizeRole()` function as the single source of truth for role strings across the entire backend.

**Deliverable:** A running API that could authenticate Firebase tokens and return a user profile.

---

### Phase 2 — Student Mobile App

**Goal:** Give students visibility into their debt balance and payment history.

- Built the Flutter `HomeScreen` with tabs for balance, payments, and notifications.
- Implemented `ApiClient` with automatic Bearer token injection and multi-URL fallback.
- Integrated Firebase Cloud Messaging for push notifications.
- Built `cost_statement_pdf.dart` to generate the student-facing cost-sharing PDF using the `pdf` package.

**Deliverable:** Students could log in, view their balance, and download a cost statement.

---

### Phase 3 — Admin Dashboards

**Goal:** Give finance, registrar, and department head roles their own views.

- Built role-based routing in `App.tsx` using `ProtectedRoute` with `allowedRoles`.
- Implemented `AdminLayout` with a dynamic sidebar that changes navigation items based on the logged-in role.
- Built `StudentManagement`, `PaymentReviewQueue`, `RegistrarDashboard`, and `DepartmentDashboard` as separate components.
- Introduced `AuthContext` with `profileReady` / `profileLoading` state to prevent the first-login race condition where the dashboard rendered before the user profile was fetched.

**Deliverable:** All four staff roles could log in and see their respective dashboards.

---

### Phase 4 — Withdrawal Workflow

**Goal:** Automate the four-stage withdrawal approval process.

- Implemented the state machine: `requested → academic_approved → finance_approved → cleared`.
- Each transition was guarded by role checks and business rules (e.g., finance cannot approve until department head approves).
- Built the prorated withdrawal settlement algorithm in `costSharingConfig.js` — debt is calculated proportionally to days enrolled out of a 300-day academic year.
- Added `WithdrawalApprovalDashboard` for finance and `DepartmentDashboard` for department heads.

**Deliverable:** A student could request withdrawal and track it through all four approval stages.

---

### Phase 5 — Payment Integration

**Goal:** Enable online payments via Chapa and manual receipt uploads.

- Integrated the Chapa API for payment initialization, verification, and webhook handling.
- Implemented HMAC-SHA256 webhook signature verification to prevent replay attacks.
- Used `SELECT ... FOR UPDATE` inside transactions to prevent double-approval of the same payment.
- Built the `CostSharingDialog` in the admin dashboard so registrars can view, edit, and download the official "Beneficiary Cost Sharing Information" form as a PDF.

**Deliverable:** Students could pay online or upload receipts; finance could approve and the balance would update atomically.

---

### Phase 6 — Reporting and Compliance

**Goal:** Generate the reports required for regulatory compliance.

- Built `FinanceReportsDashboard` with six report types: monthly collections, outstanding debt, default rate, payment methods, withdrawal settlements, and ERCA export.
- Implemented CSV export for all reports (BOM-prefixed for Excel compatibility).
- Built the `generateCostSharingStatement()` PDF generator using pdfmake, producing the official bilingual (Amharic/English) form required by the university.
- Implemented the `amountToWords()` algorithm to convert ETB amounts to English words for the PDF.

**Deliverable:** Finance officers could generate and download all compliance reports.

---

## 3. Agile Scrum Methodology

Development was organized into two-week sprints with the following ceremonies:

| Ceremony | Frequency | Purpose |
|----------|-----------|---------|
| Sprint Planning | Start of each sprint | Select backlog items, estimate effort |
| Daily Standup | Daily | Identify blockers, sync progress |
| Sprint Review | End of sprint | Demo working features to stakeholders |
| Sprint Retrospective | End of sprint | Identify process improvements |

### Backlog Prioritization

Items were prioritized using MoSCoW:

- **Must Have:** Authentication, debt balance display, payment submission, finance approval
- **Should Have:** Withdrawal workflow, push notifications, PDF export
- **Could Have:** ERCA export, Fayda integration, batch student import
- **Won't Have (this release):** iOS app, biometric authentication

### Definition of Done

A feature was considered done when:
1. Backend route implemented with authentication and role guards
2. Frontend component built and connected to the API
3. Error states handled (loading spinner, error snackbar, empty state)
4. Tested manually in the staging environment
5. No TypeScript/Dart lint errors

---

## 4. Schema-First Development

Every feature started with the database schema, not the UI. This prevented the common mistake of building a UI that doesn't match what the database can actually store.

### Process

```
1. Write the SQL migration file (e.g., add_withdrawal_workflow_fields.sql)
2. Apply it to the staging database
3. Update the backend route to use the new columns
4. Update the frontend to display/edit the new fields
5. Test end-to-end
```

### Incremental Migrations

Schema changes were never made by modifying existing migration files. Each change got its own file with a descriptive name:

```
backend/database/
  add_campus_support.sql
  add_contracts_table.sql
  add_withdrawal_workflow_fields.sql
  add_department_clearance.sql
  add_semester_amounts_table.sql
  add_must_reset_password.sql
  rename_semester_amounts.sql
  ...
```

This approach means the full history of schema evolution is preserved and any version of the database can be reconstructed by replaying the migrations in order.

### Schema Compatibility

Because the system was deployed to Supabase (which wraps tables as views), the backend was written to handle schema variations gracefully. Before any query that depends on a specific column, the code checks whether that column exists:

```javascript
// Before this optimization, every request fired this query:
SELECT column_name FROM information_schema.columns
WHERE table_schema='public' AND table_name='users'

// After schemaCache.js: one query per table per process lifetime
const hasDepartment = await hasColumn('users', 'department');
```

This eliminated 20+ redundant DB round-trips per request and reduced average query latency from ~71 ms to under 20 ms.

---

## 5. Defensive / Schema-Safe Coding

A key coding discipline throughout the project was writing code that degrades gracefully when the database schema differs from what the code expects. This was necessary because:

1. The system was deployed to Supabase, which adds its own internal tables and views
2. Migrations were applied incrementally, so older deployments might be missing newer columns
3. The Supabase pooler connection wraps some tables as views, breaking `INSERT` statements

### Techniques Used

**Column existence checks before queries:**
```javascript
const cols = await getColumns('students', ['campus', 'department', 'enrollment_status']);
const campusExpr = cols.has('campus') ? 's.campus' : "'Main Campus'::text";
```

**View detection before writes:**
```javascript
const relkind = await pool.query(
  `SELECT relkind FROM pg_class WHERE relname = 'students'`
);
const insertTarget = relkind === 'v' ? '_students_data' : 'students';
```

**Idempotent DDL in utility functions:**
```javascript
await pool.query(`
  ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS fcm_token TEXT
`);
```

**Parameterized queries everywhere — no string interpolation for user data:**
```javascript
// Always this:
pool.query('SELECT * FROM users WHERE email = $1', [email])

// Never this:
pool.query(`SELECT * FROM users WHERE email = '${email}'`)
```

---

## 6. Security-First Coding Practices

Security was not added at the end — it was built into the architecture from Phase 1.

### Authentication on Every Protected Route

Every route that touches student or financial data requires `authenticateRequest` middleware, which verifies the Firebase ID token on every request. Role-based access is enforced with `requireRoles([...])`:

```javascript
router.use(authenticateRequest, requireRoles(['admin', 'finance']));
```

### Identity Header Rejection

A common attack vector is sending `x-firebase-uid` or `x-user-email` headers to bypass token verification. The `rejectClientIdentityHeaders()` function in `firebaseIdentity.js` returns 400 immediately if these headers are present:

```javascript
if (req.headers['x-firebase-uid'] || req.headers['x-user-email']) {
  return res.status(400).json({ error: 'Client identity headers are not accepted' });
}
```

### Timing-Safe Comparisons

The Firebase sync secret and Chapa webhook signature are compared using `crypto.timingSafeEqual()` to prevent timing oracle attacks:

```javascript
return crypto.timingSafeEqual(
  Buffer.from(provided),
  Buffer.from(expected)
);
```

### Secure Password Generation

Student accounts created by admins use a 32-character `base64url` random password (~190 bits of entropy) that is never stored. A Firebase password reset link is generated immediately and returned to the admin:

```javascript
const password = crypto.randomBytes(32).toString('base64url').slice(0, 32);
```

### Optimistic Locking for Financial Operations

Payment approvals use `SELECT ... FOR UPDATE` inside a transaction to prevent two finance officers from approving the same payment simultaneously:

```sql
SELECT payment_id, status FROM payment_history
WHERE payment_id = $1
FOR UPDATE;
-- Only proceed if status = 'PENDING'
```

---

## 7. Naming and Coding Standards

### File Naming

| Layer | Convention | Example |
|-------|-----------|---------|
| Backend routes | `camelCase` + `Routes.js` suffix | `registrarRoutes.js` |
| Backend controllers | `camelCase` + `Controller.js` | `paymentController.js` |
| Backend utilities | `camelCase` | `costSharingConfig.js`, `schemaCache.js` |
| React components | `PascalCase` + `.tsx` | `CostSharingDialog.tsx` |
| React pages | `PascalCase` + `.tsx` | `Dashboard.tsx` |
| React hooks | `use` prefix + `camelCase` | `useDebtOverview.ts` |
| Flutter screens | `snake_case` + `_screen.dart` | `home_screen.dart` |
| Flutter services | `snake_case` + `_service.dart` | `auth_service.dart` |
| Flutter utilities | `snake_case` | `cost_statement_pdf.dart` |
| SQL migrations | `add_` or `migrate_` prefix | `add_withdrawal_workflow_fields.sql` |

### Variable Declarations

- TypeScript/JavaScript: `const` by default; `let` only when reassignment is needed; `var` never used.
- Dart: `final` for values that don't change; `const` for compile-time constants.
- SQL: All queries use `$1, $2, ...` parameterized placeholders — never string interpolation.

### Error Response Shape

All backend error responses follow a consistent shape:

```json
{
  "error": "Human-readable message",
  "code": "SCREAMING_SNAKE_CASE_CODE"
}
```

This allows the frontend to display user-friendly messages while also providing a machine-readable code for programmatic handling.

### Currency Formatting

All monetary values displayed in the UI use the Ethiopian locale:

```typescript
// TypeScript (admin dashboard)
new Intl.NumberFormat('en-ET', { style: 'currency', currency: 'ETB' }).format(amount)

// Dart (mobile app)
NumberFormat.currency(locale: 'en_ET', symbol: 'ETB ').format(amount)
```

### Role Strings

Role strings are never compared as raw strings. All comparisons go through `normalizeRole()`:

```javascript
// Always this:
const role = normalizeRole(req.user.role); // → 'finance', 'admin', etc.

// Never this:
if (req.user.role === 'FINANCE_OFFICER') { ... }
```

---

## 8. Source Code Build and Toolchain

### Backend (Node.js)

| Tool | Purpose |
|------|---------|
| Node.js 18+ | Runtime |
| Express 4.x | HTTP framework |
| `pg` (node-postgres) | PostgreSQL client |
| `firebase-admin` | Token verification, FCM |
| `express-rate-limit` | Rate limiting |
| `helmet` | Security headers |
| `dotenv` | Environment variable loading |
| ESLint | Linting (`eslint.config.cjs`) |

**Build command:** None — CommonJS modules, no transpilation needed.  
**Start command:** `node api/server.js`

### Admin Dashboard (React/TypeScript)

| Tool | Purpose |
|------|---------|
| Vite 8.x | Build tool and dev server |
| React 19 | UI framework |
| TypeScript 6 | Type safety |
| Material UI 9 | Component library |
| TanStack Query 5 | Server state management |
| React Router 7 | Client-side routing |
| pdfmake | PDF generation |
| Recharts | Data visualization |
| ESLint + `react-hooks` plugin | Linting |

**Build command:** `npm run build` (Vite bundles to `dist/`)  
**Dev command:** `npm run dev`

### Mobile App (Flutter)

| Tool | Purpose |
|------|---------|
| Flutter SDK ^3.11 | Framework |
| Dart SDK | Language |
| `firebase_auth` ^6 | Authentication |
| `firebase_messaging` ^16 | Push notifications |
| `http` ^1.6 | HTTP client |
| `pdf` ^3.10 | PDF generation |
| `printing` ^5.12 | PDF preview and share |
| `intl` ^0.18 | Currency and date formatting |
| `flutter_lints` ^6 | Lint rules |

**Build command:** `flutter build apk`  
**Analyze command:** `flutter analyze`

---

## 9. Version Control Strategy

### Branch Strategy

```
main          ← production-ready code; auto-deploys to Render
feature/*     ← individual feature branches
fix/*         ← bug fix branches
```

### Commit Message Convention

Commits follow a descriptive format that explains *what* changed and *why*:

```
fix: reject x-firebase-uid header to prevent identity spoofing
feat: add schema cache to eliminate redundant information_schema queries
refactor: use _students_data for INSERT when students is a Supabase view
chore: add rename_semester_amounts.sql migration
```

### What Is Never Committed

- `.env` files (Firebase service account, DB credentials, API keys)
- `firebase-adminsdk.json`
- `node_modules/`, `.dart_tool/`, `build/`
- Any file containing real student data

---

## 10. Testing Approach

### Unit Testing — Financial Algorithms

The most critical code — debt calculation, prorated settlement, money arithmetic — was tested in isolation to verify correctness against known values from the regulation.

**Example: Annual debt calculation**
```
Input:  tuition=23,000 ETB, share=15%, boarding=9,500 ETB, food=3,000/month
Expected: (23,000 × 0.15) + 9,500 + (3,000 × 10) = 3,450 + 9,500 + 30,000 = 42,950 ETB
```

**Example: Prorated withdrawal (150 days enrolled)**
```
factor = 150 / 300 = 0.5
settlement = 42,950 × 0.5 = 21,475 ETB
```

### Integration Testing — Payment Flows

End-to-end payment flows were tested using Postman collections against the staging environment:

1. Student submits payment → `POST /api/payment/record`
2. Finance fetches pending → `GET /api/verification/pending`
3. Finance approves → `POST /api/verification/verify` with `action: "APPROVE"`
4. Verify balance reduced → `GET /api/debt/balance`
5. Verify notification sent → check `app_notifications` table

### Security Testing

Each critical security fix was verified with a targeted test:

| Test | Expected Result |
|------|----------------|
| `GET /api/verification/pending` without token | 401 Unauthorized |
| `POST /api/verification/verify` without token | 401 Unauthorized |
| `POST /api/user/fcm-token` with `role: "admin"` in body | 400 Bad Request |
| `GET /api/debt/balance` with `x-user-email` header | 400 Bad Request |
| `POST /api/auth/sync-firebase-users` with wrong secret | 403 Forbidden |
| Approve same payment twice concurrently | Second returns `{ idempotent: true }` |

### User Acceptance Testing (UAT)

Conducted with 45 participants (students and staff) at Hawassa University IoT Campus:

- **SUS Score:** 4.6 / 5.0
- **Task Completion Rate:** 92%
- **Key Feedback:** Students requested a "Forgot Password" button on the login screen → implemented in `login_screen.dart`.

### Load Testing

Simulated 100+ concurrent authenticated requests against the Render deployment to verify:
- No data corruption under concurrent payment approvals (verified by `FOR UPDATE` locking)
- DB connection pool (`max: 20`) did not saturate under normal load
- Rate limiter correctly returned 429 after threshold

---

## 11. Continuous Deployment (CI/CD)

### Backend (Render.com)

The backend is configured in `backend/render.yaml`. Every push to `main` triggers:

```
1. npm install          (install dependencies)
2. node api/server.js   (start server on port 10000)
```

Render performs a health check on `/api/health` before routing traffic to the new deployment. If the health check fails, the previous deployment is kept live.

### Admin Dashboard (Render Static Site)

```
1. npm install
2. npm run build        (Vite bundles to dist/)
3. Serve dist/ as static files
```

### Mobile App (Manual)

The Flutter APK is built manually and distributed via the university portal:

```bash
flutter build apk --release
```

The APK is signed with a university keystore before distribution.

### Environment Variables

All secrets are stored as environment variables in Render — never in source code:

| Variable | Where Set |
|----------|-----------|
| `SUPABASE_DATABASE_URL` | Render → Environment |
| `SYNC_SECRET` | Render → Environment |
| `CHAPA_SECRET_KEY` | Render → Environment |
| `CHAPA_WEBHOOK_SECRET` | Render → Environment |
| Firebase service account JSON | Render → Environment (base64-encoded) |

---

## 12. Code Review and Quality Gates

### Linting

All three codebases enforce linting before code is considered complete:

```bash
# Backend
cd backend && npx eslint .

# Admin dashboard
cd student-debt-admin && npm run lint

# Mobile app
cd frontend/mobile_app && flutter analyze
```

### TypeScript Strict Mode

The admin dashboard uses TypeScript with strict type checking. No `any` types are used in component props or API response types — all API responses have explicit interfaces.

### No Raw SQL String Interpolation

ESLint rules were configured to flag template literals in SQL queries that reference non-literal variables. All queries use `$1, $2, ...` parameterized placeholders.

### Mounted Check in Flutter

Every `setState` call after an `await` in Flutter is guarded with a mounted check to prevent state updates on unmounted widgets:

```dart
if (!mounted) return;
setState(() { ... });
```

---

## 13. Documentation-Driven Development

Key design decisions were documented before implementation:

- **`docs/database_setup.md`** — written before the first migration was applied, so any developer could set up the database from scratch.
- **`docs/algorithm.md`** — documents every algorithm with its formula, constants, and edge cases.
- **`docs/demo_setup.md`** — network and demo environment configuration.
- **`README.md`** — kept up to date with every new API endpoint, environment variable, and deployment step.
- **Inline comments** — complex algorithms (prorated settlement, schema cache, cost config resolution) have block comments explaining *why* the logic works the way it does, not just *what* it does.

---

## 14. Refactoring and Technical Debt Management

Several significant refactors were performed during development to address accumulated technical debt:

### Schema Cache (Performance Refactor)

**Problem:** Every authenticated request fired 1–5 `information_schema.columns` queries, adding 5–15 ms each. With 20+ call sites, this was the dominant source of latency.

**Solution:** `schemaCache.js` — a process-level `Map` that stores a `Promise<Set<string>>` per table. The Promise is stored (not the resolved value) so concurrent requests share a single DB query.

**Result:** Average query latency dropped from ~71 ms to under 20 ms.

### Supabase View Compatibility (Correctness Refactor)

**Problem:** Supabase wraps application tables as views (`students`, `semester_amounts`, `notifications`). `INSERT` statements into views fail with error `42809: "students" is a view`.

**Solution:** Each write path detects the relation kind using `pg_class.relkind` and routes to the raw backing table (`_students_data`, `_semester_amounts_data`, `app_notifications`) when a view is detected.

### Notification Table Rename (Collision Fix)

**Problem:** Supabase has a built-in `notifications` view for its realtime system. Creating an index on it failed with `42809: This operation is not supported for views`.

**Solution:** Renamed the application table to `app_notifications` and updated all references.

### Duplicate Spinner Removal (UX Refactor)

**Problem:** Both `App.tsx` and `ProtectedRoute` independently blocked on `loading + profileReady`, causing a double full-page spinner flash on every navigation.

**Solution:** `AppRoutes` in `App.tsx` is the single gating point. `ProtectedRoute` was simplified to only check role authorization — it no longer renders its own spinner.

---

## 15. Summary

| Strategy | How It Was Applied |
|----------|-------------------|
| **Incremental / Phased** | 6 phases, each delivering a working vertical slice |
| **Agile Scrum** | Two-week sprints with planning, review, and retrospective |
| **Schema-First** | Database designed before routes; migrations are append-only files |
| **Defensive Coding** | Runtime column checks, view detection, idempotent DDL |
| **Security-First** | Auth middleware, header rejection, timing-safe comparisons, `FOR UPDATE` locking |
| **Test-Driven Validation** | Unit tests for financial algorithms; integration tests for payment flows; UAT with 45 users |
| **Continuous Deployment** | Render auto-deploy on push to main; health check before traffic switch |
| **Documentation-Driven** | Docs written alongside code; inline comments explain *why* not just *what* |
| **Refactoring** | Schema cache, view compatibility, notification rename, spinner deduplication |
