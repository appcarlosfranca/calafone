package br.com.calafone.screening;
import android.app.Activity;
import android.app.role.RoleManager;
import android.content.*;
import android.os.*;
import android.provider.Settings;
import com.facebook.react.bridge.*;
import org.json.JSONObject;
public final class ScreeningModule extends ReactContextBaseJavaModule {
 private final ReactApplicationContext context;
 ScreeningModule(ReactApplicationContext c){super(c);context=c;}
 @Override public String getName(){return "CalaFoneScreening";}
 private ScreeningStore store(){return ScreeningStore.get(context);}
 private boolean role(){if(Build.VERSION.SDK_INT<29)return false;RoleManager r=context.getSystemService(RoleManager.class);return r!=null&&r.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING)&&r.isRoleHeld(RoleManager.ROLE_CALL_SCREENING);}
 interface Work {Object run() throws Exception;}
 private void run(Promise p,Work f){ScreeningStore.WORK.execute(()->{try{p.resolve(f.run());}catch(Exception e){p.reject("SCREENING",e.getMessage(),e);}});}
 @ReactMethod public void status(Promise p){run(p,()->{JSONObject o=store().snapshot();PowerManager pm=context.getSystemService(PowerManager.class);o.put("supported",Build.VERSION.SDK_INT>=29).put("role",role()).put("permission",store().permission()).put("batteryExempt",pm!=null&&pm.isIgnoringBatteryOptimizations(context.getPackageName()));return o.toString();});}
 @ReactMethod public void setLease(String owner,double issued,double grace,double seen,Promise p){run(p,()->{if(owner.isEmpty()||!Double.isFinite(issued)||!Double.isFinite(grace)||grace<=issued)throw new IllegalArgumentException("Licença inválida");store().setLease(owner,(long)issued,(long)grace,(long)seen);return true;});}
 @ReactMethod public void clearLease(Promise p){run(p,()->{store().clearLease();return true;});}
 @ReactMethod public void configure(boolean enabled,boolean insist,int count,int minutes,int returns,Promise p){run(p,()->{if(enabled&&!role())throw new IllegalStateException("Selecione CalaFone como app de triagem primeiro");store().config(enabled,insist,count,minutes,returns);return true;});}
 @ReactMethod public void temporary(int minutes,Promise p){run(p,()->{store().temporary(minutes);return true;});}
 @ReactMethod public void refinements(String json,Promise p){run(p,()->{ScreeningStore s=store();s.state().put("refinements",Refinements.validate(new JSONObject(json)));Operations.audit(s,"settings_changed",null);s.save();return true;});}
 @ReactMethod public void repairCache(Promise p){run(p,()->{ScreeningStore s=store();s.invalidateCache();return s.refreshContacts();});}
 @ReactMethod public void clearLog(Promise p){run(p,()->{store().clearLog();return true;});}
 @ReactMethod public void operations(String json,Promise p){run(p,()->{Operations.replace(store(),new JSONObject(json));return true;});}
 @ReactMethod public void auditBatch(Promise p){run(p,()->{org.json.JSONArray a=store().state().optJSONArray("audit"),b=new org.json.JSONArray();if(a!=null)for(int i=0;i<Math.min(100,a.length());i++)b.put(a.get(i));return b.toString();});}
 @ReactMethod public void ackAudit(String ids,Promise p){run(p,()->{Operations.ack(store(),new org.json.JSONArray(ids));return true;});}
 @ReactMethod public void heartbeat(Promise p){run(p,()->{Operations.heartbeat(store());ActivityJob.schedule(context);return true;});}
 @ReactMethod public void saveContact(String number,Promise p){try{Intent i=new Intent(Intent.ACTION_INSERT,android.provider.ContactsContract.Contacts.CONTENT_URI).putExtra(android.provider.ContactsContract.Intents.Insert.PHONE,number).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);context.startActivity(i);p.resolve(true);}catch(Exception e){p.reject("CONTACT",e);}}
 @ReactMethod public void requestRole(Promise p){try{Activity a=getCurrentActivity();if(a==null||Build.VERSION.SDK_INT<29)throw new IllegalStateException("Android 10 ou superior necessário");RoleManager r=a.getSystemService(RoleManager.class);if(r==null||!r.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING))throw new IllegalStateException("Triagem indisponível neste aparelho");if(!r.isRoleHeld(RoleManager.ROLE_CALL_SCREENING))a.startActivityForResult(r.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING),5402);p.resolve(true);}catch(Exception e){p.reject("ROLE",e);}}
 @ReactMethod public void openSettings(String type,Promise p){try{String action=type.equals("battery")?Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS:type.equals("dnd")?"android.settings.ZEN_MODE_SETTINGS":Settings.ACTION_APPLICATION_DETAILS_SETTINGS;Intent i=new Intent(action);if(type.equals("app"))i.setData(android.net.Uri.parse("package:"+context.getPackageName()));i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);try{context.startActivity(i);}catch(ActivityNotFoundException e){Intent fallback=new Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);context.startActivity(fallback);}p.resolve(true);}catch(Exception e){p.reject("SETTINGS",e);}}
}
