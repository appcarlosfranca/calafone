-- REVIEW ONLY; follow the candidate migration in isolated staging, not production.
begin;
create table public.cf_benefit_lease_baseline_candidate (
 user_id uuid primary key references auth.users(id),
 plan text not null,
 expires_at timestamptz not null,
 grace_until timestamptz not null,
 device_limit int not null
);
alter table public.cf_benefit_lease_baseline_candidate enable row level security;
revoke all on public.cf_benefit_lease_baseline_candidate from public,anon,authenticated,service_role;
-- Snapshot authentic pre-benefit entitlement. On revocation restore it rather than keep a free signed term online.
create or replace function public.cf_refresh_benefit_candidate(p_user uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare b record; l public.cf_licenses%rowtype; cfg public.cf_settings%rowtype; base public.cf_benefit_lease_baseline_candidate%rowtype; deadline timestamptz;
begin
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select * into b from public.cf_candidate_benefit(p_user);
 if not found then
   select * into base from public.cf_benefit_lease_baseline_candidate where user_id=p_user for update;
   if found then
     update public.cf_licenses set plan=base.plan,expires_at=base.expires_at,grace_until=base.grace_until,device_limit=base.device_limit where user_id=p_user;
     delete from public.cf_benefit_lease_baseline_candidate where user_id=p_user;
   end if;
   return jsonb_build_object('active',false,'materialized',false);
 end if;
 select * into l from public.cf_licenses where user_id=p_user for update;
 if not found then return jsonb_build_object('active',true,'materialized',false,'kind',b.kind,'permanent',b.benefit_until is null); end if;
 select * into cfg from public.cf_settings where singleton;
 if not found then raise exception 'Configuração de licença indisponível'; end if;
 insert into public.cf_benefit_lease_baseline_candidate values(l.user_id,l.plan,l.expires_at,l.grace_until,l.device_limit) on conflict(user_id) do nothing;
 deadline:=greatest(l.expires_at,least(now()+interval '365 days',coalesce(b.benefit_until,'infinity'::timestamptz)));
 update public.cf_licenses set plan='annual',expires_at=deadline,
 grace_until=greatest(l.grace_until,deadline+make_interval(days=>cfg.grace_days)),
 device_limit=greatest(l.device_limit,b.device_limit) where user_id=p_user;
 return jsonb_build_object('active',true,'materialized',true,'kind',b.kind,'permanent',b.benefit_until is null,'benefit_until',b.benefit_until);
end $$;
-- Web profile already verifies real JWT and confirmed email. Materialize only a free benefit, never start a trial for an unrelated account.
create function public.cf_profile_benefit_candidate(p_user uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg public.cf_settings%rowtype; ts timestamptz:=now(); b record;
begin
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 if not exists(select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null) then raise exception 'Conta individual não confirmada'; end if;
 select * into b from public.cf_candidate_benefit(p_user);
 if found and not exists(select 1 from public.cf_licenses where user_id=p_user) then
   select * into strict cfg from public.cf_settings where singleton;
   -- No previously paid license or trial exists. Keep a normal 7-day baseline for compatibility, not a free paid order.
   insert into public.cf_licenses(user_id,plan,expires_at,grace_until,device_limit) values(p_user,'trial',ts+make_interval(days=>cfg.trial_days),ts+make_interval(days=>cfg.trial_days+cfg.grace_days),cfg.device_limit);
   insert into public.cf_admin_alerts(kind,user_id) values('new_account',p_user);
 end if;
 return public.cf_refresh_benefit_candidate(p_user);
end $$;
revoke execute on function public.cf_profile_benefit_candidate(uuid) from public,anon,authenticated,service_role;
grant execute on function public.cf_profile_benefit_candidate(uuid) to service_role;
create or replace function public.cf_activate(p_user uuid,p_phone text,p_install uuid,p_hash text,p_platform text,p_otp boolean,p_replace uuid default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare cfg public.cf_settings%rowtype; l public.cf_licenses%rowtype; d public.cf_devices%rowtype; n int; ts timestamptz:=now(); fresh boolean:=false;
begin
 if p_user is null or p_phone is null or p_phone='' or p_install is null or p_hash is null or length(p_hash)<>64 or p_platform not in ('android','ios') then raise exception 'Dados de ativação inválidos'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select * into cfg from public.cf_settings where singleton;
 select * into l from public.cf_licenses where user_id=p_user for update;
 if not found then
  if p_otp is not true then raise exception 'Validação por SMS necessária'; end if;
  insert into public.cf_licenses(user_id,plan,expires_at,grace_until,device_limit) values(p_user,'trial',ts+make_interval(days=>cfg.trial_days),ts+make_interval(days=>cfg.trial_days+cfg.grace_days),cfg.device_limit) returning * into l;
  insert into public.cf_admin_alerts(kind,user_id) values('new_account',p_user);
 end if;
 select * into d from public.cf_devices where install_id=p_install for update;
 if found and d.user_id<>p_user then raise exception 'Instalação vinculada a outra conta; solicite suporte'; end if;
 if d.install_id is not null and d.secret_hash<>p_hash then raise exception 'Credencial de instalação inválida'; end if;
 if d.revoked_at is not null and p_otp is not true then raise exception 'Instalação revogada'; end if;
 if (d.install_id is null or d.revoked_at is not null or d.verified_phone<>p_phone) and p_otp is not true then raise exception 'Validação por SMS necessária'; end if;
 -- Auth + installation proof has been validated; refresh before enforcing capacity/signing.
 perform public.cf_refresh_benefit_candidate(p_user);
 select * into strict l from public.cf_licenses where user_id=p_user for update;
 if d.install_id is null or d.revoked_at is not null or d.verified_phone<>p_phone then
  select count(*) into n from public.cf_devices where user_id=p_user and revoked_at is null;
  if d.install_id is not null and d.revoked_at is null then n:=n-1; end if;
  if p_replace is not null then
   if p_replace=p_install then raise exception 'Selecione outro aparelho'; end if;
   if not l.replacement_approved and l.last_replacement_at is not null and ts<l.last_replacement_at+make_interval(hours=>cfg.replacement_hours) then raise exception 'Troca em intervalo de segurança; solicite liberação administrativa'; end if;
   update public.cf_devices set revoked_at=ts where user_id=p_user and install_id=p_replace and revoked_at is null;
   if not found then raise exception 'Aparelho anterior não encontrado'; end if;
   n:=n-1;
   update public.cf_licenses set last_replacement_at=ts,replacement_approved=false where user_id=p_user;
   insert into public.cf_events(user_id,install_id,kind,details) values(p_user,p_install,'device_replaced',jsonb_build_object('old_install_id',p_replace));
  end if;
  if n>=l.device_limit then raise exception 'Limite de aparelhos atingido; selecione um aparelho para substituir'; end if;
  insert into public.cf_devices(install_id,user_id,secret_hash,verified_phone,platform) values(p_install,p_user,p_hash,p_phone,p_platform)
   on conflict(install_id) do update set verified_phone=excluded.verified_phone, revoked_at=null,last_seen=ts
   where cf_devices.user_id=p_user and cf_devices.secret_hash=p_hash;
  if not found then raise exception 'Credencial de instalação inválida'; end if;
  fresh:=true;
  insert into public.cf_admin_alerts(kind,user_id,details) values('device_activated',p_user,jsonb_build_object('install_id',p_install,'platform',p_platform));
 else
  if p_replace is not null then raise exception 'Instalação já ativa'; end if;
  update public.cf_devices set last_seen=ts where install_id=p_install;
 end if;
 insert into public.cf_events(user_id,install_id,kind) values(p_user,p_install,case when fresh then 'activation' else 'license_refresh' end);
 return jsonb_build_object('v',1,'user_id',p_user,'install_id',p_install,'plan',l.plan,'issued_at',ts,'expires_at',l.expires_at,'grace_until',l.grace_until);
end $$;
create or replace function public.cf_request_order(p_user uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
declare price int; o public.cf_orders%rowtype; begin
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 perform public.cf_refresh_benefit_candidate(p_user);
 if exists(select 1 from public.cf_candidate_benefit(p_user)) then raise exception 'Conta possui acesso gratuito'; end if;
 select annual_price_cents into price from public.cf_settings where singleton;
 if price is null then raise exception 'Preço anual ainda não configurado pelo administrador'; end if;
 select * into o from public.cf_orders where user_id=p_user and status='pending';
 if not found then insert into public.cf_orders(user_id,amount_cents) values(p_user,price) returning * into o;
 insert into public.cf_admin_alerts(kind,user_id,details) values('purchase_requested',p_user,jsonb_build_object('order_id',o.id)); end if;
 return to_jsonb(o);
end $$;
-- PIX reserve is called before the production provider POST. Keep exact response fields.
create or replace function public.cf_pix_prod_reserve(p_user uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare o public.cf_orders%rowtype; m public.cf_pix_prod_links%rowtype; price integer;
begin
 if p_user is null then raise exception 'User required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 perform public.cf_refresh_benefit_candidate(p_user);
 if exists(select 1 from public.cf_candidate_benefit(p_user)) then raise exception 'Conta possui acesso gratuito'; end if;
 select annual_price_cents into strict price from public.cf_settings where singleton;
 select * into o from public.cf_orders where user_id=p_user and status='pending' for update;
 if not found then insert into public.cf_orders(user_id,amount_cents) values(p_user,price) returning * into o; end if;
 if o.amount_cents<>price then raise exception 'Pending order price mismatch'; end if;
 insert into public.cf_pix_prod_links(order_id) values(o.id) on conflict(order_id) do nothing;
 select * into strict m from public.cf_pix_prod_links where order_id=o.id;
 return jsonb_build_object('order_id',o.id,'amount_cents',o.amount_cents,'provider_order_id',m.provider_order_id);
end $$;
-- Legacy manual courtesy: reject while a permanent benefit is active to protect the preserved baseline.
-- Rename old function and make it private to a carefully scoped authenticated server wrapper.
alter function public.cf_admin_commercial_v150(uuid,text,uuid,int,timestamptz,text) rename to cf_admin_commercial_legacy_candidate;
revoke execute on function public.cf_admin_commercial_legacy_candidate(uuid,text,uuid,int,timestamptz,text) from public,anon,authenticated,service_role;
create function public.cf_admin_commercial_v150(p_admin uuid,p_action text,p_target uuid default null,p_cents int default null,p_until timestamptz default null,p_reason text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from auth.users where id=p_admin and email_confirmed_at is not null and raw_app_meta_data->>'calafone_admin'='true') then raise exception 'Acesso administrativo negado'; end if;
 if p_action='grant_courtesy' and p_target is not null then
  perform pg_advisory_xact_lock(hashtextextended(p_target::text,0));
  perform public.cf_refresh_benefit_candidate(p_target);
  if exists(select 1 from public.cf_candidate_benefit(p_target)) then raise exception 'Conta possui acesso gratuito'; end if;
 end if;
 return public.cf_admin_commercial_legacy_candidate(p_admin,p_action,p_target,p_cents,p_until,p_reason);
end $$;
revoke execute on function public.cf_activate(uuid,text,uuid,text,text,boolean,uuid),public.cf_request_order(uuid),public.cf_pix_prod_reserve(uuid),public.cf_admin_commercial_v150(uuid,text,uuid,int,timestamptz,text) from public,anon,authenticated,service_role;
grant execute on function public.cf_activate(uuid,text,uuid,text,text,boolean,uuid),public.cf_request_order(uuid),public.cf_pix_prod_reserve(uuid),public.cf_admin_commercial_v150(uuid,text,uuid,int,timestamptz,text) to service_role;
-- Fail-closed rate limiter for verified individual accounts; separate committed RPC so rejected claims count.
create table public.cf_family_attempt_candidate (
 user_id uuid primary key references auth.users(id),
 window_start timestamptz not null default now(),
 attempts int not null check(attempts between 1 and 10)
);
alter table public.cf_family_attempt_candidate enable row level security;
revoke all on public.cf_family_attempt_candidate from public,anon,authenticated,service_role;
create function public.cf_family_attempt_allow_candidate(p_user uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare r public.cf_family_attempt_candidate%rowtype;
begin
 if not exists(select 1 from auth.users where id=p_user and email_confirmed_at is not null and coalesce(raw_app_meta_data->>'calafone_admin','false')<>'true') then return false; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select * into r from public.cf_family_attempt_candidate where user_id=p_user for update;
 if not found then insert into public.cf_family_attempt_candidate(user_id,attempts) values(p_user,1); return true; end if;
 if r.window_start<=now()-interval '10 minutes' then update public.cf_family_attempt_candidate set window_start=now(),attempts=1 where user_id=p_user;return true; end if;
 if r.attempts>=10 then return false; end if;
 update public.cf_family_attempt_candidate set attempts=attempts+1 where user_id=p_user;
 return true;
end $$;
revoke execute on function public.cf_family_attempt_allow_candidate(uuid) from public,anon,authenticated,service_role;
grant execute on function public.cf_family_attempt_allow_candidate(uuid) to service_role;
-- Transport-safe JSON/hex RPC boundary so clients never send PostgreSQL bytea[] literals.
create function public.cf_issue_family_batch_json_candidate(p_owner uuid,p_hashes jsonb,p_invite_expires timestamptz,p_limit int)
returns int language plpgsql security definer set search_path='' as $$
declare hs bytea[];
begin
 if p_hashes is null or jsonb_typeof(p_hashes)<>'array' then raise exception 'O lote exige dez convites distintos'; end if;
 if jsonb_array_length(p_hashes)<>10 or exists(select 1 from jsonb_array_elements(p_hashes) j where jsonb_typeof(j)<>'string' or (j#>>'{}')!~'^[a-f0-9]{64}$') then raise exception 'O lote exige dez convites distintos'; end if;
 select array_agg(decode(value,'hex') order by ordinality) into hs from jsonb_array_elements_text(p_hashes) with ordinality;
 return public.cf_issue_family_batch_candidate(p_owner,hs,p_invite_expires,true,null,p_limit);
end $$;
create function public.cf_claim_family_hex_candidate(p_user uuid,p_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if p_hash is null or p_hash!~'^[a-f0-9]{64}$' then raise exception 'Convite inválido ou indisponível'; end if;
 return public.cf_claim_family_invite_candidate(p_user,decode(p_hash,'hex'));
end $$;
revoke execute on function public.cf_issue_family_batch_candidate(uuid,bytea[],timestamptz,boolean,timestamptz,int),public.cf_claim_family_invite_candidate(uuid,bytea) from service_role;
revoke execute on function public.cf_issue_family_batch_json_candidate(uuid,jsonb,timestamptz,int),public.cf_claim_family_hex_candidate(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.cf_issue_family_batch_json_candidate(uuid,jsonb,timestamptz,int),public.cf_claim_family_hex_candidate(uuid,text) to service_role;
-- OPTIONAL admin operation; only run after the owner confirms the specific local order was never paid
-- and authorizes cancellation. No deletion, no provider call. Whole cancellation + grant transaction is atomic.
create function public.cf_cancel_unlinked_and_grant_owner_candidate(p_user uuid,p_email text,p_order uuid,p_limit int,p_reason text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare o public.cf_orders%rowtype;
begin
 if p_order is null or p_reason is null or length(btrim(p_reason)) not between 3 and 200 then raise exception 'Conciliação inválida'; end if;
 if not exists(select 1 from auth.users u where u.id=p_user and lower(u.email)=lower(btrim(p_email)) and u.email_confirmed_at is not null and u.raw_app_meta_data->>'calafone_admin'='true') then raise exception 'Titular administrador não confirmado'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select * into o from public.cf_orders where id=p_order and user_id=p_user for update;
 if not found or o.status<>'pending' or o.payment_reference is not null or o.paid_at is not null or o.confirmed_by is not null or exists(select 1 from public.cf_pix_prod_links where order_id=p_order) then raise exception 'Pedido vinculado ou com indício de pagamento; conciliar externamente'; end if;
 if exists(select 1 from public.cf_orders where user_id=p_user and status='pending' and id<>p_order) then raise exception 'Há outros pedidos pendentes'; end if;
 update public.cf_orders set status='cancelled' where id=p_order;
 insert into public.cf_events(user_id,kind,details) values(p_user,'admin_unlinked_order_cancelled',jsonb_build_object('order_id',p_order,'previous_status','pending','new_status','cancelled','reason',btrim(p_reason)));
 perform public.cf_grant_owner_lifetime_candidate(p_user,p_email,p_limit,p_reason);
 return public.cf_profile_benefit_candidate(p_user);
end $$;
revoke execute on function public.cf_cancel_unlinked_and_grant_owner_candidate(uuid,text,uuid,int,text) from public,anon,authenticated,service_role;
commit;
