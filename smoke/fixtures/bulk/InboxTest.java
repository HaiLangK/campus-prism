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
   Method save=st.getMethod("save",Context.class,JSONObject.class);
   bulk=st.getMethod("bulk",Context.class,JSONObject.class);
   find=st.getMethod("findItem",Context.class,String.class);
   long now=System.currentTimeMillis();
   String[] ids={"practice-a","practice-b","practice-c","practice-d"};
   String[] names={"提交课程设计初稿","图书馆志愿服务签到","实验小组进度汇报","完成实践问卷"};
   for(int i=0;i<ids.length;i++) {
     JSONObject j=new JSONObject().put("id",ids[i]).put("name",names[i]).put("raw",names[i]).put("place","教学楼 A20"+i)
       .put("group","模拟学院通知群").put("sender","模拟老师").put("tag","课程作业").put("at",now+i*3600000).put("created",now-i*60000)
       .put("timed",true).put("active",true).put("done",false).put("remindMinutes",-1).put("inbox",true);
     save.invoke(store,c,j);
   }
   op("archive",ids);
   for(String id:ids)check(get(id).optBoolean("archived")&&!get(id).optBoolean("done")&&get(id).getBoolean("active"));
   op("unarchive",ids);op("complete",ids);
   for(String id:ids)check(!get(id).optBoolean("archived")&&get(id).getBoolean("done"));
   op("restore",ids);
   try{op("complete",ids[0],"missing-fixture");throw new AssertionError("stale accepted");}
   catch(InvocationTargetException e){check(e.getCause() instanceof IllegalArgumentException);}
   for(String id:ids)check(!get(id).getBoolean("done"));
   out.putString("result","PASS 4 records, archive, unarchive, complete, restore, stale transaction rollback");
   finish(-1,out);
  }catch(Throwable e){out.putString("error",android.util.Log.getStackTraceString(e));finish(0,out);}
 }
}