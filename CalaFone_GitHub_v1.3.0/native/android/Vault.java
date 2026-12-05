package br.com.calafone.screening;
import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.*;
import java.security.KeyStore;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import org.json.JSONObject;
/** Files live in noBackupFilesDir, authenticated encryption, Android Keystore key. */
final class Vault {
 private final Context context; Vault(Context c){context=c.getApplicationContext();}
 private static synchronized SecretKey key() throws Exception {KeyStore ks=KeyStore.getInstance("AndroidKeyStore");ks.load(null);String alias="calafone-screening-v1";java.security.Key k=ks.getKey(alias,null);if(k!=null)return (SecretKey)k;KeyGenerator g=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");g.init(new KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build());return g.generateKey();}
 private AtomicFile file(String name){return new AtomicFile(new File(context.getNoBackupFilesDir(),"cf-screen-"+name));}
 void delete(String name){file(name).delete();}
 JSONObject read(String name) throws Exception {AtomicFile f=file(name);if(!f.getBaseFile().exists()&&!new File(f.getBaseFile()+".bak").exists())return new JSONObject();byte[] all=f.readFully();if(all.length<29||all[0]!=1)throw new IOException("Invalid vault");Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,all,1,12));cipher.updateAAD(name.getBytes("UTF-8"));return new JSONObject(new String(cipher.doFinal(all,13,all.length-13),"UTF-8"));}
 void write(String name,JSONObject object) throws Exception {Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.ENCRYPT_MODE,key());cipher.updateAAD(name.getBytes("UTF-8"));byte[] iv=cipher.getIV();if(iv.length!=12)throw new IOException("Invalid IV");byte[] ct=cipher.doFinal(object.toString().getBytes("UTF-8"));AtomicFile f=file(name);FileOutputStream out=f.startWrite();try{out.write(1);out.write(iv);out.write(ct);f.finishWrite(out);}catch(Exception e){f.failWrite(out);throw e;}}
}
