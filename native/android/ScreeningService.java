package br.com.calafone.screening;
import android.os.*;
import android.telecom.*;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.security.MessageDigest;
import android.util.Base64;
/** Android Telecom binds this service before ringing. No network or React runtime involved. */
public final class ScreeningService extends CallScreeningService {
 private final Handler main=new Handler(Looper.getMainLooper());
 private String lineKey(Call.Details details){try{PhoneAccountHandle h=details.getAccountHandle();if(h==null)return "device";String value=h.getComponentName().flattenToString()+":"+h.getId()+":"+h.getUserHandle();return Base64.encodeToString(MessageDigest.getInstance("SHA-256").digest(value.getBytes("UTF-8")),Base64.NO_WRAP|Base64.URL_SAFE);}catch(Exception e){return "device";}}
 @Override public void onScreenCall(Call.Details details){
  String number=details.getHandle()==null?"":details.getHandle().getSchemeSpecificPart();long now=System.currentTimeMillis();final String line=lineKey(details);
  ScreeningStore store=ScreeningStore.get(this);
  if(details.getCallDirection()==Call.Details.DIRECTION_OUTGOING){ScreeningStore.WORK.execute(()->{try{store.outgoing(line,number,now);}catch(Exception ignored){}});return;}
  if(details.getCallDirection()!=Call.Details.DIRECTION_INCOMING)return;
  AtomicBoolean done=new AtomicBoolean(false);
  Runnable fallback=()->{if(done.compareAndSet(false,true)){try{respondToCall(details,new CallResponse.Builder().build());}catch(Exception ignored){}}};
  main.postDelayed(fallback,3000);
  ScreeningStore.WORK.execute(()->{if(done.get())return;Rules.Decision decision;try{decision=store.decide(line,number,now);}catch(Exception e){decision=Rules.Decision.CACHE_UNAVAILABLE;}final Rules.Decision result=decision;
   CountDownLatch acknowledged=new CountDownLatch(1);AtomicBoolean sent=new AtomicBoolean(false);
   main.post(()->{try{if(!done.compareAndSet(false,true))return;main.removeCallbacks(fallback);boolean block=Rules.blocked(result);
    CallResponse.Builder b=new CallResponse.Builder();if(block)b.setDisallowCall(true).setRejectCall(true).setSkipNotification(true);respondToCall(details,b.build());sent.set(true);
   }catch(Exception ignored){}finally{acknowledged.countDown();}});
   try{if(acknowledged.await(3500,TimeUnit.MILLISECONDS)&&sent.get())store.record(line,number,result,now);}catch(Exception ignored){}
  });
 }
}
