package br.com.calafone.screening;
import java.util.*;
/** Local wall-clock schedule; Sunday=0; overnight belongs to start day. */
public final class ProfileSchedule {
 public static boolean matches(int mask,int start,int end,int day,int minute){
  if(start==end)return (mask&(1<<day))!=0;
  if(start<end)return (mask&(1<<day))!=0&&minute>=start&&minute<end;
  return (minute>=start&&(mask&(1<<day))!=0)||(minute<end&&(mask&(1<<((day+6)%7)))!=0);
 }
 public static int day(long now){Calendar c=Calendar.getInstance();c.setTimeInMillis(now);return c.get(Calendar.DAY_OF_WEEK)-1;}
 public static int minute(long now){Calendar c=Calendar.getInstance();c.setTimeInMillis(now);return c.get(Calendar.HOUR_OF_DAY)*60+c.get(Calendar.MINUTE);}
 private ProfileSchedule(){}
}
