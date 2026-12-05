import {generateKeyPairSync} from 'node:crypto';
const {privateKey,publicKey}=generateKeyPairSync('ed25519');
console.log('CALAFONE_LICENSE_PRIVATE_KEY_HEX='+Buffer.from(privateKey.export({format:'jwk'}).d,'base64url').toString('hex'));
console.log('EXPO_PUBLIC_LICENSE_PUBLIC_KEY_HEX='+Buffer.from(publicKey.export({format:'jwk'}).x,'base64url').toString('hex'));
