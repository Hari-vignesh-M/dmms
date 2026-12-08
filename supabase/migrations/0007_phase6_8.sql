-- Phases 6–8: equipment, accounts & payroll, notifications, reports.

-- ───────────── Equipment ─────────────
-- An item can have only one open (not yet returned) assignment.
create unique index if not exists equipment_one_open_assignment
  on equipment_assignments (equipment_id) where actual_return_date is null;

alter table equipment_assignments
  add constraint equipment_assignee_present check (employee_id is not null or team is not null),
  add constraint equipment_return_after_issue check (actual_return_date is null or actual_return_date >= issue_date),
  add constraint equipment_expected_after_issue check (expected_return_date is null or expected_return_date >= issue_date);
alter table equipment
  add constraint equipment_price_nonneg check (purchase_price is null or purchase_price >= 0);
alter table equipment_maintenance
  add constraint equipment_maint_cost_nonneg check (cost is null or cost >= 0);
create index if not exists equipment_assignments_employee on equipment_assignments (employee_id);
create index if not exists equipment_status_idx on equipment (status);

-- ───────────── Accounts & payroll ─────────────
alter table invoices
  add constraint invoices_amounts_nonneg check (total_amount >= 0 and package_amount >= 0);
alter table client_payments
  add constraint client_payments_positive check (amount > 0);
alter table financial_transactions
  add constraint fin_txn_positive check (amount > 0);
alter table salary_deductions
  add constraint salary_ded_nonneg check (amount >= 0);
alter table salary_payments
  add constraint salary_pay_paid_has_date check (status <> 'paid' or paid_on is not null);
create index if not exists invoices_status_due on invoices (status, due_date);
create index if not exists client_payments_invoice on client_payments (invoice_id);
create index if not exists salary_deductions_emp_month on salary_deductions (employee_id, month);
create index if not exists overtime_records_month on overtime_records (work_date);

-- "My payslips": every employee may see their OWN paid payslips without payroll access.
insert into modules (key, name, sort_order) values ('payslips', 'My Payslips', 25) on conflict (key) do nothing;
insert into permissions (module_id, action)
select m.id, 'view' from modules m where m.key = 'payslips' on conflict do nothing;
insert into role_permissions (role_id, permission_id)
select r.id, p.id from roles r
join modules m on m.key = 'payslips'
join permissions p on p.module_id = m.id and p.action = 'view'
where r.is_super_admin = false
on conflict do nothing;

drop policy if exists salary_payments_own on salary_payments;
create policy salary_payments_own on salary_payments for select
  using (employee_id = current_employee_id() and status = 'paid');

-- ───────────── Notifications ─────────────
create index if not exists notifications_user_created on notifications (user_id, created_at desc);

-- Technical Head also needs to see equipment health and accounts summaries are Owner-only by default.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from (values ('Technical Head','equipment','view'), ('Technical Head','equipment','edit'), ('Technical Head','equipment','create'),
             ('Management / Owner','equipment','view'), ('Management / Owner','payroll','view'),
             ('Management / Owner','reports','view'), ('Technical Head','reports','view')) as s(role_name, module_key, action)
join roles r on r.name = s.role_name
join modules m on m.key = s.module_key
join permissions p on p.module_id = m.id and p.action = s.action
on conflict do nothing;
