package com.campus.previewtest;
import android.app.*;
import android.os.*;
import android.content.*;
import org.json.*;
import java.lang.reflect.*;
public class InboxTest extends Instrumentation {
 public void onCreate(Bundle b){super.onCreate(b);start();}
 public void onStart(){
  Bundle out=new Bundle();
  try{
   Context c=getTargetContext();Class<?> st=c.getClassLoader().loadClass("com.campus.campus_prism.Store");
   Object store=st.getField("INSTANCE").get(null);
   Method save=st.getMethod("save",Context.class,JSONObject.class);
   long now=System.currentTimeMillis();
   for(int i=0;i<2;i++){
    JSONObject j=new JSONObject().put("id","alarm-"+i).put("name",i==0?"模拟提醒 · 小组讨论":"已取消提醒").put("tag","事务通知").put("created",now).put("at",now+18000).put("active",true).put("timed",true).put("timeKind","event").put("remindMinutes",0);
    save.invoke(store,c,j);
    if(i==1)save.invoke(store,c,j.put("done",true));
   }
   out.putString("result","scheduled at "+now+"; due +18s");finish(-1,out);
  }catch(Throwable t){out.putString("error",t.toString());finish(0,out);}
 }
}
