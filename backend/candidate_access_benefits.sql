-- CANDIDATO: NÃO aplicar diretamente à produção. Conferir esquema e Edge Functions efetivamente implantados.
-- Benefício comercial permanente do titular, e até dez convites familiares individuais.
-- Mantém o plano annual e as datas finitas esperadas por clientes antigos.
begin;
create table public.cf_owner_lifetime_candidate (
  singleton boolean primary key default true check(singleton),
  user_id uuid not null unique references auth.users(id),
  device_limit int not null check(device_limit between 1 and 10),
  granted_at timestamptz not null default now(),
  granted_by_db_role name not null default current_user,
  reason text not null check(length(btrim(reason)) between 3 and 200),
  revoked_at timestamptz
);
create table public.cf_family_invites_candidate (
  owner_id uuid not null references public.cf_owner_lifetime_candidate(user_id),
  slot smallint not null check(slot between 1 and 10),
  code_hash bytea not null unique check(octet_length(code_hash)=32),
  invite_expires_at timestamptz not null,
  permanent boolean not null,
  benefit_until timestamptz,
  device_limit int not null check(device_limit between 1 and 10),
  issued_at timestamptz not null default now(),
  claimed_user_id uuid unique references auth.users(id),
  claimed_at timestamptz,
  revoked_at timestamptz,
  primary key(owner_id,slot),
  check((permanent and benefit_until is null) or (not permanent and benefit_until is not null)),
  check((claimed_user_id is null)=(claimed_at is null)),
  check(claimed_user_id is distinct from owner_id)
);
alter table public.cf_owner_lifetime_candidate enable row level security;
alter table public.cf_family_invites_candidate enable row level security;
revoke all on public.cf_owner_lifetime_candidate,public.cf_family_invites_candidate from public,anon,authenticated,service_role;

-- Identidade verificada: e-mail confirmado e papel ADMIN de app_metadata,
-- nunca a partir de e-mail, UUID ou papel arbitrários informados por cliente.
create function public.cf_candidate_benefit(p_user uuid)
returns table(kind text, benefit_until timestamptz, device_limit int)
language sql stable security definer set search_path='' as $$
  select 'owner'::text,null::timestamptz,g.device_limit
  from public.cf_owner_lifetime_candidate g join auth.users u on u.id=g.user_id
  where g.user_id=p_user and g.revoked_at is null and u.email_confirmed_at is not null
    and u.raw_app_meta_data->>'calafone_admin'='true'
  union all
  select 'family'::text,i.benefit_until,i.device_limit
  from public.cf_family_invites_candidate i
  join public.cf_owner_lifetime_candidate g on g.user_id=i.owner_id
  join auth.users owner on owner.id=g.user_id
  join auth.users member on member.id=i.claimed_user_id
  where i.claimed_user_id=p_user and i.revoked_at is null and g.revoked_at is null
    and owner.email_confirmed_at is not null and owner.raw_app_meta_data->>'calafone_admin'='true'
    and member.email_confirmed_at is not null
    and coalesce(member.raw_app_meta_data->>'calafone_admin','false')<>'true'
    and (i.permanent or i.benefit_until>now());
$$;

-- Somente o operador legítimo do banco, após confirmar UUID + e-mail do administrador titular.
-- O papel service_role não recebe EXECUTE. Não há promoção de usuários a administradores.
create function public.cf_grant_owner_lifetime_candidate(p_user uuid,p_confirmed_email text,p_limit int,p_reason text)
returns void
language plpgsql security invoker set search_path='' as $$
declare existing uuid; existing_limit int;
begin
 if p_user is null or p_confirmed_email is null or p_limit is null or p_limit not between 1 and 10
    or p_reason is null or length(btrim(p_reason)) not between 3 and 200 then
   raise exception 'Concessão inválida';
 end if;
 if not exists(select 1 from auth.users u where u.id=p_user and lower(u.email)=lower(btrim(p_confirmed_email))
    and u.email_confirmed_at is not null and u.raw_app_meta_data->>'calafone_admin'='true') then
   raise exception 'Titular administrador não confirmado';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 if exists(select 1 from public.cf_orders where user_id=p_user and status='pending') then
   raise exception 'Concilie o pedido pendente antes da cortesia';
 end if;
 insert into public.cf_owner_lifetime_candidate(user_id,device_limit,reason) values (p_user,p_limit,btrim(p_reason))
 on conflict(singleton) do nothing;
 select user_id,device_limit into existing,existing_limit from public.cf_owner_lifetime_candidate where singleton and revoked_at is null;
 if existing is distinct from p_user then raise exception 'Já existe ou foi revogado um titular; revisão necessária'; end if;
 if existing_limit is distinct from p_limit then raise exception 'Limite anterior divergente; revisão administrativa necessária'; end if;
