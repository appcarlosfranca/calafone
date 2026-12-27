import {JSDOM} from 'jsdom';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const html=readFileSync(new URL('../index.html',import.meta.url),'utf8');
const themes=readFileSync(new URL('../web-themes.mjs',import.meta.url),'utf8').replace('export const','const');
const script=readFileSync(new URL('../web-app.mjs',import.meta.url),'utf8').replace("import {themes} from './web-themes.mjs';",'');
const dom=new JSDOM(html,{url:'https://fixture.example.test/index.html',runScripts:'outside-only'});const w=dom.window,d=w.document;let mode='owner',issued=0,redeemed=0,profileReads=0;
w.CALAFONE_CONFIG={url:'https://api.fixture.test',key:'fixture-key'};w.confirm=()=>true;
const codes=Array.from({length:10},(_,i)=>(i+1).toString(16).padStart(64,'0'));
w.fetch=async(url,opt={})=>{
const u=new URL(url);assert.equal(u.hostname,'api.fixture.test');let b=opt.body?JSON.parse(opt.body):{},out={};const path=u.pathname;
 if(path.includes('/auth/v1/token'))out={access_token:'fixture',refresh_token:'fixture',expires_at:Math.floor(Date.now()/1000)+3600,user:{id:mode==='owner'?'fixture-owner':'fixture-family',email:'fixture@example.test',app_metadata:{calafone_admin:mode==='owner'}}};
 else if(path.endsWith('/entitlement')&&b.action==='devices')out=[];
 else if(path.endsWith('/entitlement')&&b.action==='price')out={annual_price_cents:3990};
 else if(path.endsWith('/commercial-profile')&&b.action==='summary'){
 profileReads++;out={server_time:new Date().toISOString(),license:mode==='owner'||redeemed?{plan:'annual',expires_at:new Date(Date.now()+86400000*365).toISOString(),grace_until:new Date(Date.now()+86400000*372).toISOString(),created_at:new Date().toISOString(),device_limit:2}:null,benefit:{active:mode==='owner'||redeemed>0,permanent:mode==='owner'||redeemed>0,kind:mode==='owner'?'owner':'family'},pix_enabled:false,orders:[],annual_price_cents:3990};
 }else if(path.endsWith('/commercial-profile')&&b.action==='issue_family_invites'){issued++;out={tokens:codes,invite_expires_at:new Date(Date.now()+86400000*29).toISOString()};}
 else if(path.endsWith('/commercial-profile')&&b.action==='redeem_family_invite'){assert.equal(b.token,codes[0]);redeemed++;out={claimed:true,benefit:'lifetime'};}
 else if(path.endsWith('/logout'))out={};
 else throw Error('unexpected '+path);
return {ok:true,json:async()=>out};
};
w.eval(themes+'\n'+script);
const $=id=>d.getElementById(id), byText=(text)=>[...d.querySelectorAll('button')].find(x=>x.textContent===text),tick=()=>new Promise(r=>setTimeout(r,0));
const login=async()=>{$('email').value='fixture@example.test';$('password').value='fixture-password';$('login').dispatchEvent(new w.Event('submit',{bubbles:true,cancelable:true}));await tick();d.querySelector('nav [data-page=profile]').click();await tick();};
await login();assert.match($('profileMetrics').textContent,/Vitalício gratuito/);assert.match($('profileAvailability').textContent,/Nenhum pagamento necessário/);
assert.equal(byText('Gerar os 10 convites vitalícios').hidden,false);assert.equal(byText('Resgatar convite').hidden,true);
byText('Gerar os 10 convites vitalícios').click();await tick();
const output=d.querySelector('textarea[aria-label="Convites individuais para copiar"]');assert.equal(output.hidden,false);assert.equal(output.value.split('\n').length,10);assert.equal(issued,1);assert.equal(JSON.stringify(w.localStorage).includes(codes[0]),false);
d.querySelector('nav [data-page=home]').click();await tick();assert.equal(output.value,'');assert.equal(output.hidden,true);
$('logout').click();await tick();mode='family';await login();
assert.equal(byText('Gerar os 10 convites vitalícios').hidden,true);assert.equal(byText('Resgatar convite').hidden,false);assert.equal($('adminnav').hidden,true);
let field=d.querySelector('input[aria-label="Código individual de convite"]');field.value=codes[0];byText('Resgatar convite').click();await tick();assert.match($('profileMetrics').textContent,/Vitalício gratuito/);assert.equal(redeemed,1);assert.equal(field.value,'');
assert.equal($('profilePix').hidden,true);assert.ok(profileReads>=3);
console.log('GREEN: DOM real, login fixture, owner lifetime, hidden PIX, 10 codes, no local storage, clears on nav/logout, family redemption/no ADM');
w.close();
