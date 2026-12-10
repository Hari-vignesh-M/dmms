# Deploying DMMS

Order matters: database → backend → frontend. Do it once on a staging copy first.

## 1. Supabase (database, auth, storage)
1. Create a project. Note the **Project URL**, the **anon key** (for the app) and the **service_role key** (for the backend only).
2. SQL Editor → run, in order: `0001_core.sql`, `0002_rls.sql`, `0003_seed.sql`, `0004_phase3.sql`, `0005_phase4.sql`, `0006_phase5.sql`, `0007_phase6_8.sql`, `0008_cash_and_funding.sql`, `0009_service_role_grants.sql` (without this, new Supabase projects answer every API call with "permission denied for table ...").
3. Authentication → Providers: enable Email. Turn **off** public sign-ups (users are created by the Super Admin).
4. Create the first user in Authentication → Users, then run the "first Super Admin" snippet at the bottom of `0003_seed.sql` with that email.
5. Storage buckets `employee-photos` and `client-files` are created by the seed and are **private**. Leave them private.

## 2. Backend on Render
1. New → Blueprint, point at this repo (uses `backend/render.yaml`), or create a Web Service with root `backend`.
2. Environment variables:

| Variable | Value |
|---|---|
| `SUPABASE_URL` | Project URL |
| `SUPABASE_SERVICE_ROLE_KEY` | service_role key (never put this in the app) |
| `DATA_ENCRYPTION_KEY` | 32+ random characters. **Back it up; losing it makes stored bank account numbers unreadable.** |
| `CORS_ORIGINS` | your site, e.g. `https://dmms.youragency.com` (comma-separate several) |
| `NODE_ENV` | `production` |
| `NODE_VERSION` | `22` (the Supabase client needs Node 22+; on Node 20 every sign-in fails with "native WebSocket not found") |

3. The service refuses to start if the encryption key is short or `CORS_ORIGINS` is empty in production.
4. Check `https://<service>.onrender.com/health` returns `{"ok":true}`.
5. Render's free tier sleeps when idle; the first request after a pause is slow. Use a paid instance for daily use.

## 3. Frontend on Hostinger
```powershell
flutter build web --release `
  --dart-define=SUPABASE_URL=https://<project>.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=<anon key> `
  --dart-define=API_BASE_URL=https://<service>.onrender.com/api/v1
```
Upload everything inside `build/web` to `public_html` (File Manager or FTP). The `.htaccess` from `web/` is included in the build and handles HTTPS, deep links and security headers.

## 4. After go-live checklist
- Sign in as Super Admin; create roles, then employees; confirm a limited employee sees only their modules.
- Settings → confirm standard day, overtime rate (₹/hour), permission allowance and deduction rule.
- Add a salary for each employee (Employees → Sensitive) before generating payroll.
- Set a recurring reminder to rotate keys and review Audit Logs.

## Updating
Run any new SQL migration first, deploy the backend, then upload a new `build/web`.
