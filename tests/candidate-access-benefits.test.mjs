import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const db=new PGlite();
const q=async(s,p=[])=>db.query(s,p);
const scalar=async(s,p=[])=>Object.values((await q(s,p)).rows[0])[0];
const reject=async(s,p=[],re)=>assert.rejects(q(s,p),re);
const owner='00000000-0000-0000-0000-000000000001',other='00000000-0000-0000-0000-000000000002',member='00000000-0000-0000-0000-000000000003',member2='00000000-0000-0000-0000-000000000004',unverified='00000000-0000-0000-0000-000000000005';
const h=n=>n.toString(16).padStart(64,'0');
const grant=async(u,email)=>q('select public.cf_grant_owner_lifetime_candidate($1,$2,3,$3)',[u,email,'fixture only']);
const issue=async(slot,hash=h(slot),perm=true,ownerid=owner)=>{
const sql=perm?'select public.cf_issue_family_invite_candidate($1,$2,decode($3,\'hex\'),now()+interval \'1 day\',true,null,2)':'select public.cf_issue_family_invite_candidate($1,$2,decode($3,\'hex\'),now()+interval \'1 day\',false,now()+interval \'30 days\',2)';
return q(sql,[ownerid,slot,hash]);};
const claim=async(u,hash)=>scalar('select public.cf_claim_family_invite_candidate($1,decode($2,\'hex\'))',[u,hash]);
try{
 await db.exec('create schema auth; create role anon; create role authenticated; create role service_role; create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,raw_app_meta_data jsonb);');
 await db.exec(readFileSync(new URL('../backend/schema.sql',import.meta.url),'utf8'));
 await db.exec(readFileSync(new URL('../backend/candidate_access_benefits.sql',import.meta.url),'utf8'));
 for(const [u,email,admin,confirmed] of [[owner,'owner@example.test',true,true],[other,'other@example.test',true,true],[member,'member@example.test',false,true],[member2,'second@example.test',false,true],[unverified,'unverified@example.test',false,false]]){
 await q('insert into auth.users values($1,$2,case when $3::boolean then now() end,$4::jsonb)',[u,email,confirmed,JSON.stringify({calafone_admin:admin})]);
 }
 await q("insert into public.cf_licenses(user_id,plan,expires_at,grace_until,device_limit) values($1,'trial',now()-interval '15 days',now()-interval '8 days',2),($2,'annual',now()+interval '700 days',now()+interval '707 days',2)",[owner,member]);
 await assert.rejects(grant(owner,'wrong@example.test'),/Titular administrador não confirmado/);
 await assert.rejects(grant(member,'member@example.test'),/Titular administrador não confirmado/);
 await grant(owner,'owner@example.test');await grant(owner,'owner@example.test');
 await reject('select public.cf_grant_owner_lifetime_candidate($1,$2,4,$3)',[owner,'owner@example.test','fixture only'],/Limite anterior divergente/);
 assert.equal(await scalar('select count(*)::int from public.cf_owner_lifetime_candidate'),1);
 await assert.rejects(grant(other,'other@example.test'),/titular/);
 assert.equal((await scalar('select public.cf_refresh_benefit_candidate($1)',[other])).active,false);
 assert.equal((await scalar('select public.cf_refresh_benefit_candidate($1)',[owner])).permanent,true);
 assert.equal(await scalar("select (plan='annual' and expires_at>now()+interval '364 days' and expires_at<now()+interval '366 days' and device_limit=3) from public.cf_licenses where user_id=$1",[owner]),true);
 // Família: dez slots únicos e apenas contas confirmadas sem ADM.
 await assert.rejects(issue(1,h(1),true,other),/titular confirmado/);
 const batch=async(hexes)=>scalar("select public.cf_issue_family_batch_candidate($1,array(select decode(h,'hex') from unnest($2::text[]) h),now()+interval '1 day',true,null,2)",[owner,hexes]);
 await assert.rejects(batch([h(1),h(2)]),/dez convites/);
 await assert.rejects(batch(Array.from({length:10},(_,i)=>i===5?'00':h(i+1))),/Convite inválido/);
 assert.equal(await scalar('select count(*)::int from public.cf_family_invites_candidate'),0,'lote falho reverte tudo');
 await q('begin');assert.equal(await batch(Array.from({length:10},(_,i)=>h(i+1))),10);
 assert.equal(await scalar('select count(*)::int from public.cf_family_invites_candidate where permanent and benefit_until is null'),10);
 await q('rollback');
 for(let i=1;i<=10;i++)await issue(i,h(i),i!==2);
 await assert.rejects(issue(11),/Convite inválido/);
 await assert.rejects(issue(1,h(100)),/duplicate/);
 await assert.rejects(claim(unverified,h(1)),/Conta individual não confirmada/);
 await assert.rejects(claim(other,h(1)),/Conta individual não confirmada/);
 let claimed=await claim(member,h(1));assert.equal(claimed.permanent,true);assert.equal(claimed.already_claimed,false);
 assert.equal((await claim(member,h(1))).already_claimed,true);
 await assert.rejects(claim(member2,h(1)),/indisponível/);
 await assert.rejects(claim(member,h(2)),/já recebeu/);
 assert.equal((await claim(member2,h(2))).permanent,false);
 await q("update public.cf_family_invites_candidate set invite_expires_at=now()-interval '1 second' where slot=3");
 await assert.rejects(claim(member2,h(3)),/indisponível/);
 assert.equal((await scalar('select public.cf_refresh_benefit_candidate($1)',[member2])).materialized,false);
 assert.equal((await scalar('select public.cf_refresh_benefit_candidate($1)',[member])).kind,'family');
 assert.equal(await scalar("select expires_at>now()+interval '699 days' from public.cf_licenses where user_id=$1",[member]),true);
 await reject("insert into public.cf_orders(user_id,amount_cents) values($1,3990)",[owner],/acesso gratuito/);
 await reject("insert into public.cf_orders(user_id,amount_cents) values($1,3990)",[member],/acesso gratuito/);
 // RLS e restrições efetivas de funções, sem auto-promoção.
 for(const role of ['anon','authenticated','service_role']){
 assert.equal(await scalar("select has_function_privilege($1,'public.cf_grant_owner_lifetime_candidate(uuid,text,int,text)','execute')",[role]),false);
 assert.equal(await scalar("select has_table_privilege($1,'public.cf_owner_lifetime_candidate','insert')",[role]),false);
 assert.equal(await scalar("select has_table_privilege($1,'public.cf_family_invites_candidate','select')",[role]),false);
 }
 for(const role of ['anon','authenticated'])assert.equal(await scalar("select has_function_privilege($1,'public.cf_claim_family_invite_candidate(uuid,bytea)','execute')",[role]),false);
 assert.equal(await scalar("select has_function_privilege('service_role','public.cf_claim_family_invite_candidate(uuid,bytea)','execute')"),true);
 assert.equal(await scalar("select has_function_privilege('service_role','public.cf_issue_family_invite_candidate(uuid,int,bytea,timestamptz,boolean,timestamptz,int)','execute')"),false);
 assert.equal(await scalar("select has_function_privilege('service_role','public.cf_issue_family_batch_candidate(uuid,bytea[],timestamptz,boolean,timestamptz,int)','execute')"),true);
 assert.equal(await scalar("select raw_app_meta_data->>'calafone_admin' from auth.users where id=$1",[member]),'false');
 await q('update public.cf_family_invites_candidate set revoked_at=now() where slot=1');
 assert.equal((await scalar('select public.cf_refresh_benefit_candidate($1)',[member])).active,false);
 await q('update public.cf_owner_lifetime_candidate set revoked_at=now()');
 assert.equal((await scalar('select public.cf_refresh_benefit_candidate($1)',[owner])).active,false);
 assert.equal((await scalar('select public.cf_refresh_benefit_candidate($1)',[member2])).active,false);
 console.log('GREEN: proprietário exclusivo, renovação finita, dez convites, resgate individual, prazos, idempotência, isolamento, bloqueio de pedidos, preservação de licença paga, revogação e permissões.');
}catch(e){console.error('TEST FAILURE',e.message,e.code,e.where);process.exitCode=1;}finally{await db.close();}