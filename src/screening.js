import {NativeModules,Platform} from 'react-native';
export const nativeScreening=Platform.OS==='android'?NativeModules.CalaFoneScreening:null;
export async function syncScreeningLease(lease,lastSeen=0){if(!nativeScreening)return;if(!lease)return nativeScreening.clearLease();return nativeScreening.setLease(lease.user_id,Date.parse(lease.issued_at),Date.parse(lease.grace_until),lastSeen);}
