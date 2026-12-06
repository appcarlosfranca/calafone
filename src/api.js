import 'react-native-url-polyfill/auto';
import {createClient,processLock} from '@supabase/supabase-js';
import {ed25519} from '@noble/curves/ed25519';
import {toByteArray} from 'base64-js';
import {storage,installation} from './storage';
import {Platform} from 'react-native';
const url=process.env.EXPO_PUBLIC_SUPABASE_URL, key=process.env.EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
export const publicKey=process.env.EXPO_PUBLIC_LICENSE_PUBLIC_KEY_HEX;
export const configured=Boolean(url?.startsWith('https://')&&key&&/^[0-9a-f]{64}$/i.test(publicKey||''));
export const supabase=configured?createClient(url,key,{auth:{storage,storageKey:'cf.auth',autoRefreshToken:true,persistSession:true,detectSessionInUrl:false,lock:processLock}}):null;
export const check=({data,error})=>{if(error)throw error;return data;};
const bytes=s=>toByteArray(s.replace(/-/g,'+').replace(/_/g,'/').padEnd(Math.ceil(s.length/4)*4,'='));
export async function verifyLease(token){if(!token||!publicKey)return null;try{const [payload,sig,extra]=token.split('.');if(extra!==undefined||!ed25519.verify(bytes(sig),bytes(payload),publicKey))return null;const lease=JSON.parse(String.fromCharCode(...bytes(payload)));const device=await installation();if(lease.install_id!==device.id||lease.v!==1)return null;return lease;}catch{return null;}}
export async function entitlement(action='refresh',replaceId=null,otp=null){const device=await installation();const {data,error}=await supabase.functions.invoke('entitlement',{body:{action,install_id:device.id,secret:device.secret,platform:Platform.OS,replace_id:replaceId,otp,identity_method:'email'}});if(error){let msg=error.message;try{msg=(await error.context.json()).error||msg;}catch{}throw Error(msg);}const lease=await verifyLease(data.token);if(!lease)throw Error('Licença com assinatura inválida.');await storage.setItem('cf.lease',data.token);return lease;}
export async function cachedLease(){return verifyLease(await storage.getItem('cf.lease'));}

export async function call(action,fields={}){const {data,error}=await supabase.functions.invoke('entitlement',{body:{action,...fields}});if(error){let msg=error.message;try{msg=(await error.context.json()).error||msg;}catch{}throw Error(msg);}return data;}

// Checkout e histórico: o servidor identifica o usuário pela sessão autenticada.
async function commercialInvoke(name,body){
 if(!supabase)throw Error('Serviço comercial indisponível.');
 const {data,error}=await supabase.functions.invoke(name,{body});
 if(error){let msg=error.message;try{msg=(await error.context.json()).error||msg;}catch{}throw Error('Não foi possível concluir: '+msg+'. Não repita o pagamento; consulte o pedido.');}
 return data;
}
export const commercialProfile=()=>commercialInvoke('commercial-profile',{action:'summary'});
export const productionPix=(action,fields={})=>commercialInvoke('mercadopago-pix-prod',{action,...fields});
