package com.campus.previewtest;
import android.app.*;
import android.os.*;
import android.content.*;
import org.json.*;
import java.lang.reflect.*;
public class InboxTest extends Instrumentation {
 Context c; Object store;Method bulk,find;
 public void onCreate(Bundle b){super.onCreate(b);start();}
 void op(String op,String... ids)throws Exception{
    bulk.invoke(store,c,new JSONObject().put("op",op).put("ids",new JSONArray(ids)));
 }
 JSONObject get(String id)throws Exception{return (JSONObject)find.invoke(store,c,id);}
 void check(boolean pass){if(!pass)throw new AssertionError("batch invariant");}
 public void onStart(){
  Bundle out=new Bundle();
  try{
   c=getTargetContext();Class<?> st=c.getClassLoader().loadClass("com.campus.campus_prism.Store");
   store=st.getField("INSTANCE").get(null);
   Class<?> pc=c.getClassLoader().loadClass("com.campus.campus_prism.Personal");
   Object provider=pc.getField("INSTANCE").get(null);
   for(String name: new String[]{"available","shared"})
       if((Boolean)pc.getMethod(name,Context.class).invoke(provider,c))throw new AssertionError("shared in public");
   JSONObject parsed=(JSONObject)st.getMethod("parse",String.class).invoke(store,"明天下午三点开班会，地点在教四302");
   if(!parsed.optBoolean("timed")||!"教四302".equals(parsed.optString("place")))throw new AssertionError("offline parse");
   out.putString("result","PASS no bundled provider, local parsing");
   finish(-1,out);
  }catch(Throwable e){out.putString("error",android.util.Log.getStackTraceString(e));finish(0,out);}
 }
}
