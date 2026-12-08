-- Phase 4: coordinator follow-ups/feedback, Meta content plan, delivery.

create table follow_ups (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  assigned_to uuid references employees(id) on delete set null,
  due_date date not null,
  note text not null,
  status text not null default 'open' check (status in ('open','done')),
  completed_at timestamptz,
  created_by uuid references users(id),
  created_at timestamptz not null default now()
);
create index on follow_ups(client_id);
create index on follow_ups(assigned_to, status, due_date);

create table client_feedback (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  video_id uuid references videos(id) on delete set null,
  feedback text not null,
  is_revision boolean not null default false,
  created_by uuid references users(id),
  created_at timestamptz not null default now()
);
create index on client_feedback(client_id, created_at desc);

create table meta_posts (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references clients(id) on delete cascade,
  campaign_id uuid references meta_campaigns(id) on delete set null,
  assigned_employee_id uuid references employees(id) on delete set null,
  platform text not null default 'instagram' check (platform in ('instagram','facebook','both')),
  title text not null,
  caption text,
  planned_date date not null,
  status text not null default 'planned' check (status in ('planned','scheduled','published','cancelled')),
  published_at timestamptz,
  post_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on meta_posts(client_id, planned_date);
create index on meta_posts(planned_date);

alter table meta_campaigns
  drop constraint if exists meta_campaigns_status_check,
  add constraint meta_campaigns_status_check check (status in ('planned','active','paused','completed','cancelled')),
  add constraint meta_campaigns_dates_check check (end_date is null or start_date is null or end_date >= start_date);
create index if not exists meta_campaigns_client_idx on meta_campaigns(client_id);

create trigger trg_meta_posts_updated before update on meta_posts for each row execute function set_updated_at();

alter table follow_ups enable row level security;
alter table client_feedback enable row level security;
alter table meta_posts enable row level security;

do $$
declare m record;
begin
  for m in select * from (values
    ('follow_ups','coordinator'), ('client_feedback','coordinator'), ('meta_posts','meta')
  ) as x(tbl, modkey)
  loop
    execute format('create policy %I_sel on %I for select using (has_perm(%L,''view''))', m.tbl, m.tbl, m.modkey);
    execute format('create policy %I_ins on %I for insert with check (has_perm(%L,''create''))', m.tbl, m.tbl, m.modkey);
    execute format('create policy %I_upd on %I for update using (has_perm(%L,''edit'')) with check (has_perm(%L,''edit''))', m.tbl, m.tbl, m.modkey, m.modkey);
    execute format('create policy %I_del on %I for delete using (has_perm(%L,''delete''))', m.tbl, m.tbl, m.modkey);
  end loop;
end $$;

-- Delivery managers may read videos even without the videos module.
create policy videos_delivery_sel on videos for select using (has_perm('delivery','view'));
