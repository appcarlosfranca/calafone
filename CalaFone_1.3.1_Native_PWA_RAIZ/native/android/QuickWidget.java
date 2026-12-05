package br.com.calafone.screening;
import android.app.*;import android.appwidget.*;import android.content.*;import android.widget.RemoteViews;
public final class QuickWidget extends AppWidgetProvider {
 static final String CYCLE="br.com.calafone.CYCLE",OPEN="br.com.calafone.OPEN";
 @Override public void onUpdate(Context c,AppWidgetManager m,int[] ids){refresh(c);}
 @Override public void onReceive(Context c,Intent i){super.onReceive(c,i);if(CYCLE.equals(i.getAction())||OPEN.equals(i.getAction())){PendingResult r=goAsync();ScreeningStore.WORK.execute(()->{try{ScreeningStore s=ScreeningStore.get(c);if(CYCLE.equals(i.getAction()))Operations.cycle(s);else s.temporary(15);render(c,s);}catch(Exception ignored){}finally{r.finish();}});}}
 static void refresh(Context c){ScreeningStore.WORK.execute(()->{try{render(c,ScreeningStore.get(c));}catch(Exception ignored){}});}
 static void render(Context c,ScreeningStore s)throws Exception{int layout=c.getResources().getIdentifier("cf_widget","layout",c.getPackageName());RemoteViews v=new RemoteViews(c.getPackageName(),layout);org.json.JSONObject p=Operations.effective(s,System.currentTimeMillis());v.setTextViewText(c.getResources().getIdentifier("cf_status","id",c.getPackageName()),"CalaFone • "+(p==null?"Manual":p.optString("name"))+(s.openUntil(System.currentTimeMillis())>0?" • aberto":""));for(String a:new String[]{CYCLE,OPEN}){Intent i=new Intent(c,QuickWidget.class).setAction(a);v.setOnClickPendingIntent(c.getResources().getIdentifier(a.equals(CYCLE)?"cf_cycle":"cf_open","id",c.getPackageName()),PendingIntent.getBroadcast(c,a.equals(CYCLE)?1:2,i,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE));}AppWidgetManager.getInstance(c).updateAppWidget(new ComponentName(c,QuickWidget.class),v);}
}
