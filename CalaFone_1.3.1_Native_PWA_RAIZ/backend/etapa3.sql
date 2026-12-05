-- Execute after schema.sql (existing installations run only this additive migration).
begin;
create table public.cf_sync_backups (
 install_id uuid primary key references public.cf_devices(install_id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 payload jsonb not null check(octet_length(payload::text)<=500000), updated_at timestamptz not null default now()
);
alter table public.cf_sync_backups enable row level security;
revoke all on public.cf_sync_backups from public,anon,authenticated;
grant select,insert,update,delete on public.cf_sync_backups to service_role;
alter table public.cf_events add column client_event_id uuid;
create unique index cf_event_dedup on public.cf_events(install_id,client_event_id);
create function public.cf_total_revenue() returns bigint language sql security invoker set search_path='' as $$ select coalesce(sum(amount_cents),0) from public.cf_orders where status='paid' $$;
revoke execute on function public.cf_total_revenue() from public,anon,authenticated;
grant execute on function public.cf_total_revenue() to service_role;
-- Actual signup notification, separate from first activation alert. No phone/email copied.
create schema if not exists cf_private;
revoke all on schema cf_private from public,anon,authenticated;
create function cf_private.cf_signup_notice() returns trigger language plpgsql security definer set search_path='' as $$ begin insert into public.cf_admin_alerts(kind,user_id) values('signup_created',new.id); return new; end $$;
revoke execute on function cf_private.cf_signup_notice() from public,anon,authenticated;
create trigger cf_signup_notice after insert on auth.users for each row execute function cf_private.cf_signup_notice();
commit;
