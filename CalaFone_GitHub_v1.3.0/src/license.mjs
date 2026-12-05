export function licenseStatus(lease,now=Date.now(),lastSeen=0){
 if(!lease)return {state:'unverified',days:0,allowed:false};
 if(now+300000<lastSeen || now+300000<Date.parse(lease.issued_at))return {state:'clock',days:0,allowed:false};
 const expiry=Date.parse(lease.expires_at), grace=Date.parse(lease.grace_until);
 if(!Number.isFinite(expiry)||!Number.isFinite(grace)||grace<expiry||!['trial','annual'].includes(lease.plan))return {state:'unverified',days:0,allowed:false};
 if(now<expiry)return {state:lease.plan,days:Math.ceil((expiry-now)/86400000),allowed:true};
 if(now<grace)return {state:'grace',days:Math.ceil((grace-now)/86400000),allowed:true};
 return {state:'expired',days:0,allowed:false};
}
export function reminderDates(lease,now=Date.now()){
 const expiry=Date.parse(lease.expires_at); const out=[];
 if(!Number.isFinite(expiry))return out;
 for(let d=7;d>=1;d--){const date=new Date(expiry-d*86400000);if(date.getTime()>now)out.push({date,days:d});}return out;
}