end $$;

-- Serviço autenticado deve repassar o UUID real do getUser() ao emitir convites.
-- Código: 256 bits aleatórios, entregue uma vez, nunca armazenado em texto. O hash SHA-256 é o parâmetro.
-- Duracao gratuita permanente deve ser escolhida expressamente. Sem default e sem renovação automática de duração.
create function public.cf_issue_family_invite_candidate(p_owner uuid,p_slot int,p_code_hash bytea,
 p_invite_expires timestamptz,p_permanent boolean,p_benefit_until timestamptz,p_limit int)
returns void
language plpgsql security definer set search_path='' as $$
begin
 if p_slot is null or p_slot not between 1 and 10 or p_code_hash is null or octet_length(p_code_hash)<>32
    or p_invite_expires is null or p_invite_expires<=now() or p_invite_expires>now()+interval '30 days'
    or p_permanent is null or (p_permanent and p_benefit_until is not null)
    or (not p_permanent and (p_benefit_until is null or p_benefit_until<=p_invite_expires))
    or p_limit is null or p_limit not between 1 and 10 then raise exception 'Convite inválido'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_owner::text,0));
 if not exists(select 1 from public.cf_candidate_benefit(p_owner) b where b.kind='owner') then
   raise exception 'Acesso exclusivo do titular confirmado';
 end if;
 insert into public.cf_family_invites_candidate(owner_id,slot,code_hash,invite_expires_at,permanent,benefit_until,device_limit)
 values(p_owner,p_slot,p_code_hash,p_invite_expires,p_permanent,p_benefit_until,p_limit);
end $$;

-- Lote exatamente de dez convites: todas as inserções na mesma transação, ou nenhuma.
-- Não expõe códigos; o chamador guarda em memória os textos gerados até a confirmação.
create function public.cf_issue_family_batch_candidate(p_owner uuid,p_hashes bytea[],
 p_invite_expires timestamptz,p_permanent boolean,p_benefit_until timestamptz,p_limit int)
returns int
language plpgsql security definer set search_path='' as $$
declare idx int;
begin
 if p_hashes is null or array_ndims(p_hashes)<>1 or array_lower(p_hashes,1)<>1 or cardinality(p_hashes)<>10
    or (select count(distinct h) from unnest(p_hashes) as h)<>10 then
   raise exception 'O lote exige dez convites distintos';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_owner::text,0));
 for idx in 1..10 loop
   perform public.cf_issue_family_invite_candidate(p_owner,idx,p_hashes[idx],
     p_invite_expires,p_permanent,p_benefit_until,p_limit);
 end loop;
 return 10;
end $$;

-- O familiar cria/valida sua própria conta pelo fluxo normal. Não cria auth.users, senhas ou papel.
-- Serviço deve usar UUID real obtido por getUser(); não aceitar um alvo do corpo da requisição.
create function public.cf_claim_family_invite_candidate(p_user uuid,p_code_hash bytea)
returns jsonb
language plpgsql security definer set search_path='' as $$
declare i public.cf_family_invites_candidate%rowtype;
begin
 if not exists(select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null
    and coalesce(u.raw_app_meta_data->>'calafone_admin','false')<>'true') then raise exception 'Conta individual não confirmada'; end if;
 if p_code_hash is null or octet_length(p_code_hash)<>32 then raise exception 'Convite inválido ou indisponível'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select * into i from public.cf_family_invites_candidate where code_hash=p_code_hash for update;
 if not found or i.revoked_at is not null
    or not exists(select 1 from public.cf_candidate_benefit(i.owner_id) b where b.kind='owner')
    or (not i.permanent and i.benefit_until<=now())
    or (i.claimed_user_id is null and i.invite_expires_at<=now())
    or (i.claimed_user_id is not null and i.claimed_user_id<>p_user) then raise exception 'Convite inválido ou indisponível'; end if;
 if i.claimed_user_id=p_user then return jsonb_build_object('claimed',true,'already_claimed',true,'permanent',i.permanent,'benefit_until',i.benefit_until); end if;
 if exists(select 1 from public.cf_family_invites_candidate where claimed_user_id=p_user) then
   raise exception 'Conta já recebeu um convite familiar';
 end if;
 if exists(select 1 from public.cf_orders where user_id=p_user and status='pending') then
   raise exception 'Concilie o pedido pendente antes da cortesia';
 end if;
 update public.cf_family_invites_candidate set claimed_user_id=p_user,claimed_at=now() where owner_id=i.owner_id and slot=i.slot;
 return jsonb_build_object('claimed',true,'already_claimed',false,'permanent',i.permanent,'benefit_until',i.benefit_until);
