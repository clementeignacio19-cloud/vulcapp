-- Imita lo que Supabase ya trae, para probar las migraciones en un Postgres vacío
do $$begin create role anon;create role authenticated;create role service_role;exception when duplicate_object then null;end$$;
create schema auth;create table auth.users(id uuid primary key default gen_random_uuid(),email text,email_confirmed_at timestamptz default now());
create table auth.mfa_factors(id uuid default gen_random_uuid(),user_id uuid,status text);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('t.uid',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as $$select jsonb_build_object('email',(select email from auth.users where id=auth.uid()),'aal',coalesce(nullif(current_setting('t.aal',true),''),'aal1'))$$;
grant usage on schema auth,public to anon,authenticated,service_role;grant execute on all functions in schema auth to public;grant select on auth.users to authenticated;
