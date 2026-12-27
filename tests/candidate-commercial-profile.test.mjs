import assert from 'node:assert/strict';
let handler, mode='owner', batch=null, calls=[], rate=true;
globalThis.Deno={serve(fn){handler=fn},env:{get(k){return k==='SUPABASE_URL'?'https://fixture.example.test':k==='SUPABASE_SERVICE_ROLE_KEY'?'fixture-development-key':undefined}}};
let id='00000000-0000-0000-0000-000000000001';
const reply=(v,code=200)=>new Response(JSON.stringify(v),{status:code});
globalThis.fetch=async(url,opt={})=>{
 const path=new URL(url).pathname; const b=opt.body?JSON.parse(opt.body):undefined; calls.push({path,b});
 if(path==='/auth/v1/user'){if(mode==='invalid')return reply({},401);return reply({id,email:'fixture@example.test',email_confirmed_at:mode==='unconfirmed'?null:'2026-01-01',app_metadata:{calafone_admin:mode==='owner'}});}
 if(path.endsWith('/cf_issue_family_batch_json_candidate')){if(batch)return reply({},409);batch=b;return reply(10);}
 if(path.endsWith('/cf_family_attempt_allow_candidate'))return reply(rate);
 if(path.endsWith('/cf_claim_family_hex_candidate'))return reply({claimed:true,permanent:true});
 if(path.endsWith('/cf_profile_benefit_candidate'))return reply({active:true,permanent:true,kind:mode==='owner'?'owner':'family'});
 return reply([]);
};
// Candidate based on the observed commercial-profile route. Review against deployed source before release.
// Adds authenticated lifetime-benefit refresh and one-use family invitations; no automatic deployment.
await import('../backend/candidate-commercial-profile.ts');
const req=(body,auth='Bearer fixture')=>handler(new Request('https://fixture.example.test/functions/v1/commercial-profile',{method:'POST',headers:{authorization:auth,'content-type':'application/json'},body:JSON.stringify(body)}));
let r=await req({action:'issue_family_invites',p_owner:'ignored'});assert.equal(r.status,200);let d=await r.json();assert.equal(d.tokens.length,10);assert.equal(new Set(d.tokens).size,10);assert.equal(batch.p_owner,id);assert.equal(Object.hasOwn(batch,'p_permanent'),false);assert.equal(Object.hasOwn(batch,'p_benefit_until'),false);assert.equal(batch.p_hashes.length,10);
const expected=await Promise.all(d.tokens.map(async(token)=>Buffer.from(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(token))).toString('hex')));
assert.deepEqual(batch.p_hashes,expected);
assert.equal(JSON.stringify(calls).includes(d.tokens[0]),false);
assert.equal((await req({action:'issue_family_invites'})).status,503);
mode='family';assert.equal((await req({action:'issue_family_invites'})).status,403);
 r=await req({action:'redeem_family_invite',token:d.tokens[0],user_id:'ignored'});assert.equal(r.status,200);assert.equal((await r.json()).benefit,'lifetime');assert.equal(calls.find(c=>c.path.endsWith('cf_claim_family_hex_candidate')).b.p_user,id);
rate=false;assert.equal((await req({action:'redeem_family_invite',token:d.tokens[0]})).status,429);
mode='owner';r=await req({action:'summary'});assert.equal((await r.json()).pix_enabled,false);
mode='unconfirmed';assert.equal((await req({action:'redeem_family_invite',token:d.tokens[0]})).status,403);
mode='invalid';assert.equal((await req({action:'summary'})).status,401);
console.log('GREEN: JWT, distinct secure tokens, hashed-only DB, 10 permanent, owner-only issue, self-account redemption, rate limit, PIX visibility');
