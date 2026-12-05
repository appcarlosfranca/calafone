package br.com.calafone.screening;
import java.util.*;
/** Pure, deterministic policy. Times in milliseconds. */
public final class Rules {
 public static final long MIN=60000L;
 public enum Decision { DISABLED, NO_LICENSE, EMERGENCY, VIP, CONTACT, RECENT_RETURN, TEMPORARY, INSISTENCE, BLOCK, UNKNOWN_ID, CACHE_UNAVAILABLE, DENY_LIST, ALLOW_LIST, FILTER, ABUSE }
 public static String digits(String raw){if(raw==null)return "";String base=raw.replaceFirst("(?i)^tel:", "");int pause=base.indexOf(',');int wait=base.indexOf(';');if(pause>=0)base=base.substring(0,pause);if(wait>=0&&wait<base.length())base=base.substring(0,wait);return base.replaceAll("[^0-9]", "");}
 public static String suffix(String raw){String n=digits(raw);return n.length()<8?"":n.substring(n.length()-8);}
 public static String contactKey(String raw){String n=digits(raw);return n.length()<8?n:suffix(n);}
 /** BR normalization for attempt/return identity, not suffix matching. Do not collapse distinct DDDs. */
 public static String identity(String raw){String n=digits(raw);if(raw!=null&&raw.trim().replaceFirst("(?i)^tel:", "").startsWith("+")&&!n.startsWith("55"))return "+"+n;if(n.length()==14||n.length()==15){if(n.startsWith("0055"))n=n.substring(4);}if((n.length()==12||n.length()==13)&&n.startsWith("55"))n=n.substring(2);else if((n.length()==13||n.length()==14)&&n.startsWith("0"))n=n.substring(3);else if((n.length()==11||n.length()==12)&&n.startsWith("0"))n=n.substring(1);return n;}
 public static boolean emergency(String raw){String n=digits(raw);return n.equals("190")||n.equals("192")||n.equals("193");}
 public static final class Config {
  public boolean enabled,licensed,cacheReady,strict,insistence=true; public int count=2,minutes=3,returnMinutes=30;public long openUntil; public Set<String> allow=new HashSet<>(),deny=new HashSet<>(),prefixes=new HashSet<>(),allowDdd=new HashSet<>(),denyDdd=new HashSet<>(); public boolean international=false,antiAbuse=false; public int abuseLimit=8; public Map<String,Long> temporaryAllow=new HashMap<>();
 }
 public static Decision decide(Config c,String number,Set<String> contacts,Set<String> vips,Long outgoing,List<Long> previous,long now){
  if(emergency(number))return Decision.EMERGENCY;
  if(!c.enabled)return Decision.DISABLED;if(!c.licensed)return Decision.NO_LICENSE;
  String key=contactKey(number);if(key.isEmpty())return Decision.UNKNOWN_ID;
  if(!c.cacheReady)return Decision.CACHE_UNAVAILABLE;
  String id=identity(number);
  if(vips.contains(key))return Decision.VIP;
  if(c.deny.contains(id))return Decision.DENY_LIST;
  if(c.allow.contains(id)||c.temporaryAllow.getOrDefault(id,0L)>now)return Decision.ALLOW_LIST;
  if(contacts.contains(key))return Decision.CONTACT;
  if(outgoing!=null&&outgoing<=now&&now-outgoing<=c.returnMinutes*MIN)return Decision.RECENT_RETURN;
  if(c.openUntil>0&&now<c.openUntil)return Decision.TEMPORARY;
  String ddd=id.matches("[0-9]{10,11}")?id.substring(0,2):"";
  if(c.allowDdd.contains(ddd))return Decision.ALLOW_LIST;
  if(c.denyDdd.contains(ddd)||(c.international&&id.startsWith("+")))return Decision.FILTER;
  for(String prefix:c.prefixes)if(id.startsWith(prefix))return Decision.FILTER;
  int n=1;for(Long p:previous)if(p!=null&&p<=now&&now-p<=c.minutes*MIN)n++;
  if(c.antiAbuse&&n>=c.abuseLimit)return Decision.ABUSE;
  if(!c.strict&&c.insistence&&n>=c.count)return Decision.INSISTENCE;return Decision.BLOCK;
 }
 public static boolean blocked(Decision d){return d==Decision.BLOCK||d==Decision.DENY_LIST||d==Decision.FILTER||d==Decision.ABUSE;}
 private Rules(){}
}
