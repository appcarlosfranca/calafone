package br.com.calafone.screening;
import android.app.job.*;import android.content.*;
public final class ActivityJob extends JobService {
 static void schedule(Context c){JobScheduler j=c.getSystemService(JobScheduler.class);if(j!=null&&j.getPendingJob(7941)==null)j.schedule(new JobInfo.Builder(7941,new ComponentName(c,ActivityJob.class)).setPeriodic(15*60*1000L).setPersisted(true).build());}
 @Override public boolean onStartJob(JobParameters p){ScreeningStore.WORK.execute(()->{try{Operations.heartbeat(ScreeningStore.get(this));}catch(Exception ignored){}finally{jobFinished(p,false);}});return true;}
 @Override public boolean onStopJob(JobParameters p){return true;}
}