end $$;

-- Chamar somente dentro da ativação/revalidação autorizada, após as verificações de dispositivo,
-- antes de assinar o lease (não contorna credenciais, limite de dispositivos, OTP/e-mail).
-- A concessão do titular não expira; a autorização técnica continua finita, renovável sem cobrança.
-- Não cria licença se o fluxo oficial ainda não a materializou. Não encurta direitos pagos.
create function public.cf_refresh_benefit_candidate(p_user uuid)
returns jsonb
language plpgsql security definer set search_path='' as $$
declare b record; l public.cf_licenses%rowtype; cfg public.cf_settings%rowtype; deadline timestamptz;
begin
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
 select * into b from public.cf_candidate_benefit(p_user);
 if not found then return jsonb_build_object('active',false,'materialized',false); end if;
 select * into l from public.cf_licenses where user_id=p_user for update;
 if not found then return jsonb_build_object('active',true,'materialized',false,'kind',b.kind,'permanent',b.benefit_until is null); end if;
 select * into cfg from public.cf_settings where singleton;
 if not found then raise exception 'Configuração de licença indisponível'; end if;
 deadline:=greatest(l.expires_at,least(now()+interval '365 days',coalesce(b.benefit_until,'infinity'::timestamptz)));
 update public.cf_licenses set plan='annual',expires_at=deadline,
 grace_until=greatest(l.grace_until,deadline+make_interval(days=>cfg.grace_days)),
 device_limit=greatest(l.device_limit,b.device_limit) where user_id=p_user;
 return jsonb_build_object('active',true,'materialized',true,'kind',b.kind,'permanent',b.benefit_until is null,'benefit_until',b.benefit_until);
end $$;

-- Defesa adicional. Bloqueia NOVOS pedidos; conciliar pedidos existentes antes da concessão.
-- A Edge de pagamentos também precisa verificar o benefício ANTES de solicitar PIX externo.
create function public.cf_no_charge_benefit_candidate() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended(new.user_id::text,0));
 if exists(select 1 from public.cf_candidate_benefit(new.user_id)) then raise exception 'Conta possui acesso gratuito'; end if;
 return new;
end $$;
create trigger cf_no_charge_benefit_candidate before insert on public.cf_orders for each row execute function public.cf_no_charge_benefit_candidate();

revoke execute on function public.cf_candidate_benefit(uuid),
 public.cf_grant_owner_lifetime_candidate(uuid,text,int,text),
 public.cf_issue_family_invite_candidate(uuid,int,bytea,timestamptz,boolean,timestamptz,int),
 public.cf_issue_family_batch_candidate(uuid,bytea[],timestamptz,boolean,timestamptz,int),
 public.cf_claim_family_invite_candidate(uuid,bytea),
 public.cf_refresh_benefit_candidate(uuid),
 public.cf_no_charge_benefit_candidate() from public,anon,authenticated,service_role;
grant execute on function public.cf_candidate_benefit(uuid),
 public.cf_issue_family_batch_candidate(uuid,bytea[],timestamptz,boolean,timestamptz,int),
 public.cf_claim_family_invite_candidate(uuid,bytea),
 public.cf_refresh_benefit_candidate(uuid) to service_role;
commit;