-- Seed: modules, permissions, default roles, departments, designations.
insert into modules (key, name, sort_order) values
  ('dashboard','Dashboard',1),
  ('employees','Employees',2),
  ('departments','Departments & Designations',3),
  ('roles_permissions','Roles & Permissions',4),
  ('clients','Clients',5),
  ('projects','Projects',6),
  ('videos','Videos',7),
  ('cameraman','Cameraman Team',8),
  ('editing','Video Editing',9),
  ('meta','Meta Marketing',10),
  ('coordinator','Coordinator',11),
  ('delivery','Delivery Tracking',12),
  ('attendance','Attendance',13),
  ('leave','Leave & Permission',14),
  ('equipment','Equipment',15),
  ('accounts','Accounts',16),
  ('payroll','Payroll',17),
  ('reports','Reports',18),
  ('notifications','Notifications',19),
  ('audit_logs','Audit Logs',20),
  ('settings','Settings',21),
  ('employee_sensitive','Employee Salary & Bank Details',22),
  ('finance_bank','Company Bank Accounts',23)
on conflict (key) do nothing;

insert into permissions (module_id, action)
select m.id, a.action from modules m
cross join (values ('view'),('create'),('edit'),('delete'),('approve'),('export'),('assign')) as a(action)
on conflict do nothing;

insert into roles (name, description, is_super_admin, is_system) values
  ('Super Admin','Full access to everything', true, true),
  ('Management / Owner','Owner dashboard, reports and finance overview', false, true),
  ('Technical Head','Team workload, production and delivery oversight', false, true),
  ('Coordinator','Client allocation and workflow coordination', false, true),
  ('Accounts','Invoices, payments, expenses and payroll', false, true),
  ('Video Editor','Edit assigned videos', false, true),
  ('Cameraman','Shoots and footage uploads', false, true),
  ('Meta Marketing','Social media and ad campaigns', false, true),
  ('Employee','Basic self-service access', false, true)
on conflict (name) do nothing;

-- Starter permission sets (all editable later from the Roles & Permissions screen).
create temp table _seed(role_name text, module_key text, actions text[]);
insert into _seed values
 ('Employee','dashboard','{view}'), ('Employee','attendance','{view}'), ('Employee','leave','{view,create}'), ('Employee','notifications','{view}'),
 ('Management / Owner','dashboard','{view,export}'), ('Management / Owner','employees','{view}'), ('Management / Owner','clients','{view}'),
 ('Management / Owner','reports','{view,export}'), ('Management / Owner','accounts','{view}'), ('Management / Owner','attendance','{view}'),
 ('Management / Owner','leave','{view,approve}'), ('Management / Owner','notifications','{view}'),
 ('Technical Head','dashboard','{view}'), ('Technical Head','employees','{view}'), ('Technical Head','clients','{view}'), ('Technical Head','projects','{view,create,edit,assign}'),
 ('Technical Head','videos','{view,create,edit,assign}'), ('Technical Head','cameraman','{view,assign}'), ('Technical Head','editing','{view,assign}'),
 ('Technical Head','delivery','{view,edit}'), ('Technical Head','equipment','{view,assign}'), ('Technical Head','attendance','{view}'),
 ('Technical Head','leave','{view,create,approve}'), ('Technical Head','notifications','{view}'),
 ('Coordinator','dashboard','{view}'), ('Coordinator','clients','{view,edit,assign}'), ('Coordinator','projects','{view,create,edit}'),
 ('Coordinator','videos','{view,create,edit,assign}'), ('Coordinator','coordinator','{view,create,edit,assign}'), ('Coordinator','delivery','{view,edit}'),
 ('Coordinator','cameraman','{view}'), ('Coordinator','editing','{view}'), ('Coordinator','attendance','{view}'), ('Coordinator','leave','{view,create}'), ('Coordinator','notifications','{view}'),
 ('Accounts','dashboard','{view}'), ('Accounts','clients','{view}'), ('Accounts','accounts','{view,create,edit,export}'), ('Accounts','payroll','{view,create,edit,approve,export}'),
 ('Accounts','reports','{view,export}'), ('Accounts','employee_sensitive','{view,edit}'), ('Accounts','finance_bank','{view,edit}'),
 ('Accounts','attendance','{view}'), ('Accounts','leave','{view,create}'), ('Accounts','notifications','{view}'),
 ('Video Editor','dashboard','{view}'), ('Video Editor','editing','{view,edit}'), ('Video Editor','videos','{view,edit}'), ('Video Editor','attendance','{view}'), ('Video Editor','leave','{view,create}'), ('Video Editor','notifications','{view}'),
 ('Cameraman','dashboard','{view}'), ('Cameraman','cameraman','{view,create,edit}'), ('Cameraman','equipment','{view}'), ('Cameraman','attendance','{view}'), ('Cameraman','leave','{view,create}'), ('Cameraman','notifications','{view}'),
 ('Meta Marketing','dashboard','{view}'), ('Meta Marketing','meta','{view,create,edit}'), ('Meta Marketing','clients','{view}'), ('Meta Marketing','attendance','{view}'), ('Meta Marketing','leave','{view,create}'), ('Meta Marketing','notifications','{view}');

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from _seed s
join roles r on r.name = s.role_name
join modules m on m.key = s.module_key
join permissions p on p.module_id = m.id and p.action = any (s.actions)
on conflict do nothing;
drop table _seed;

insert into departments (name) values
  ('Video Editing Team'),('Cameraman Team'),('Meta Marketing Team'),('Accounts Team'),
  ('Coordinator Team'),('Technical Head'),('Management / Owner')
on conflict (name) do nothing;

insert into designations (department_id, name)
select d.id, x.name from departments d join (values
  ('Video Editing Team','Video Editor'),('Video Editing Team','Senior Editor'),
  ('Cameraman Team','Cameraman'),('Cameraman Team','Senior Cameraman'),
  ('Meta Marketing Team','Meta Marketing Executive'),
  ('Accounts Team','Accountant'),
  ('Coordinator Team','Project Coordinator'),
  ('Technical Head','Technical Head'),
  ('Management / Owner','Owner')
) as x(dept, name) on x.dept = d.name
on conflict do nothing;

insert into app_settings (key, value) values
  ('attendance', '{"standard_minutes":490,"overtime_rate_per_hour":30,"overtime_rounding_minutes":1,"overtime_enabled":true}'),
  ('leave', '{"casual_leave_days_per_request":1,"monthly_permission_hours":3,"permission_excess_deduction":"half_salary"}')
on conflict (key) do nothing;

-- Storage buckets (private)
insert into storage.buckets (id, name, public) values
  ('employee-photos','employee-photos', false),
  ('client-files','client-files', false)
on conflict (id) do nothing;

-- FIRST SUPER ADMIN:
-- 1) Create a user in Supabase Dashboard → Authentication → Users (email + password).
-- 2) Run, replacing the email and name:
--    with u as (select id, email from auth.users where email = 'owner@example.com'),
--         iu as (insert into users (id, email) select id, email from u returning id)
--    insert into employees (user_id, full_name, email, role_id, employment_status)
--    select iu.id, 'Owner', 'owner@example.com', (select id from roles where name='Super Admin'), 'active' from iu;
