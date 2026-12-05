package br.com.calafone.screening;
import java.util.*;
public final class RulesTest {
 static int passed=0;static long now=1_800_000_000_000L;static String number="+55 79 98888-1234";static Set<String> empty=Collections.emptySet();
 static void eq(String name,Object actual,Object expected){if(!Objects.equals(actual,expected))throw new AssertionError(name+": "+actual+" != "+expected);System.out.println("OK "+(++passed)+" — "+name);}
 static Rules.Config config(){Rules.Config c=new Rules.Config();c.enabled=true;c.licensed=true;c.cacheReady=true;return c;}
 static Rules.Decision dec(Rules.Config c,String n,Set<String> a,Set<String> v,Long out,Long... prev){return Rules.decide(c,n,a,v,out,Arrays.asList(prev),now);}
 public static void main(String[] args){
 eq("normalização +55, DDD e formatação",Rules.suffix("+55 (79) 99999-9999"),"99999999");
 eq("agenda sem DDD",Rules.suffix("99999-9999"),Rules.suffix("+55 79 99999-9999"));
 eq("prefixo de operadora",Rules.identity("02179988881234"),Rules.identity(number));
 eq("prefixo internacional 0055",Rules.identity("005579988881234"),Rules.identity(number));
 eq("DDD não é ignorado para insistência",Rules.identity("+55 11 98888-1234").equals(Rules.identity(number)),false);
 eq("número internacional mantém identidade",Rules.identity("+1 212 555 0199"),"+12125550199");
 eq("pausa e ramal",Rules.suffix("tel:+5579999999999;ext=321"),"99999999");
 eq("número curto salvo",Rules.contactKey("12345"),"12345");
 eq("contato salvo",dec(config(),number,Set.of(Rules.suffix(number)),empty,null),Rules.Decision.CONTACT);
 eq("VIP tem precedência",dec(config(),number,Set.of(Rules.suffix(number)),Set.of(Rules.suffix(number)),null),Rules.Decision.VIP);
 eq("desconhecido bloqueado",dec(config(),number,empty,empty,null),Rules.Decision.BLOCK);
 eq("número curto desconhecido",dec(config(),"12345",empty,empty,null),Rules.Decision.BLOCK);
 eq("número curto salvo liberado",dec(config(),"12345",Set.of("12345"),empty,null),Rules.Decision.CONTACT);
 for(String e:List.of("190","192","193"))eq("emergência "+e,dec(config(),e,empty,empty,null),Rules.Decision.EMERGENCY);
 eq("identificação indisponível",dec(config(),"",empty,empty,null),Rules.Decision.UNKNOWN_ID);
 eq("retorno dentro de 30 min",dec(config(),number,empty,empty,now-30*Rules.MIN),Rules.Decision.RECENT_RETURN);
 eq("retorno expirado",dec(config(),number,empty,empty,now-30*Rules.MIN-1),Rules.Decision.BLOCK);
 eq("retorno no futuro não vale",dec(config(),number,empty,empty,now+1),Rules.Decision.BLOCK);
 Rules.Config c=config();c.returnMinutes=15;eq("janela de retorno configurável",dec(c,number,empty,empty,now-16*Rules.MIN),Rules.Decision.BLOCK);
 eq("segunda chamada em 3 min",dec(config(),number,empty,empty,null,now-3*Rules.MIN),Rules.Decision.INSISTENCE);
 eq("insistência fora da janela",dec(config(),number,empty,empty,null,now-3*Rules.MIN-1),Rules.Decision.BLOCK);
 c=config();c.count=3;eq("limite 3 — segunda bloqueada",dec(c,number,empty,empty,null,now-100),Rules.Decision.BLOCK);
 eq("limite 3 — terceira liberada",dec(c,number,empty,empty,null,now-1000,now-100),Rules.Decision.INSISTENCE);
 c.insistence=false;eq("insistência desligada",dec(c,number,empty,empty,null,now-1000,now-100),Rules.Decision.BLOCK);
 c=config();c.count=4;c.minutes=10;eq("quantidade e tempo personalizados",dec(c,number,empty,empty,null,now-9*Rules.MIN,now-8*Rules.MIN,now-7*Rules.MIN),Rules.Decision.INSISTENCE);
 c=config();eq("tentativas futuras ignoradas",dec(c,number,empty,empty,null,now+10),Rules.Decision.BLOCK);
 c.openUntil=now+15*Rules.MIN;eq("abertura ativa",dec(c,number,empty,empty,null),Rules.Decision.TEMPORARY);
 c.openUntil=now;eq("abertura expirada automaticamente",dec(c,number,empty,empty,null),Rules.Decision.BLOCK);
 c.enabled=false;eq("proteção desligada",dec(c,number,empty,empty,null),Rules.Decision.DISABLED);
 c=config();c.licensed=false;eq("licença inválida",dec(c,number,empty,empty,null),Rules.Decision.NO_LICENSE);
 c=config();c.cacheReady=false;eq("cache indisponível: fail-open",dec(c,number,empty,empty,null),Rules.Decision.CACHE_UNAVAILABLE);
 eq("8 dígitos iguais com DDD distinto — regra solicitada",dec(config(),"+55 11 98888-1234",Set.of(Rules.suffix(number)),empty,null),Rules.Decision.CONTACT);
 System.out.println("TOTAL: "+passed+" testes de regras aprovados");
 }
}
