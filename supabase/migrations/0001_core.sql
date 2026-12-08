-- DMMS core schema. Run in Supabase SQL editor (or `supabase db push`).
create extension if not exists pgcrypto;

create or replace function set_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;

-- ───────────────────────── Access control ─────────────────────────
create table roles (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  description text,
  is_super_admin boolean not null default false,
  is_system boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table modules (
  id uuid primary key default gen_random_uuid(),
  key text not null unique,
  name text not null,
  sort_order int not null default 0
);

create table permissions (
  id uuid primary key default gen_random_uuid(),
  module_id uuid not null references modules(id) on delete cascade,
  action text not null check (action in ('view','create','edit','delete','approve','export','assign')),
  unique (module_id, action)
);

create table role_permissions (
  role_id uuid not null references roles(id) on delete cascade,
  permission_id uuid not null references permissions(id) on delete cascade,
  primary key (role_id, permission_id)
);

-- ───────────────────────── Organisation ─────────────────────────
create table departments (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  description text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table designations (
  id uuid primary key default gen_random_uuid(),
  department_id uuid references departments(id) on delete set null,
  name text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (department_id, name)
);

-- users: profile row for each Supabase auth user
create table users (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null unique,
  is_active boolean not null default true,
  last_login_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create sequence employee_code_seq start 1001;

create table employees (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references users(id) on delete set null,
  employee_code text not null unique default ('EMP-' || nextval('employee_code_seq')),
  full_name text not null,
  profile_photo_path text,
  phone text,
  email text not null unique,
  address text,
  date_of_joining date,
  department_id uuid references departments(id) on delete set null,
  designation_id uuid references designations(id) on delete set null,
  role_id uuid not null references roles(id),
  reporting_manager_id uuid references employees(id) on delete set null,
  emergency_contact_name text,
  emergency_contact_phone text,
  employment_status text not null default 'active' check (employment_status in ('active','on_leave','probation','resigned','terminated','inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on employees(department_id);
create index on employees(role_id);
create index on employees(reporting_manager_id);
create index on employees(employment_status);

-- Sensitive employee data lives apart so it can be locked down separately.
create table employee_salary (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  basic_salary numeric(12,2) not null default 0,
  effective_from date not null default current_date,
  notes text,
  created_by uuid references users(id),
  created_at timestamptz not null default now()
);
create index on employee_salary(employee_id, effective_from desc);

create table employee_bank_details (
  employee_id uuid primary key references employees(id) on delete cascade,
  bank_name text,
  account_holder text,
  account_number_enc bytea,      -- pgcrypto-encrypted, written only by the backend
  account_last4 text,
  ifsc_code text,
  branch text,
  updated_at timestamptz not null default now()
);

create table employee_permissions (
  employee_id uuid not null references employees(id) on delete cascade,
  permission_id uuid not null references permissions(id) on delete cascade,
  granted boolean not null,      -- true = extra grant, false = explicit revoke
  primary key (employee_id, permission_id)
);

-- ───────────────────────── Clients & production ─────────────────────────
create sequence client_code_seq start 1001;

create table clients (
  id uuid primary key default gen_random_uuid(),
  client_code text not null unique default ('CLI-' || nextval('client_code_seq')),
  business_name text not null,
  contact_person text,
  phone text,
  whatsapp text,
  email text,
  instagram text,
  facebook text,
  business_category text,
  project_start_date date,
  project_end_date date,
  coordinator_id uuid references employees(id) on delete set null,
  monthly_package_amount numeric(12,2) not null default 0,
  payment_frequency text not null default 'monthly' check (payment_frequency in ('monthly','weekly','custom')),
  videos_per_month int not null default 0,
  videos_per_week int not null default 0,
  payment_due_day int check (payment_due_day between 1 and 31),
  collected_amount numeric(12,2) not null default 0,
  pending_amount numeric(12,2) not null default 0,
  status text not null default 'active' check (status in ('lead','active','paused','completed','cancelled')),
  notes text,
  created_by uuid references users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on clients(status);
create index on clients(coordinator_id);

create table client_attachments (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  file_name text not null,
  storage_path text not null,
  uploaded_by uuid references users(id),
  created_at timestamptz not null default now()
);
create index on client_attachments(client_id);

create table client_team_assignments (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  employee_id uuid not null references employees(id) on delete cascade,
  team text not null check (team in ('coordinator','editing','cameraman','meta')),
  assigned_at timestamptz not null default now(),
  unique (client_id, employee_id, team)
);
create index on client_team_assignments(employee_id);

create table client_projects (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  name text not null,
  period_start date,
  period_end date,
  videos_planned int not null default 0,
  status text not null default 'active',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on client_projects(client_id);

create table videos (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references client_projects(id) on delete cascade,
  client_id uuid not null references clients(id) on delete cascade,
  title text not null,
  stage text not null default 'planning' check (stage in ('planning','shoot_scheduled','shooting_in_progress','raw_footage_uploaded','editing_assigned','editing_in_progress','internal_review','client_review','changes_requested','approved','delivered')),
  editing_start_date date,
  editing_deadline date,
  editing_completed_date date,
  client_review_date date,
  expected_delivery_date date,
  delivery_date date,
  revision_count int not null default 0,
  final_video_link text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on videos(project_id);
create index on videos(client_id);
create index on videos(stage);

create table video_assignments (
  id uuid primary key default gen_random_uuid(),
  video_id uuid not null references videos(id) on delete cascade,
  employee_id uuid not null references employees(id) on delete cascade,
  role text not null check (role in ('cameraman','editor','coordinator')),
  assigned_at timestamptz not null default now(),
  unique (video_id, employee_id, role)
);

create table video_status_history (
  id uuid primary key default gen_random_uuid(),
  video_id uuid not null references videos(id) on delete cascade,
  from_stage text,
  to_stage text not null,
  changed_by uuid references users(id),
  note text,
  created_at timestamptz not null default now()
);
create index on video_status_history(video_id, created_at);

create table shoot_schedules (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  project_id uuid references client_projects(id) on delete set null,
  cameraman_id uuid references employees(id) on delete set null,
  shoot_date date not null,
  location text,
  description text,
  planned_videos int not null default 0,
  actual_videos int not null default 0,
  status text not null default 'scheduled',
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on shoot_schedules(shoot_date);

create table video_uploads (
  id uuid primary key default gen_random_uuid(),
  shoot_id uuid references shoot_schedules(id) on delete set null,
  video_id uuid references videos(id) on delete set null,
  file_name text not null,
  storage_link text,
  uploaded_by uuid references users(id),
  uploaded_at timestamptz not null default now()
);

create table meta_campaigns (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  assigned_employee_id uuid references employees(id) on delete set null,
  meta_business_ref text,
  name text not null,
  start_date date,
  end_date date,
  ad_budget numeric(12,2) not null default 0,   -- ad spend, kept apart from agency fees
  status text not null default 'planned',
  reach bigint default 0,
  impressions bigint default 0,
  engagement bigint default 0,
  leads int default 0,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ───────────────────────── Attendance & HR ─────────────────────────
create table attendance (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  work_date date not null,
  check_in timestamptz,
  check_out timestamptz,
  worked_minutes int not null default 0,
  late_minutes int not null default 0,
  early_leave_minutes int not null default 0,
  overtime_minutes int not null default 0,
  status text not null default 'present',
  unique (employee_id, work_date)
);
create index on attendance(work_date);

create table leave_requests (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  leave_type text not null default 'casual',
  leave_date date not null,
  reason text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  decided_by uuid references users(id),
  decided_at timestamptz,
  decision_note text,
  created_at timestamptz not null default now()
);

create table permission_requests (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  request_date date not null,
  hours numeric(4,2) not null default 1,
  reason text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  decided_by uuid references users(id),
  decided_at timestamptz,
  deduction_applied boolean not null default false,
  decision_note text,
  created_at timestamptz not null default now()
);

create table overtime_records (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  work_date date not null,
  overtime_minutes int not null default 0,
  rate_per_hour numeric(8,2) not null,
  amount numeric(10,2) not null default 0,
  unique (employee_id, work_date)
);

-- ───────────────────────── Equipment ─────────────────────────
create table equipment (
  id uuid primary key default gen_random_uuid(),
  equipment_code text not null unique,
  name text not null,
  category text not null check (category in ('camera','lens','tripod','microphone','light','battery','memory_card','gimbal','accessory')),
  brand text, model text, serial_number text,
  purchase_date date, purchase_price numeric(12,2),
  condition text not null default 'good',
  status text not null default 'available' check (status in ('available','assigned','in_use','under_maintenance','damaged','lost')),
  remarks text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table equipment_assignments (
  id uuid primary key default gen_random_uuid(),
  equipment_id uuid not null references equipment(id) on delete cascade,
  employee_id uuid references employees(id) on delete set null,
  team text,
  issue_date date not null default current_date,
  expected_return_date date,
  actual_return_date date,
  damage_details text,
  created_at timestamptz not null default now()
);

create table equipment_maintenance (
  id uuid primary key default gen_random_uuid(),
  equipment_id uuid not null references equipment(id) on delete cascade,
  maintenance_date date not null default current_date,
  description text, cost numeric(12,2) default 0,
  created_at timestamptz not null default now()
);

-- ───────────────────────── Finance ─────────────────────────
create table company_bank_accounts (
  id uuid primary key default gen_random_uuid(),
  bank_name text not null,
  account_holder text not null,
  account_number_enc bytea,
  account_last4 text,
  ifsc_code text, branch text, account_type text,
  opening_balance numeric(14,2) not null default 0,
  current_balance numeric(14,2) not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table invoices (
  id uuid primary key default gen_random_uuid(),
  invoice_number text not null unique,
  client_id uuid not null references clients(id),
  project_id uuid references client_projects(id) on delete set null,
  package_amount numeric(12,2) not null default 0,
  total_amount numeric(12,2) not null,
  invoice_date date not null default current_date,
  due_date date,
  status text not null default 'pending' check (status in ('pending','partial','paid','overdue','cancelled')),
  created_at timestamptz not null default now()
);
create index on invoices(client_id);

create table client_payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references invoices(id) on delete cascade,
  amount numeric(12,2) not null,
  kind text not null default 'payment' check (kind in ('payment','advance','refund')),
  method text not null default 'bank_transfer' check (method in ('cash','bank_transfer','upi','gpay','other')),
  transaction_ref text,
  paid_on date not null default current_date,
  created_at timestamptz not null default now()
);

create table financial_transactions (
  id uuid primary key default gen_random_uuid(),
  txn_date date not null default current_date,
  description text not null,
  party_type text check (party_type in ('client','vendor','employee','other')),
  party_id uuid,
  direction text not null check (direction in ('credit','debit')),
  amount numeric(14,2) not null,
  method text not null default 'cash',
  bank_account_id uuid references company_bank_accounts(id),
  transaction_ref text,
  remarks text,
  created_by uuid references users(id),
  created_at timestamptz not null default now()
);
create index on financial_transactions(txn_date);

create table salary_deductions (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  month date not null,
  kind text not null check (kind in ('leave','permission','advance','other')),
  amount numeric(10,2) not null,
  reason text,
  approved_by uuid references users(id),
  created_at timestamptz not null default now()
);

create table salary_payments (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  month date not null,
  basic_salary numeric(12,2) not null,
  overtime_amount numeric(10,2) not null default 0,
  deductions_total numeric(10,2) not null default 0,
  net_payable numeric(12,2) not null,
  status text not null default 'pending' check (status in ('pending','paid')),
  paid_on date,
  transfer_ref text,
  unique (employee_id, month)
);

-- ───────────────────────── Platform ─────────────────────────
create table notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references users(id) on delete cascade,
  kind text not null,
  title text not null,
  body text,
  link text,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index on notifications(user_id, is_read);

create table audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references users(id) on delete set null,
  actor_email text,
  action text not null,
  entity text not null,
  entity_id text,
  before jsonb,
  after jsonb,
  ip text,
  created_at timestamptz not null default now()
);
create index on audit_logs(created_at desc);
create index on audit_logs(entity, entity_id);

create table app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

-- updated_at triggers
do $$
declare t text;
begin
  for t in select table_name from information_schema.columns
           where table_schema='public' and column_name='updated_at' and table_name <> 'app_settings'
  loop
    execute format('create trigger trg_%I_updated before update on %I for each row execute function set_updated_at()', t, t);
  end loop;
end $$;
