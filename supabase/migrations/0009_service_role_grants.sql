-- The Node API connects with the service_role key. On newer Supabase projects tables created
-- from the SQL editor are NOT granted to it automatically, so every query fails with
-- "permission denied for table ...". Grant it explicitly (service_role bypasses RLS).
-- anon/authenticated are deliberately NOT granted: the app only reaches data through the API.
grant usage on schema public to service_role;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;

-- Cover tables/functions added by future migrations too.
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant all on sequences to service_role;
alter default privileges in schema public grant execute on functions to service_role;
