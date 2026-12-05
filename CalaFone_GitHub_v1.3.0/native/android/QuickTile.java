package br.com.calafone.screening;
import android.service.quicksettings.*;import android.os.*;
public final class QuickTile extends TileService {
 @Override public void onStartListening(){ScreeningStore.WORK.execute(()->{try{ScreeningStore s=ScreeningStore.get(this);org.json.JSONObject p=Operations.effective(s,System.currentTimeMillis());String name=p==null?"Manual":p.optString("name");boolean active=s.state().optBoolean("enabled")&&s.license(System.currentTimeMillis());new Handler(Looper.getMainLooper()).post(()->{Tile t=getQsTile();if(t!=null){t.setLabel("CalaFone: "+name);t.setState(active?Tile.STATE_ACTIVE:Tile.STATE_INACTIVE);t.updateTile();}});}catch(Exception ignored){}});}
 @Override public void onClick(){unlockAndRun(()->ScreeningStore.WORK.execute(()->{try{Operations.cycle(ScreeningStore.get(this));}catch(Exception ignored){}onStartListening();}));}
}
