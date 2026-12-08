-- Phase 5: attendance, leave, permission, overtime.

-- A separate module controls seeing/editing OTHER employees' attendance and leave.
-- attendance / leave modules stay "own data" for ordinary employees.
insert into modules (key, name, sort_order) values ('attendance_team', 'Team Attendance & Leave (all employees)', 24)
on conflict (key) do nothing;

insert into permissions (module_id, action)
select m.id, a.action from modules m
cross join (values ('view'),('create'),('edit'),('delete'),('approve'),('export'),('assign')) as a(action)
where m.key = 'attendance_team'
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from (values
  ('Management / Owner','view'), ('Management / Owner','export'),
  ('Technical Head','view'), ('Technical Head','export'),
  ('Accounts','view'), ('Accounts','export')
) as s(role_name, action)
join roles r on r.name = s.role_name
join modules m on m.key = 'attendance_team'
join permissions p on p.module_id = m.id and p.action = s.action
on conflict do nothing;

-- Leave approvers (own-team approval is also allowed for a reporting manager).
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from (values ('Management / Owner'), ('Technical Head')) as s(role_name)
join roles r on r.name = s.role_name
join modules m on m.key = 'leave'
join permissions p on p.module_id = m.id and p.action = 'approve'
on conflict do nothing;

-- Settings: structured rules (replaces the earlier string value for the deduction rule).
update app_settings set value = '{
  "standard_minutes": 490,
  "overtime_enabled": true,
  "overtime_rate_per_hour": 30,
  "overtime_rounding_minutes": 1,
  "overtime_rounding_mode": "floor",
  "overtime_min_minutes": 0,
  "overtime_excluded_department_ids": [],
  "work_start_time": "09:00",
  "late_grace_minutes": 0,
  "utc_offset_minutes": 330
}'::jsonb where key = 'attendance';

update app_settings set value = '{
  "casual_leave_days_per_request": 1,
  "monthly_permission_hours": 3,
  "permission_hours_per_request": 1,
  "permission_excess_deduction": {"mode": "half_day", "fixed_amount": 0},
  "working_days_per_month": 30
}'::jsonb where key = 'leave';

-- Integrity
alter table leave_requests
  add constraint leave_requests_type_check check (leave_type in ('casual'));
alter table permission_requests
  add constraint permission_requests_hours_check check (hours > 0 and hours <= 8);
alter table attendance
  add constraint attendance_status_check check (status in ('present','absent','leave','half_day','holiday'));
alter table attendance
  add constraint attendance_times_check check (check_out is null or check_in is null or check_out > check_in);

create unique index if not exists leave_one_active_per_day on leave_requests(employee_id, leave_date) where status in ('pending','approved');
create index if not exists leave_requests_status_idx on leave_requests(status, leave_date);
create index if not exists permission_requests_emp_idx on permission_requests(employee_id, request_date);
create index if not exists salary_deductions_emp_idx on salary_deductions(employee_id, month);
create index if not exists overtime_records_date_idx on overtime_records(work_date);

-- Own-record write protection comes from the API; RLS lets all-employee views through the new module.
create policy attendance_team_sel on attendance for select using (has_perm('attendance_team','view'));
create policy leave_team_sel on leave_requests for select using (has_perm('attendance_team','view'));
create policy perm_req_team_sel on permission_requests for select using (has_perm('attendance_team','view'));
create policy overtime_own_sel on overtime_records for select using (employee_id = current_employee_id() or has_perm('attendance_team','view'));
