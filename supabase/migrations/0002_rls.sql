-- Row Level Security. The backend (service role) also enforces permissions;
-- these policies protect any direct PostgREST/Supabase-client access.

create or replace function current_employee_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from employees where user_id = auth.uid() limit 1
$$;

create or replace function has_perm(p_module text, p_action text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select
      r.is_super_admin
      or (
        coalesce(
          (select ep.granted from employee_permissions ep
             join permissions p on p.id = ep.permission_id
             join modules m on m.id = p.module_id
            where ep.employee_id = e.id and m.key = p_module and p.action = p_action),
          exists (select 1 from role_permissions rp
                    join permissions p on p.id = rp.permission_id
                    join modules m on m.id = p.module_id
                   where rp.role_id = e.role_id and m.key = p_module and p.action = p_action)
        )
      )
    from employees e join roles r on r.id = e.role_id
    join users u on u.id = e.user_id
    where e.user_id = auth.uid() and u.is_active
      and e.employment_status not in ('resigned','terminated','inactive')
  ), false)
$$;

-- Enable RLS everywhere
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname='public' loop
    execute format('alter table %I enable row level security', t);
  end loop;
end $$;

-- Standard module-gated policies: table → module key
do $$
declare
  m record;
begin
  for m in select * from (values
    ('departments','departments'), ('designations','departments'),
    ('clients','clients'), ('client_attachments','clients'), ('client_team_assignments','clients'),
    ('client_projects','projects'), ('videos','videos'), ('video_assignments','videos'),
    ('video_status_history','videos'), ('shoot_schedules','cameraman'), ('video_uploads','cameraman'),
    ('meta_campaigns','meta'),
    ('attendance','attendance'), ('leave_requests','leave'), ('permission_requests','leave'),
    ('overtime_records','attendance'),
    ('equipment','equipment'), ('equipment_assignments','equipment'), ('equipment_maintenance','equipment'),
    ('invoices','accounts'), ('client_payments','accounts'), ('financial_transactions','accounts'),
    ('salary_deductions','payroll'), ('salary_payments','payroll'),
    ('app_settings','settings')
  ) as x(tbl, modkey)
  loop
    execute format('create policy %I_sel on %I for select using (has_perm(%L,''view''))', m.tbl, m.tbl, m.modkey);
    execute format('create policy %I_ins on %I for insert with check (has_perm(%L,''create''))', m.tbl, m.tbl, m.modkey);
    execute format('create policy %I_upd on %I for update using (has_perm(%L,''edit'')) with check (has_perm(%L,''edit''))', m.tbl, m.tbl, m.modkey, m.modkey);
    execute format('create policy %I_del on %I for delete using (has_perm(%L,''delete''))', m.tbl, m.tbl, m.modkey);
  end loop;
end $$;

-- Employees: everyone may read colleagues' basic profile; writes need the module permission.
create policy employees_sel on employees for select using (auth.uid() is not null and (has_perm('employees','view') or user_id = auth.uid()));
create policy employees_ins on employees for insert with check (has_perm('employees','create'));
create policy employees_upd on employees for update using (has_perm('employees','edit') or user_id = auth.uid());
create policy employees_del on employees for delete using (has_perm('employees','delete'));

-- Own attendance / leave visibility
create policy attendance_own on attendance for select using (employee_id = current_employee_id());
create policy leave_own on leave_requests for select using (employee_id = current_employee_id());
create policy leave_own_ins on leave_requests for insert with check (employee_id = current_employee_id());
create policy perm_req_own on permission_requests for select using (employee_id = current_employee_id());
create policy perm_req_own_ins on permission_requests for insert with check (employee_id = current_employee_id());

-- Sensitive data: explicit dedicated permissions
create policy emp_salary_sel on employee_salary for select using (has_perm('employee_sensitive','view'));
create policy emp_salary_mod on employee_salary for all using (has_perm('employee_sensitive','edit')) with check (has_perm('employee_sensitive','edit'));
create policy emp_bank_sel on employee_bank_details for select using (has_perm('employee_sensitive','view'));
create policy emp_bank_mod on employee_bank_details for all using (has_perm('employee_sensitive','edit')) with check (has_perm('employee_sensitive','edit'));
create policy co_bank_sel on company_bank_accounts for select using (has_perm('finance_bank','view'));
create policy co_bank_mod on company_bank_accounts for all using (has_perm('finance_bank','edit')) with check (has_perm('finance_bank','edit'));

-- Access control tables
create policy roles_sel on roles for select using (auth.uid() is not null);
create policy roles_mod on roles for all using (has_perm('roles_permissions','edit')) with check (has_perm('roles_permissions','edit'));
create policy modules_sel on modules for select using (auth.uid() is not null);
create policy permissions_sel on permissions for select using (auth.uid() is not null);
create policy role_perm_sel on role_permissions for select using (has_perm('roles_permissions','view'));
create policy role_perm_mod on role_permissions for all using (has_perm('roles_permissions','edit')) with check (has_perm('roles_permissions','edit'));
create policy emp_perm_sel on employee_permissions for select using (has_perm('roles_permissions','view'));
create policy emp_perm_mod on employee_permissions for all using (has_perm('roles_permissions','assign')) with check (has_perm('roles_permissions','assign'));

-- Users / notifications / audit
create policy users_sel on users for select using (id = auth.uid() or has_perm('employees','view'));
create policy notif_own on notifications for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy audit_sel on audit_logs for select using (has_perm('audit_logs','view'));
-- audit_logs: no insert/update/delete policies → only the service role can write; rows are immutable to clients.
