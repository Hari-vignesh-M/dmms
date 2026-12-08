# Security notes

## Layers (all three must agree)
1. **App**: sidebar and routes hide modules the user cannot view. This is convenience only.
2. **API**: every route runs `authenticate`, then `requirePerm(module, action)`. Authorization is never taken from the client.
3. **Database**: Row Level Security with `has_perm()` on every table, so direct database access with a user token is also limited.

## Data protection
- Salaries and bank details live in separate tables behind `employee_sensitive` / `finance_bank`. Account numbers are AES-256-GCM encrypted; only the last 4 digits are ever returned. Reads of sensitive data are audited.
- Social media passwords are not stored. Only account references and handles.
- Own-data modules (attendance, leave, payslips, notifications) are scoped to the signed-in employee on the server.
- Reports only include data from modules the user can already open; CSV export needs `reports:export` and is audited. Spreadsheet formulas in exported cells are neutralised.
- Every create, update, delete, approval, payment, payroll and settings change writes an audit log row (who, what, before/after).

## Abuse limits
- 300 requests/minute per IP overall, and 90 changes (POST/PUT/PATCH/DELETE) per minute.
- Request bodies are limited to 1 MB, uploads to 3–10 MB, all input validated with zod.
- CORS only allows the origins in `CORS_ORIGINS`. Helmet security headers on the API; `.htaccess` adds headers on the site.

## Money rules enforced on the server
- A payment cannot exceed an invoice balance; a refund cannot exceed what was paid; cancelled invoices cannot take payments.
- Paid payslips are immutable; deductions cannot be added to or removed from a paid month; payslip amounts are recomputed at the moment of payment.
- Every payment, income, expense and salary payment is booked to a funding source: cash needs no bank, UPI / GPay / bank transfer must name an active bank account, and money going out cannot exceed that source's balance (bank balance, or cash in hand). Cash in hand is topped up only through append-only owner entries.
- Nobody can approve their own leave or permission request, including Super Admin.

## Known limitations (be aware before relying on them)
- **Per-person data scoping is partial.** Coordinators see their own client board and follow-ups, and employees see only their own attendance/leave/payslips, but modules such as Meta Marketing and Videos are module-wide: anyone with `view` sees all records in that module. If a Meta executive must see only their assigned campaigns, that filter still needs to be added.
- **The backend and SQL were developed without being run against a live Supabase project.** Run the migrations on a staging project and walk through each role before production.
- Flutter loads the Open Sans font from Google Fonts at runtime. To work offline or avoid the third-party request, bundle the font files and register them in `pubspec.yaml`.
- Supabase Auth handles passwords, email verification and reset. Configure its password policy and rate limits in the Supabase dashboard.
- Backups: enable Supabase Point-in-Time Recovery (paid) or schedule regular dumps; back up `DATA_ENCRYPTION_KEY` separately.
