-- CalaFone Etapa 1. Execute em projeto Supabase dedicado, uma única vez.
begin;
create table public.cf_settings (
 singleton boolean primary key default true check(singleton),
 trial_days int not null default 7 check(trial_days between 1 and 30),
 grace_days int not null default 7 check(grace_days between 5 and 7),
 device_limit int not null default 2 check(device_limit between 1 and 10),
 replacement_hours int not null default 24 check(replacement_hours>=0),
 annual_price_cents int check(annual_price_cents>0)
);
insert into public.cf_settings(singleton) values(true);
create table public.cf_licenses (
 user_id uuid primary key references auth.users(id) on delete cascade,
 plan text not null check(plan in ('trial','annual')),
 expires_at timestamptz not null, grace_until timestamptz not null,
 device_limit int not null check(device_limit between 1 and 10),
 last_replacement_at timestamptz, replacement_approved boolean not null default false,
 created_at timestamptz not null default now(), check(grace_until>=expires_at)
);
create table public.cf_devices (
 install_id uuid primary key, user_id uuid not null references public.cf_licenses(user_id) on delete cascade,
 secret_hash text not null, verified_phone text not null, platform text not null check(platform in ('android','ios')),
 created_at timestamptz not null default now(), last_seen timestamptz not null default now(), revoked_at timestamptz
);
create index cf_devices_user_idx on public.cf_devices(user_id) where revoked_at is null;
create table public.cf_orders (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.cf_licenses(user_id) on delete cascade,
 amount_cents int not null check(amount_cents>0), currency text not null default 'BRL' check(currency='BRL'),
 status text not null default 'pending' check(status in ('pending','paid','cancelled')),
 payment_reference text unique, created_at timestamptz not null default now(), paid_at timestamptz,
 confirmed_by uuid references auth.users(id), check(status<>'paid' or (payment_reference is not null and paid_at is not null))
);
create unique index cf_one_pending_order on public.cf_orders(user_id) where status='pending';
create table public.cf_events (
 id bigint generated always as identity primary key, user_id uuid references auth.users(id) on delete set null,
 install_id uuid, kind text not null, server_at timestamptz not null default now(), details jsonb not null default '{}'
);
create table public.cf_admin_alerts (
 id bigint generated always as identity primary key, kind text not null, user_id uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(), read_at timestamptz, details jsonb not null default '{}'
);
-- Nenhuma escrita direta do cliente. O Edge verifica identidade e usa role de serviço.
do $$ declare t text; begin foreach t in array array['cf_settings','cf_licenses','cf_devices','cf_orders','cf_events','cf_admin_alerts'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('revoke all on public.%I from public, anon, authenticated',t);
 execute format('grant select, insert, update, delete on public.%I to service_role',t);
end loop; end $$;
grant usage, select on sequence public.cf_events_id_seq, public.cf_admin_alerts_id_seq to service_role;
-- Cadastro confirmado é materializado na primeira ativação; não há renovação automática de teste.
create function public.cf_activate(p_user uuid,p_phone text,p_install uuid,p_hash text,p_platform text,p_otp boolean,p_replace uuid default null)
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
create function public.cf_request_order(p_user uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
declare price int; o public.cf_orders%rowtype; begin
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select annual_price_cents into price from public.cf_settings where singleton;
 if price is null then raise exception 'Preço anual ainda não configurado pelo administrador'; end if;
 select * into o from public.cf_orders where user_id=p_user and status='pending';
 if not found then insert into public.cf_orders(user_id,amount_cents) values(p_user,price) returning * into o;
 insert into public.cf_admin_alerts(kind,user_id,details) values('purchase_requested',p_user,jsonb_build_object('order_id',o.id)); end if;
 return to_jsonb(o);
end $$;
create function public.cf_confirm_payment(p_admin uuid,p_order uuid,p_reference text) returns jsonb language plpgsql security invoker set search_path='' as $$
declare o public.cf_orders%rowtype; l public.cf_licenses%rowtype; cfg public.cf_settings%rowtype; deadline timestamptz; uid uuid; begin
 -- p_admin vem exclusivamente do Edge após getUser e verificação de app_metadata; RPC exclusiva do service_role.
 if p_admin is null then raise exception 'Acesso administrativo negado'; end if;
 if p_reference is null or length(btrim(p_reference))<4 or length(p_reference)>200 then raise exception 'Informe referência de pagamento verificada'; end if;
 select user_id into uid from public.cf_orders where id=p_order;
 if uid is null then raise exception 'Pedido não encontrado'; end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 select * into o from public.cf_orders where id=p_order for update;
 if o.status='paid' and o.payment_reference=btrim(p_reference) then return to_jsonb(o); end if;
 if o.status<>'pending' then raise exception 'Pedido não pendente'; end if;
 select * into l from public.cf_licenses where user_id=o.user_id for update;
 select * into cfg from public.cf_settings where singleton;
 deadline:=greatest(now(),case when l.plan='annual' then l.expires_at else now() end)+interval '1 year';
 update public.cf_orders set status='paid',payment_reference=btrim(p_reference),paid_at=now(),confirmed_by=p_admin where id=p_order returning * into o;
 update public.cf_licenses set plan='annual',expires_at=deadline,grace_until=deadline+make_interval(days=>cfg.grace_days) where user_id=o.user_id;
 insert into public.cf_admin_alerts(kind,user_id,details) values('payment_confirmed',o.user_id,jsonb_build_object('order_id',o.id,'amount_cents',o.amount_cents));
 insert into public.cf_events(user_id,kind,details) values(o.user_id,'payment_confirmed',jsonb_build_object('order_id',o.id));
 return to_jsonb(o);
end $$;
revoke execute on function public.cf_activate(uuid,text,uuid,text,text,boolean,uuid),public.cf_request_order(uuid),public.cf_confirm_payment(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.cf_activate(uuid,text,uuid,text,text,boolean,uuid),public.cf_request_order(uuid),public.cf_confirm_payment(uuid,uuid,text) to service_role;
commit;
