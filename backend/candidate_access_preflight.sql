-- Candidate preflight; run before any production mutation. Returns success only for observed revision and ACL.
-- If a hash differs, stop and re-review source; do not edit this check to force deployment.
do $$
declare r record; p_oid oid;
begin
 for r in select * from (values
 ('cf_activate','de76f5088f52350121a56a39eac47db0'),
 ('cf_admin_commercial_v150','d67349dc5c030b35f6b6ca6329e5afcd'),
 ('cf_pix_prod_reserve','50ced4b39d8347fdf6e5f3a52eb86659'),
 ('cf_request_order','97fc9375c9ec0428cd88bbe8d1bbe282')
 ) expected(name,source_hash)
 loop
   select p.oid into strict p_oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname=r.name;
   if md5(pg_get_functiondef(p_oid))<>r.source_hash or
     has_function_privilege('anon',p_oid,'execute') or
     has_function_privilege('authenticated',p_oid,'execute') or
     not has_function_privilege('service_role',p_oid,'execute') then
       raise exception 'Fonte ou ACL de % mudou; revisar antes de aplicar',r.name;
   end if;
 end loop;
 if to_regclass('public.cf_owner_lifetime_candidate') is not null
 or to_regclass('public.cf_family_invites_candidate') is not null
 or to_regclass('public.cf_benefit_lease_baseline_candidate') is not null then
   raise exception 'Candidato já existe; revisar estado';
 end if;
end $$;