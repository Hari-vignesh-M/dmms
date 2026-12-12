-- Where each punch happened: GPS position captured by the app at check-in / check-out.
-- Manual entries made by a manager have no location (all NULL).
alter table attendance
  add column if not exists check_in_lat double precision,
  add column if not exists check_in_lng double precision,
  add column if not exists check_in_accuracy_m real,
  add column if not exists check_out_lat double precision,
  add column if not exists check_out_lng double precision,
  add column if not exists check_out_accuracy_m real;

alter table attendance drop constraint if exists attendance_location_check;
alter table attendance add constraint attendance_location_check check (
  (check_in_lat is null or check_in_lat between -90 and 90) and
  (check_in_lng is null or check_in_lng between -180 and 180) and
  (check_out_lat is null or check_out_lat between -90 and 90) and
  (check_out_lng is null or check_out_lng between -180 and 180)
);

notify pgrst, 'reload schema';
