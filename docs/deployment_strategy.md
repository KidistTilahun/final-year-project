# HU Student Debt Management System
## Chapter Five: System Deployment Strategy

**Institution:** Hawassa University
**Production URL:** https://final-year-project-r2h8.onrender.com
**Admin Dashboard:** https://student-debt-admin.onrender.com

---

## Table of Contents

1. [5.1 Deployment Strategies](#51-deployment-strategies)
2. [5.2 User Training Strategies](#52-user-training-strategies)
3. [5.3 User Manual](#53-user-manual)
4. [5.4 Installation Strategies](#54-installation-strategies)

---

## 5.1 Deployment Strategies

### Deployment Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                        INTERNET / USERS                             │
│                                                                     │
│  ┌──────────────┐   ┌──────────────────┐   ┌────────────────────┐  │
│  │  Students    │   │  Finance/Registrar│   │  Admin / Dept Head │  │
│  │  Android APK │   │  Web Browser     │   │  Web Browser       │  │
│  └──────┬───────┘   └────────┬─────────┘   └─────────┬──────────┘  │
└─────────┼────────────────────┼─────────────────────────┼────────────┘
          │ HTTPS/TLS 1.3      │ HTTPS/TLS 1.3           │ HTTPS/TLS 1.3
          ▼                    ▼                         ▼
┌─────────────────────────────────────────────────────────────────────┐
│                     RENDER.COM CLOUD PLATFORM                       │
│                                                                     │
│  ┌──────────────────────────────────────────────────────────────┐   │
│  │  Admin Dashboard (Static Site)                               │   │
│  │  React + TypeScript + Vite                                   │   │
│  │  https://student-debt-admin.onrender.com                     │   │
│  └──────────────────────────────────────────────────────────────┘   │
│                                                                     │
│  ┌──────────────────────────────────────────────────────────────┐   │
│  │  Backend API (Web Service)                                   │   │
│  │  Node.js 18 + Express 4.x                                    │   │
│  │  https://final-year-project-r2h8.onrender.com                │   │
│  │  Port: 10000                                                 │   │
│  └──────────────────────┬───────────────────────────────────────┘   │
└─────────────────────────┼───────────────────────────────────────────┘
                          │ SSL/TLS (PostgreSQL wire protocol)
                          ▼
┌─────────────────────────────────────────────────────────────────────┐
│                     SUPABASE (EU West Region)                       │
│                                                                     │
│  ┌──────────────────────────────────────────────────────────────┐   │
│  │  PostgreSQL 15 (Managed)                                     │   │
│  │  Connection Pooler (PgBouncer) — Port 6543                   │   │
│  │  Daily automated backups                                     │   │
│  └──────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────┘
                          │
┌─────────────────────────┼───────────────────────────────────────────┐
│                     GOOGLE FIREBASE                                 │
│                                                                     │
│  ┌──────────────────┐   ┌──────────────────────────────────────┐   │
│  │  Firebase Auth   │   │  Firebase Cloud Messaging (FCM)      │   │
│  │  Token issuance  │   │  Push notifications to Android       │   │
│  │  & verification  │   │                                      │   │
│  └──────────────────┘   └──────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────┘
                          │
┌─────────────────────────┼───────────────────────────────────────────┐
│                     CHAPA PAYMENT GATEWAY                           │
│  Online payment processing for Ethiopian students                   │
│  Webhook callbacks → /api/payment/chapa/webhook                     │
└─────────────────────────────────────────────────────────────────────┘
```

### 5.1.1 Backend API Deployment (Render Web Service)

The backend is deployed as a **Node.js Web Service** on Render.com, configured via `backend/render.yaml`.

**Deployment configuration:**

```yaml
services:
  - type: web
    name: hu-student-debt-backend
    env: node
    rootDir: backend
    buildCommand: npm install
    startCommand: node api/server.js
    envVars:
      - key: NODE_ENV
        value: production
      - key: PORT
        value: 10000
      - key: CLIENT_URL
        value: https://student-debt-admin.onrender.com
      - key: API_BASE_URL
        value: https://final-year-project-r2h8.onrender.com
```

**Deployment process:**

```
Developer pushes to main branch on GitHub
        │
        ▼
Render detects push via GitHub webhook
        │
        ▼
Build phase: npm install (installs all dependencies)
        │
        ▼
Start phase: node api/server.js
        │
        ▼
Health check: GET /api/health → must return 200
        │
        ▼
Traffic switched to new deployment
(old deployment kept alive until health check passes)
```

**Key deployment properties:**
- Zero-downtime deployment — old instance stays live until new one passes health check
- Automatic HTTPS — Render terminates TLS and provides a managed certificate
- Environment variables set in Render dashboard, never in source code
- Server binds to `0.0.0.0:10000` to accept connections from Render's proxy

### 5.1.2 Admin Dashboard Deployment (Render Static Site)

The React admin dashboard is deployed as a **Static Site** on Render.com.

**Build process:**
```bash
cd student-debt-admin
npm install
npm run build    # Vite bundles to build/ directory
```

**Vite configuration** (`vite.config.ts`):
```typescript
export default defineConfig({
  plugins: [react()],
  build: {
    outDir: 'build',
    sourcemap: true,    // Source maps for debugging
  },
})
```

The `build/` directory is served as static files. React Router uses `HashRouter` (`/#/route`) so all routes work without server-side configuration.

### 5.1.3 Database Deployment (Supabase)

The PostgreSQL database is hosted on **Supabase** (EU West region, closest to Ethiopia).

**Schema deployment:**
```bash
# Apply the complete schema to a fresh database
psql -d $SUPABASE_DATABASE_URL -f backend/database/complete_schema.sql

# Apply incremental migrations in order
psql -d $SUPABASE_DATABASE_URL -f backend/database/add_withdrawal_workflow_fields.sql
psql -d $SUPABASE_DATABASE_URL -f backend/database/add_semester_amounts_table.sql
# ... (apply each migration file in chronological order)
```

**Connection:** The backend connects via Supabase's PgBouncer connection pooler on port 6543, which supports up to 200 concurrent connections on the free tier.

### 5.1.4 Mobile App Deployment (Android APK)

The Flutter mobile app is distributed as a signed Android APK through the university portal.

**Build process:**
```bash
cd frontend/mobile_app
flutter pub get
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

**Distribution:** The APK is uploaded to the Hawassa University student portal. Students download and install it directly (sideloading). The app targets Android API 21+ (Android 5.0 and above), covering all devices in use at the university.

### 5.1.5 Continuous Deployment (CI/CD)

Every push to the `main` branch on GitHub automatically triggers a new deployment on Render for both the backend and admin dashboard. The deployment pipeline is:

```
git push origin main
    → Render webhook fires
    → Build runs (npm install / npm run build)
    → Health check passes
    → Traffic switches to new deployment
    → Old deployment terminates
```

**Rollback:** If a deployment fails the health check, Render automatically keeps the previous deployment live. Manual rollback is available from the Render dashboard.

---

## 5.2 User Training Strategies

The system serves five distinct user roles, each requiring different training content and depth. Training was delivered using a combination of in-person sessions, written guides, and in-app guidance.

### 5.2.1 Training by Role

| Role | Training Method | Duration | Focus Areas |
|------|----------------|----------|-------------|
| Students | In-app tooltips + group demo | 30 min | Login, balance view, payment submission, PDF download |
| Finance Officers | Hands-on workshop | 2 hours | Payment review queue, approval workflow, report generation |
| Registrar Staff | Hands-on workshop | 2 hours | Student clearance, withdrawal processing, cost-sharing PDF |
| Department Heads | Guided walkthrough | 1 hour | Withdrawal approval, department student list |
| System Administrators | Technical training | 3 hours | User management, student creation, sync, database health |

### 5.2.2 Student Training Strategy

Students were trained in groups of 20–30 during orientation sessions at the IoT Campus computer lab.

**Training steps:**
1. **Download and install** — Students download the APK from the university portal and install it on their Android phones
2. **First login** — Trainer demonstrates the "Forgot password?" flow to set an initial password
3. **Dashboard walkthrough** — Trainer shows the balance card, repayment progress bar, and recent activity
4. **Payment submission** — Students practice submitting a test payment using the receipt method
5. **Cost-sharing statement** — Students download their PDF statement and verify the figures
6. **Notifications** — Trainer sends a test notification; students confirm receipt

**In-app guidance:** The app includes contextual helper text on every screen. For example, the payment screen shows "You will be redirected to Chapa to pay securely. Return to the app after payment to confirm."

### 5.2.3 Finance Officer Training Strategy

Finance officers were trained in a dedicated 2-hour workshop using the staging environment.

**Training steps:**
1. **Login and navigation** — Finance officers log in and explore the sidebar navigation
2. **Payment Review Queue** — Trainer demonstrates reviewing a pending payment, viewing the proof image, and approving/rejecting
3. **Chapa verification** — Trainer demonstrates the `chapa/verify-admin` flow for online payments
4. **Finance Reports** — Officers generate each of the six report types and export to CSV
5. **Semester Amounts** — Officers learn to add and update cost configurations for new academic years
6. **Withdrawal Approvals** — Officers practice the finance approval step in the withdrawal workflow

### 5.2.4 Registrar Training Strategy

Registrar staff were trained with a focus on the clearance workflow and document generation.

**Training steps:**
1. **Student Clearance Management** — Registrar views the student list with clearance status indicators
2. **Withdrawal processing** — Registrar processes a finance-approved withdrawal and grants clearance
3. **Cost-Sharing Statement** — Registrar opens the dialog, verifies auto-filled financial data, adds TIN and preparatory school, and downloads the PDF
4. **Clearance Certificate** — Registrar generates and downloads the official clearance certificate
5. **Excel import/export** — Registrar imports a batch of students from Excel and exports the current list

### 5.2.5 Ongoing Support

- **User manual** — Printed and digital copies distributed to all staff roles (see §5.3)
- **Help desk** — IT department contact provided for technical issues
- **System logs** — Administrators can view `GET /api/admin/system-logs` for audit and troubleshooting
- **Health dashboard** — `GET /api/health/full` shows database and Firebase status in real time

---

## 5.3 User Manual

### Manual A: Student Mobile App

#### A.1 First-Time Setup

1. Download the HU Student Debt app APK from the university portal
2. On your Android phone, go to **Settings → Security → Install unknown apps** and allow installation from your browser
3. Open the downloaded APK and tap **Install**
4. Open the app — you will see the HU Student Debt System launcher screen

#### A.2 Setting Your Password (First Login)

1. Tap **Student Login**
2. Enter your university email (e.g., `student@hu.edu.et`)
3. Tap **Forgot password?**
4. Check your email inbox for a password reset link from Firebase
5. Open the link and set a new password (minimum 8 characters)
6. Return to the app and log in with your email and new password

#### A.3 Viewing Your Debt Balance

After logging in, the **Dashboard** tab shows:
- **Current Balance** — your outstanding debt in ETB (large number at top)
- **Total Paid** — total amount you have paid so far
- **Repayment Progress** — percentage bar showing how much of your total obligation you have paid
- **Recent Activity** — your last 3 payment submissions and their status

Pull down on the screen to refresh the data.

#### A.4 Submitting a Payment

1. Tap the **Payments** tab (or tap **Make Payment** from the dashboard)
2. Select your payment items (tuition share, boarding, food) — they are pre-selected by default
3. Choose your payment method:
   - **Chapa** — online payment via card or mobile money
   - **Bank Transfer** — select your bank and upload a photo of the transfer receipt
   - **Receipt** — upload a photo of a physical payment receipt
4. Verify the amount (auto-filled from selected items)
5. For Chapa: tap **Pay with Chapa** → complete payment in browser → return to app → tap **I completed payment — verify now**
6. For Bank/Receipt: upload a clear photo of your proof → tap **Submit for finance review**
7. Your payment will appear as **PENDING** until a finance officer approves it

#### A.5 Downloading Your Cost-Sharing Statement

1. From the Dashboard, tap **Cost-Sharing Statement → Open**
2. The statement tab shows your full cost breakdown: tuition share, boarding, food, and total obligation
3. Tap **Download PDF** to save the official statement to your device

#### A.6 Requesting Withdrawal

1. Go to the **More** tab
2. Tap **Request Withdrawal**
3. Confirm the request — your status changes to "Requested"
4. Track progress: Department Head approval → Finance approval → Registrar clearance
5. Once cleared, your dashboard shows a green "Withdrawn & Cleared" banner
6. Download your clearance certificate from the dashboard

#### A.7 Changing Your Password

1. From the Dashboard, tap **Change Password → Open**
2. Enter your current password
3. Enter and confirm your new password (minimum 8 characters)
4. Tap **Update Password**

---

### Manual B: Finance Officer (Admin Dashboard)

#### B.1 Login

1. Open `https://student-debt-admin.onrender.com` in your browser
2. Enter your finance officer email and password
3. You are redirected to the Finance Dashboard

#### B.2 Reviewing and Approving Payments

1. Click **Payment Review** in the left sidebar
2. The queue shows all pending payments with student name, amount, method, and submission date
3. Click **View Proof** to see the uploaded receipt image
4. Click **Approve** to confirm the payment — the student's balance is reduced immediately
5. Click **Reject** to decline — the student is notified and can resubmit

#### B.3 Generating Finance Reports

1. Click **Finance Reports** in the sidebar
2. Select a report type from the dropdown:
   - Monthly Collections, Outstanding Debt, Default Rate, Payment Methods, Withdrawal Settlements, ERCA Export
3. For Monthly Collections, select the period (3, 6, 12, 24, or 36 months)
4. Click **Generate Report** — a preview appears with charts and a data table
5. Click **Export CSV** to download the data for Excel

#### B.4 Managing Semester Amounts

1. Click **Semester Amounts** in the sidebar
2. Click **Add Configuration** to add costs for a new academic year
3. Fill in: Academic Year, Campus, Program Type, Tuition Cost, Boarding Cost, Food Cost per Month
4. Click **Save** — the new configuration is used for all future debt calculations

#### B.5 Withdrawal Approvals

1. Click **Withdrawal Approvals** in the sidebar
2. Students with department-approved withdrawals appear here
3. Verify the student has paid their outstanding balance
4. Click **Approve** — enrollment status changes to WITHDRAWN and final settlement is calculated
5. The registrar is notified to complete the clearance

---

### Manual C: Registrar (Admin Dashboard)

#### C.1 Student Clearance Management

1. Click **Student Clearance & Status** in the sidebar
2. The table shows all students with their enrollment status, clearance status, and balance
3. Use the **Status** dropdown to filter by enrollment status (ACTIVE, WITHDRAWN, GRADUATED)

#### C.2 Granting Clearance

1. Find the student in the table (must have zero balance and finance approval for withdrawals)
2. Change the **Clearance** dropdown from PENDING to **CLEARED**
3. The student receives a push notification confirming their clearance

#### C.3 Downloading the Cost-Sharing Statement

1. Find the student in the table
2. Click **Cost-Sharing** in the Actions column
3. The dialog opens with all student information auto-filled:
   - Personal details (name, ID, department, campus, enrollment year)
   - Financial summary (tuition share, boarding, food costs from semester configuration)
   - Historical payment table (EC years 2011–2018)
4. Fill in **TIN Number** and **Preparatory School** if not already present
5. Click **Save Data** to store the additional fields
6. Click **Download PDF** — the official "Beneficiary Cost Sharing Information" form downloads as a PDF

#### C.4 Downloading the Clearance Certificate

1. Find the cleared student in the table
2. Click **Certificate** in the Actions column
3. The official clearance certificate downloads as a PDF

#### C.5 Importing Students from Excel

1. Click **Download Template** to get the Excel import template
2. Fill in student data following the column headers
3. Click **Import from Excel** and select your filled template
4. Review any validation errors shown
5. Confirmed imports appear in the student list immediately

---

### Manual D: System Administrator

#### D.1 Creating a New Staff Account

1. Click **User Administration** in the sidebar
2. Click **Add Admin User**
3. Enter the email address and select the role (Finance, Registrar, Department Head)
4. For Department Head, also select the department
5. Click **Create** — a Firebase account is created and a password reset link is generated
6. Share the password reset link with the new staff member

#### D.2 Creating a New Student

1. Click **Student Management** in the sidebar
2. Click **Add Student**
3. Fill in all required fields: Student ID, Full Name, Email, Department, Campus, Enrollment Year
4. Select Living Arrangement and Payment Model
5. Click **Create Student** — a success dialog shows the password reset link
6. Share the link with the student so they can set their password

#### D.3 Syncing Firebase Users

When new Firebase accounts exist that are not yet in the database:

```bash
curl -X POST https://final-year-project-r2h8.onrender.com/api/auth/sync-firebase-users \
  -H "x-sync-secret: YOUR_SYNC_SECRET"
```

New users are inserted with role `student`. Assign staff roles manually in the database or via the User Administration screen.

#### D.4 Monitoring System Health

- **Health check:** `GET /api/health` — returns `{ "status": "OK" }`
- **Full health:** `GET /api/health/full` — shows database connection, Firebase status, and record counts
- **System logs:** Click **Database Health** in the sidebar to view recent system activity and errors

---

## 5.4 Installation Strategies

### 5.4.1 Backend Installation

**Prerequisites:**
- Node.js 18 or higher
- npm 9 or higher
- A Supabase project with the schema applied
- Firebase project with Admin SDK credentials

**Steps:**

```bash
# 1. Clone the repository
git clone <repository-url>
cd HU

# 2. Install backend dependencies
cd backend
npm install

# 3. Configure environment variables
cp api/.env.example api/.env
# Edit api/.env with your values:
#   SUPABASE_DATABASE_URL=postgresql://...
#   SYNC_SECRET=<generate with: node -e "console.log(require('crypto').randomBytes(32).toString('hex'))">
#   CHAPA_SECRET_KEY=...
#   FIREBASE_API_KEY=...

# 4. Apply the database schema
# In Supabase SQL Editor, run: backend/database/complete_schema.sql
# Then run each migration file in order

# 5. Start the server
cd api
node server.js
# Server starts on http://localhost:3000
```

**Verify installation:**
```bash
curl http://localhost:3000/api/health
# Expected: { "status": "OK", "timestamp": "..." }

curl http://localhost:3000/api/health/full
# Expected: { "status": "OK", "checks": { "database": { "status": "connected" }, ... } }
```

### 5.4.2 Admin Dashboard Installation

**Prerequisites:**
- Node.js 18 or higher
- npm 9 or higher

**Steps:**

```bash
# 1. Navigate to the admin dashboard directory
cd student-debt-admin

# 2. Install dependencies
npm install

# 3. Configure the API base URL (optional — defaults to production)
# Create .env.local:
echo "VITE_API_BASE_URL=http://localhost:3000" > .env.local

# 4. Start the development server
npm run dev
# Opens at http://localhost:5173

# 5. Build for production
npm run build
# Output in build/ directory
```

### 5.4.3 Flutter Mobile App Installation

**Prerequisites:**
- Flutter SDK 3.11 or higher
- Android Studio with Android SDK
- A connected Android device or emulator (API 21+)
- `google-services.json` placed in `frontend/mobile_app/android/app/`

**Steps:**

```bash
# 1. Navigate to the Flutter app directory
cd frontend/mobile_app

# 2. Install Flutter dependencies
flutter pub get

# 3. Verify setup
flutter doctor
# All required items should show ✓

# 4. Run on connected device/emulator
flutter run

# 5. Build release APK for distribution
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk

# 6. Install on a connected device
flutter install
```

**Configure API base URL** (optional — defaults to production):
```bash
flutter run --dart-define=API_BASE_URL=http://192.168.1.100:3000
```

### 5.4.4 Database Setup

**Step 1: Create a Supabase project**
1. Go to [supabase.com](https://supabase.com) → New Project
2. Name: `hu-student-debt`, Region: EU West (closest to Ethiopia)
3. Save the database password

**Step 2: Apply the schema**
1. In Supabase → SQL Editor → New Query
2. Paste the contents of `backend/database/complete_schema.sql`
3. Click Run

**Step 3: Seed test data (development only)**
1. In Supabase → SQL Editor → New Query
2. Paste the contents of `backend/database/seed_test_data.sql`
3. Click Run

**Step 4: Get the connection string**
1. Supabase → Settings → Database → Connection string (URI)
2. Copy the string and set it as `SUPABASE_DATABASE_URL` in your environment

### 5.4.5 Firebase Setup

**Step 1: Create a Firebase project**
1. Go to [console.firebase.google.com](https://console.firebase.google.com)
2. Create a new project: `hu-student-debt`
3. Enable Authentication → Email/Password sign-in method

**Step 2: Configure the mobile app**
1. Add an Android app with package name `com.example.mobile_app`
2. Download `google-services.json`
3. Place it in `frontend/mobile_app/android/app/`

**Step 3: Configure the backend**
1. Firebase Console → Project Settings → Service Accounts
2. Generate a new private key (downloads a JSON file)
3. Set the JSON content as the `FIREBASE_SERVICE_ACCOUNT` environment variable on Render (base64-encoded)

**Step 4: Add authorized domains**
1. Firebase Console → Authentication → Settings → Authorized domains
2. Add `student-debt-admin.onrender.com` and `final-year-project-r2h8.onrender.com`

### 5.4.6 Production Deployment Checklist

Before going live, verify all items in this checklist:

| Item | Command / Location | Expected |
|------|--------------------|---------|
| Backend health | `GET /api/health/full` | `"status": "OK"` |
| Database connected | Health check response | `"database": { "status": "connected" }` |
| Firebase initialized | Health check response | `"firebase": { "status": "initialized" }` |
| SYNC_SECRET set | Render → Environment | Non-empty value |
| CHAPA_WEBHOOK_SECRET set | Render → Environment | Non-empty value |
| ENCRYPTION_KEY set | Render → Environment | 32+ character hex string |
| CORS origin correct | `CLIENT_URL` env var | Admin dashboard URL |
| Admin account exists | Supabase → users table | At least one `admin` role user |
| Schema applied | Supabase → Table Editor | All tables visible |
| Firebase domains authorized | Firebase Console | Render domains added |
| APK signed | `build.gradle.kts` | Release signing config set |
