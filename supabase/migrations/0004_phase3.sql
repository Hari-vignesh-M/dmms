-- Phase 3: production workflow additions.
alter table videos
  add column if not exists raw_footage_link text,
  add column if not exists upload_date date,
  add column if not exists shoot_id uuid references shoot_schedules(id) on delete set null;
create index if not exists videos_shoot_idx on videos(shoot_id);

alter table shoot_schedules
  drop constraint if exists shoot_schedules_status_check,
  add constraint shoot_schedules_status_check check (status in ('scheduled','in_progress','completed','cancelled'));

alter table client_projects
  drop constraint if exists client_projects_status_check,
  add constraint client_projects_status_check check (status in ('active','on_hold','completed','cancelled'));

create index if not exists video_uploads_shoot_idx on video_uploads(shoot_id);
create index if not exists video_assignments_emp_idx on video_assignments(employee_id, role);

-- Cameramen and editors can see the work assigned to them even without broad module access.
create policy videos_assigned_sel on videos for select
  using (exists (select 1 from video_assignments va where va.video_id = videos.id and va.employee_id = current_employee_id()));
create policy shoots_own_sel on shoot_schedules for select using (cameraman_id = current_employee_id());
