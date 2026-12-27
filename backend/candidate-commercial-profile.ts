// Candidate based on the observed commercial-profile route. Review against deployed source before release.
// Adds authenticated lifetime-benefit refresh and one-use family invitations; no automatic deployment.
Deno.serve(async(req)=>{
 const headers={"Access-Control-Allow-Origin":"https://appcarlosfranca.github.io","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json","Cache-Control":"no-store"};
 const reply=(s:number,b:object)=>new Response(JSON.stringify(b),{status:s,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return reply(405,{error:"method"});
 try{
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),auth=req.headers.get("authorization");
 if(!base||!key)return reply(503,{error:"config_missing"});
 if(!auth?.startsWith("Bearer "))return reply(401,{error:"auth_required"});
 const r=await fetch(base+"/auth/v1/user",{headers:{apikey:key,Authorization:auth},signal:AbortSignal.timeout(5000)});
 if(!r.ok)return reply(401,{error:"invalid_session"});
 const u=await r.json();
 if(!u.email_confirmed_at||!u.email||!/^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/i.test(u.id))return reply(403,{error:"verified_account_required"});
 const b=await req.json();
 const db={apikey:key,Authorization:"Bearer "+key};
 async function rpc(name:string,params:object) {
  const z=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{...db,"Content-Type":"application/json"},body:JSON.stringify(params),signal:AbortSignal.timeout(6000)});
  if(!z.ok)throw Error("rpc_failed");
  return await z.json();
 }
 async function read(path:string){const z=await fetch(base+"/rest/v1/"+path,{headers:db,signal:AbortSignal.timeout(6000)});if(!z.ok)throw Error("read_failed");return await z.json()}
 const hex=(bytes:Uint8Array)=>Array.from(bytes,n=>n.toString(16).padStart(2,"0")).join("");
 const hash=async(token:string)=>"\\x"+hex(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(token))));
 if(b.action==="issue_family_invites"){
  if(![true,"true"].includes(u.app_metadata?.calafone_admin))return reply(403,{error:"admin_only"});
  // Authorization enforced again in DB; no caller-supplied user UUID.
  const tokens=Array.from({length:10},()=>hex(crypto.getRandomValues(new Uint8Array(32))));
  const hashes=await Promise.all(tokens.map(hash));
  const inviteExpiry=new Date(Date.now()+30*24*3600*1000-60000).toISOString();
  const result=await rpc("cf_issue_family_batch_candidate",{p_owner:u.id,p_hashes:hashes,p_invite_expires:inviteExpiry,p_permanent:true,p_benefit_until:null,p_limit:2});
  if(result!==10)throw Error("issue_failed");
  // Tokens returned once only, never logged or persisted raw.
  return reply(200,{tokens,invite_expires_at:inviteExpiry,benefit:"lifetime"});
 }
 if(b.action==="redeem_family_invite"){
  if([true,"true"].includes(u.app_metadata?.calafone_admin)||typeof b.token!=="string"||!/^[a-f0-9]{64}$/.test(b.token))return reply(400,{error:"invalid_invite"});
  try{
   if(await rpc('cf_family_attempt_allow_candidate',{p_user:u.id})!==true)return reply(429,{error:'try_later'});
   const redeemed=await rpc("cf_claim_family_invite_candidate",{p_user:u.id,p_code_hash:await hash(b.token)});
   await rpc("cf_profile_benefit_candidate",{p_user:u.id});
   return reply(200,{claimed:redeemed.claimed,benefit:redeemed.permanent?"lifetime":"term"});
  }catch{return reply(409,{error:"invite_unavailable"});}
 }
 if(b.action!=="summary")return reply(400,{error:"unknown_action"});
 const benefit=await rpc("cf_profile_benefit_candidate",{p_user:u.id});
 const [licenses,orders,settings]=await Promise.all([read("cf_licenses?user_id=eq."+u.id+"&select=plan,expires_at,grace_until,created_at,device_limit"),read("cf_orders?user_id=eq."+u.id+"&select=id,amount_cents,currency,status,created_at,paid_at,cf_pix_prod_links(provider_order_id,confirmed_at)&order=created_at.desc&limit=51"),read("cf_settings?singleton=eq.true&select=annual_price_cents")]);
 return reply(200,{license:licenses[0]||null,orders:orders.slice(0,50),has_more:orders.length>50,annual_price_cents:settings[0]?.annual_price_cents??null,pix_enabled:u.app_metadata?.calafone_admin===true&&!benefit.active,benefit,server_time:new Date().toISOString()});
 }catch{return reply(503,{error:"profile_unavailable"});}
});