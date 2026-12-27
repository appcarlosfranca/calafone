import {generateKeyPairSync,sign,verify} from 'node:crypto';
import assert from 'node:assert/strict';
import {licenseStatus} from '../src/license.mjs';
const {privateKey,publicKey}=generateKeyPairSync('ed25519');
const now=Date.UTC(2026,11,27,12),day=86400000,install='fixture-install',owner='fixture-user';
const data={v:1,user_id:owner,install_id:install,plan:'annual',issued_at:new Date(now).toISOString(),expires_at:new Date(now+365*day).toISOString(),grace_until:new Date(now+372*day).toISOString()};
const body=Buffer.from(JSON.stringify(data));const token=body.toString('base64url')+'.'+sign(null,body,privateKey).toString('base64url');
function verifyLikeNative(t,device){try{const [p,s,extra]=t.split('.');if(extra!==undefined||!verify(null,Buffer.from(p,'base64url'),publicKey,Buffer.from(s,'base64url')))return null;const l=JSON.parse(Buffer.from(p,'base64url').toString());return l.install_id===device&&l.v===1?l:null;}catch{return null}}
const lease=verifyLikeNative(token,install);assert.ok(lease);assert.equal(licenseStatus(lease,now).state,'annual');assert.equal(licenseStatus(lease,now).allowed,true);assert.equal(licenseStatus(lease,now+366*day).state,'grace');assert.equal(licenseStatus(lease,now+372*day).allowed,false);
assert.equal(verifyLikeNative(token,'wrong-device'),null);assert.equal(verifyLikeNative(token+'x',install),null);
assert.equal(licenseStatus({...lease,plan:'lifetime'},now).allowed,false); // legacy compatibility reason
assert.equal(licenseStatus(lease,now,now+600000).state,'clock');
console.log('GREEN: native-compatible annual v1 signature fixture, correct/incorrect install, tampering, finite grace, no bogus lifetime plan, clock guard');
