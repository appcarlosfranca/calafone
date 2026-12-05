import {createClient} from 'npm:@supabase/supabase-js@2.89.0';
import {ed25519} from 'npm:@noble/curves@1.9.7/ed25519';
const env=(k:string)=>{const v=Deno.env.get(k);if(!v)throw Error('Configuração de servidor incompleta');return v;};
const corsHeaders = {
  'Access-Control-Allow-Origin': 'https://appcarlosfranca.github.io',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Max-Age': '86400'
};
const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:{...corsHeaders,'Content-Type':'application/json','Cache-Control':'no-store'}});
const b64=(bytes:Uint8Array)=>btoa(String.fromCharCode(...bytes)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
const uuid=(v:unknown)=>typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const hex=(a:Uint8Array)=>Array.from(a,x=>x.toString(16).padStart(2,'0')).join('');
const unwrap=<T>(r:{data:T,error:unknown}):T=>{if(r.error)throw r.error;return r.data;};
Deno.serve(async(req)=>{
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:corsHeaders});
 if(req.method!=='POST')return reply({error:'Método não permitido'},405);
 try{
  const url=env('SUPABASE_URL'), anon=env('SUPABASE_ANON_KEY'), service=env('SUPABASE_SERVICE_ROLE_KEY');
  const x=await req.json();const action=x.action;
  const token=req.headers.get('Authorization')?.replace(/^Bearer /i,'');
  const options={auth:{persistSession:false,autoRefreshToken:false}};
  const auth=createClient(url,anon,options), db=createClient(url,service,options);
  if(action==='price'){const c=unwrap(await db.from('cf_settings').select('annual_price_cents,trial_days,grace_days,device_limit').single());return reply(c);}
  if(!token)return reply({error:'Autenticação necessária'},401);
  const {data:{user},error}=await auth.auth.getUser(token);if(error||!user)return reply({error:'Sessão inválida'},401);
  if(['audit_batch','sync_push','sync_pull'].includes(action)){
   if(!uuid(x.install_id)||typeof x.secret!=='string'||!/^[a-f0-9]{64}$/i.test(x.secret))return reply({error:'Instalação inválida'},400);
   const hash=hex(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(x.secret))));
   const device=unwrap(await db.from('cf_devices').select('install_id').eq('install_id',x.install_id).eq('user_id',user.id).eq('secret_hash',hash).is('revoked_at',null).maybeSingle());
   if(!device)return reply({error:'Instalação revogada ou não autorizada'},403);
   if(action==='audit_batch'){
    if(!Array.isArray(x.events)||x.events.length>100)return reply({error:'Lote inválido'},400);
    const rows=[];for(const e of x.events){if(!uuid(e.id)||!Number.isSafeInteger(e.at)||e.at<0||e.at>8640000000000000||!['heartbeat','settings_changed','mode_changed','temporary_changed','screening_response'].includes(e.kind))return reply({error:'Evento inválido'},400);
     const d=e.details??{};const details:Record<string,unknown>={client_at:new Date(e.at).toISOString()};for(const k of ['enabled','licensed','contacts','role','batteryExempt'])if(typeof d[k]==='boolean')details[k]=d[k];if(typeof d.mode==='string'&&/^[a-zA-Z0-9_-]{1,64}$/.test(d.mode))details.mode=d.mode;if(typeof d.decision==='string'&&['BLOCK','CONTACT','VIP','INSISTENCE','TEMPORARY','RECENT_RETURN','EMERGENCY','DISABLED','NO_LICENSE','UNKNOWN_ID','CACHE_UNAVAILABLE','DENY_LIST','ALLOW_LIST','FILTER','ABUSE'].includes(d.decision))details.decision=d.decision;
     rows.push({install_id:x.install_id,user_id:user.id,client_event_id:e.id,kind:e.kind,details});}
    if(rows.length)unwrap(await db.from('cf_events').upsert(rows,{onConflict:'install_id,client_event_id',ignoreDuplicates:true}));
    return reply({acked:x.events.map((e:{id:string})=>e.id)});
   }
   if(action==='sync_push'){
    if(!x.payload||x.payload.version!==1||!Array.isArray(x.payload.operations?.profiles)||!Array.isArray(x.payload.log)||new TextEncoder().encode(JSON.stringify(x.payload)).length>450000)return reply({error:'Backup inválido'},400);
    unwrap(await db.from('cf_sync_backups').upsert({install_id:x.install_id,user_id:user.id,payload:x.payload,updated_at:new Date().toISOString()}));return reply({ok:true});
   }
   return reply(unwrap(await db.from('cf_sync_backups').select('install_id,payload,updated_at').eq('user_id',user.id).limit(10)));
  }
  if(action==='devices'){return reply(unwrap(await db.from('cf_devices').select('install_id,platform,created_at,last_seen').eq('user_id',user.id).is('revoked_at',null)));}
  if(action==='order'){return reply(unwrap(await db.rpc('cf_request_order',{p_user:user.id})));}
  if(action==='admin'||action==='confirm_payment'||action==='approve_replacement'||action==='mark_alert'){
   if(user.app_metadata?.calafone_admin!==true&&user.app_metadata?.calafone_admin!=='true')return reply({error:'Acesso administrativo negado'},403);
   if(action==='confirm_payment'){if(!uuid(x.order_id))throw Error('Pedido inválido');return reply(unwrap(await db.rpc('cf_confirm_payment',{p_admin:user.id,p_order:x.order_id,p_reference:x.reference})));}
   if(action==='approve_replacement'){if(!uuid(x.user_id))throw Error('Usuário inválido');return reply(unwrap(await db.from('cf_licenses').update({replacement_approved:true}).eq('user_id',x.user_id).select('user_id').single()));}
   if(action==='mark_alert'){if(!Number.isSafeInteger(x.alert_id))throw Error('Alerta inválido');return reply(unwrap(await db.from('cf_admin_alerts').update({read_at:new Date().toISOString()}).eq('id',x.alert_id).select('id').single()));}
   const [licenses,devices,orders,alerts,events]=await Promise.all([
    db.from('cf_licenses').select('*',{count:'exact'}).order('created_at',{ascending:false}).limit(50),
    db.from('cf_devices').select('install_id,user_id,platform,last_seen',{count:'exact'}).is('revoked_at',null).limit(50),
    db.from('cf_orders').select('*',{count:'exact'}).order('created_at',{ascending:false}).limit(50),
    db.from('cf_admin_alerts').select('*',{count:'exact'}).is('read_at',null).order('created_at',{ascending:false}).limit(50),
    db.from('cf_events').select('*').order('server_at',{ascending:false}).limit(50)]);
   for(const a of [licenses,devices,orders,alerts,events])if(a.error)throw a.error;
   const revenue=unwrap(await db.rpc('cf_total_revenue'));
   return reply({revenue_cents:revenue,users:licenses.count,devices:devices.count,orders:orders.data,alerts:alerts.data,events:events.data});
  }
  if(!['refresh','activate','activate_email'].includes(action))return reply({error:'Ação inválida'},400);
  if(!uuid(x.install_id)||!['android','ios'].includes(x.platform)||typeof x.secret!=='string'||!/^[a-f0-9]{64}$/i.test(x.secret)||(x.replace_id&&!uuid(x.replace_id)))throw Error('Instalação inválida');
  const emailMode=action==='activate_email'||(action==='refresh'&&x.identity_method==='email');
  let identity:string;
  let otp=false;
  if(emailMode){
   if(!user.email||!user.email_confirmed_at)return reply({error:'Confirme seu e-mail primeiro'},409);
   // Tagged identity in legacy verified_phone column; no fabricated telephone.
   identity='email:'+user.email.trim().toLowerCase();
   otp=action==='activate_email';
  }else{
   if(!user.phone||!user.phone_confirmed_at)return reply({error:'Vincule e confirme seu número de telefone primeiro'},409);
   identity=user.phone;
   if(action==='activate'){
    if(typeof x.otp!=='string'||!/^\d{6}$/.test(x.otp))throw Error('Código SMS inválido');
    const phone='+'+user.phone.replace(/^\+/,'');
    const result=await auth.auth.verifyOtp({phone,token:x.otp,type:'sms'});
    if(result.error||result.data.user?.id!==user.id||!result.data.user?.phone_confirmed_at)throw Error('SMS inválido, expirado ou de outra conta');
    otp=true;
   }
  }
  const hash=hex(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(x.secret))));
  const privateKey=env('CALAFONE_LICENSE_PRIVATE_KEY_HEX');if(!/^[a-f0-9]{64}$/i.test(privateKey))throw Error('Chave de assinatura inválida');
  const data=unwrap(await db.rpc('cf_activate',{p_user:user.id,p_phone:identity,p_install:x.install_id,p_hash:hash,p_platform:x.platform,p_otp:otp,p_replace:x.replace_id??null}));
  const payload=new TextEncoder().encode(JSON.stringify(data));
  return reply({token:b64(payload)+'.'+b64(ed25519.sign(payload,privateKey))});
 }catch(e){const msg=e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):'Falha de operação';
  // Não retornar stack, tokens, secrets nem mensagens de infraestrutura.
  const safe=/^(Dados de ativação|Validação por SMS|Instalação revogada|Instalação vinculada|Credencial de instalação|Selecione outro|Troca em intervalo|Aparelho anterior|Limite de aparelhos|Instalação já ativa|Preço anual|Pedido não|Informe referência|Acesso administrativo|SMS inválido|Código SMS|Instalação inválida|Pedido inválido|Usuário inválido|Alerta inválido)/.test(msg);
  return reply({error:safe?(msg==='Validação por SMS necessária'?'Ative esta instalação pelo método de validação escolhido':msg):'Operação não concluída. Verifique a configuração ou contate o suporte.'},400);
 }
});
