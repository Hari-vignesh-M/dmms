# DMMS — Digital Marketing Management System

Flutter (web + mobile) · Node/Express REST API · Supabase (Postgres, Auth, Storage) · Provider · Maroon & white theme, Open Sans.

**Status:** Phases 1–5 done (attendance check-in/out with overtime at the configured rate, casual leave, hourly permission with a monthly allowance and configurable deduction, team attendance with manual corrections, monthly report, and a Settings screen for these rules; plus auth, dynamic roles/permissions, employees, departments, clients, audit log, dashboard; projects, videos with Kanban board + history timeline, cameraman shoots + footage links, editing workload; delivery tracking, coordinator board with follow-ups and client feedback/revisions, Meta campaigns + content plan + performance).
Phases 6–9 are also built: equipment inventory with issue/return/maintenance, accounts (invoices, payments, income & expenses ledger, encrypted company bank accounts), payroll (monthly payslips from salary + overtime − deductions, own-payslip view), cash in hand and per-bank balances (every payment, income or expense is booked to cash or a chosen bank), notifications bell and page, role-aware dashboard KPIs, CSV-exportable reports, and hardening (write rate limits, key checks, security headers, CI, deployment and security docs).

Run the SQL files `0001` to `0008` in order. See [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) to go live and [docs/SECURITY.md](docs/SECURITY.md) for the protection model and **known limitations**. The backend and SQL have not been run against a live Supabase project yet: test on a staging project first.

```
supabase/migrations/   0001_core.sql  0002_rls.sql  0003_seed.sql
backend/               Express API (src/modules/*, tests/)
lib/                   Flutter app (app/, core/, features/)
```

## 1. Supabase
1. Create a project at supabase.com.
2. SQL Editor → run `0001_core.sql`, `0002_rls.sql`, `0003_seed.sql` in order.
3. Authentication → Users → **Add user** (your owner email + password).
4. Run the "FIRST SUPER ADMIN" snippet at the bottom of `0003_seed.sql` with that email.
5. Authentication → URL configuration: add your app URLs (local + Hostinger domain) so invite/reset emails link back.
6. Copy from Settings → API: Project URL, `anon` key, `service_role` key.

## 2. Backend
Requires Node 20+.
```powershell
cd backend
copy .env.example .env     # fill SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, DATA_ENCRYPTION_KEY, CORS_ORIGINS
npm install
npm test
npm run dev                # http://localhost:4000/health
```
The service-role key lives **only** in the backend `.env` / Render env vars — never in the Flutter app.

## 3. Flutter app
```powershell
flutter run -d chrome `
  --dart-define=SUPABASE_URL=https://YOUR-PROJECT.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=YOUR-ANON-KEY `
  --dart-define=API_BASE_URL=http://localhost:4000/api/v1
```
Windows: enable **Developer Mode** (Settings → For developers) so Flutter can build plugins.

## 4. Deploy
- **API → Render:** New Web Service from this repo; `backend/render.yaml` configures it. Set the four env vars. Add your Hostinger domain to `CORS_ORIGINS`.
- **App → Hostinger:** `flutter build web --dart-define=... --dart-define=API_BASE_URL=https://your-api.onrender.com/api/v1`, upload `build/web` to `public_html`. Add a rewrite so unknown paths serve `index.html`.

## How permissions work
`roles` → `role_permissions` (module × view/create/edit/delete/approve/export/assign), plus per-employee overrides in `employee_permissions` (extra grant or explicit revoke). Super Admin bypasses all checks.
Enforced three times: the sidebar/routes hide what you can't use, the API checks `requirePerm(module, action)` on every route, and Postgres RLS (`has_perm()`) protects direct database access. Salary and bank details sit behind their own `employee_sensitive` permission; account numbers are AES-encrypted and shown masked.
