-- CANDIDATE rollback, review and run only with authorization on the exact migrated database.
-- Before this database step, stop new benefit issuance by restoring prior Edge/UI revisions, wait in-flight requests to drain.
-- Keep all records, codes hashed, revocation and cancellation audit. Never restore a cancelled payment automatically.
begin;
-- Refuse races; lock each affected user in stable order before restoring legitimate prior rights.
do $$
declare uid uuid;
begin
 for uid in (select distinct user_id from (
 select user_id from public.cf_owner_lifetime_candidate
 union all select claimed_user_id from public.cf_family_invites_candidate where claimed_user_id is not null
 union all select user_id from public.cf_benefit_lease_baseline_candidate
 ) a order by user_id)
 loop perform pg_advisory_xact_lock(hashtextextended(uid::text,0)); end loop;
 update public.cf_family_invites_candidate set revoked_at=coalesce(revoked_at,now());
 update public.cf_owner_lifetime_candidate set revoked_at=coalesce(revoked_at,now());
 for uid in select user_id from public.cf_benefit_lease_baseline_candidate order by user_id
 loop perform public.cf_refresh_benefit_candidate(uid); end loop;
end $$;
drop trigger if exists cf_no_charge_benefit_candidate on public.cf_orders;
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
 if d.install_id is null or d.revoked_at is not null or d.verified_phone<>p_phone then
  if p_otp is not true then raise exception 'Validação por SMS necessária'; end if;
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
 select annual_price_cents into price from public.cf_settings where singleton;
 if price is null then raise exception 'Preço anual ainda não configurado pelo administrador'; end if;
 select * into o from public.cf_orders where user_id=p_user and status='pending';
 if not found then insert into public.cf_orders(user_id,amount_cents) values(p_user,price) returning * into o;
 insert into public.cf_admin_alerts(kind,user_id,details) values('purchase_requested',p_user,jsonb_build_object('order_id',o.id)); end if;
 return to_jsonb(o);
end $$;

create or replace function public.cf_pix_prod_reserve(p_user uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare o public.cf_orders%rowtype; m public.cf_pix_prod_links%rowtype; price integer;
begin
 if p_user is null then raise exception 'User required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select annual_price_cents into strict price from public.cf_settings where singleton;
 select * into o from public.cf_orders where user_id=p_user and status='pending' for update;
 if not found then insert into public.cf_orders(user_id,amount_cents) values(p_user,price) returning * into o; end if;
 if o.amount_cents<>price then raise exception 'Pending order price mismatch'; end if;
 insert into public.cf_pix_prod_links(order_id) values(o.id) on conflict(order_id) do nothing;
 select * into strict m from public.cf_pix_prod_links where order_id=o.id;
 return jsonb_build_object('order_id',o.id,'amount_cents',o.amount_cents,'provider_order_id',m.provider_order_id);
end $$;
alter function public.cf_admin_commercial_v150(uuid,text,uuid,int,timestamptz,text) rename to cf_admin_commercial_disabled_candidate;
revoke execute on function public.cf_admin_commercial_disabled_candidate(uuid,text,uuid,int,timestamptz,text) from public,anon,authenticated,service_role;
alter function public.cf_admin_commercial_legacy_candidate(uuid,text,uuid,int,timestamptz,text) rename to cf_admin_commercial_v150;
revoke execute on function public.cf_admin_commercial_v150(uuid,text,uuid,int,timestamptz,text) from public,anon,authenticated,service_role;
grant execute on function public.cf_admin_commercial_v150(uuid,text,uuid,int,timestamptz,text) to service_role;
-- Disable benefit routes for service role after old profile/UI restored. New tables left intact for audit.
revoke execute on function public.cf_candidate_benefit(uuid),public.cf_profile_benefit_candidate(uuid),
 public.cf_refresh_benefit_candidate(uuid),public.cf_family_attempt_allow_candidate(uuid),
 public.cf_issue_family_batch_json_candidate(uuid,jsonb,timestamptz,int),public.cf_claim_family_hex_candidate(uuid,text) from service_role;
commit;
