package com.campus.previewtest;

import android.app.*;
import android.content.*;
import android.database.sqlite.SQLiteDatabase;
import android.os.Bundle;
import java.io.*;
import java.lang.reflect.*;
import org.json.*;

// Only for an isolated offline emulator. Never read or write production data.
public class InboxTest extends Instrumentation {
    Context c;
    String stage;
    final String id="prism-study-110";
    public void onCreate(Bundle args){ super.onCreate(args); stage=args.getString("stage"); start(); }
    void check(boolean ok,String why){ if(!ok) throw new AssertionError(why); }
    Object call(String owner,String method,Object... args)throws Exception{
        Class<?> cl=c.getClassLoader().loadClass("com.campus.campus_prism."+owner);
        Class<?>[] types=new Class<?>[args.length+1];
        types[0]=Context.class;
        Object[] values=new Object[types.length];
        values[0]=c;
        for(int i=0;i<args.length;i++){ types[i+1]=args[i].getClass(); values[i+1]=args[i]; }
        return cl.getMethod(method,types).invoke(cl.getField("INSTANCE").get(null),values);
    }
    JSONObject get(String key)throws Exception{return (JSONObject)call("Store","findItem",key);}
    void save(JSONObject j)throws Exception{call("Store","save",j);}
    void exercise()throws Exception{
        long now=System.currentTimeMillis();
        if("seed".equals(stage)){
            save(new JSONObject().put("id",id).put("name","测试期末考试").put("at",now+172800000L)
                .put("active",true).put("timed",true).put("tag","课程考试").put("created",now)
                .put("timeKind","event").put("remindMinutes",-1));
            check(get(id)!=null,"seed");
            return;
        }
        check("测试期末考试".equals(get(id).getString("name")),"upgrade");
        JSONObject old=new JSONObject((String)call("PrismBackup","exportJson"));
        old.remove("terms");
        call("PrismBackup","preview",old.toString());
        JSONObject course=new JSONObject().put("name","数值分析").put("weekday",1).put("parity",1)
            .put("from","08:00").put("to","09:35").put("id","test-course-110").put("place","教学楼")
            .put("first",1).put("last",16);
        JSONObject term=new JSONObject().put("id","test-term-110").put("start","2026-12-28")
            .put("name","测试学期").put("weeks",18).put("courses",new JSONArray().put(course));
        JSONObject backup=old.put("items",new JSONArray()).put("terms",new JSONArray().put(term));
        JSONObject pre=(JSONObject)call("PrismBackup","preview",backup.toString());
        check(pre.getInt("termsAdded")==1 && pre.getInt("imported")==1,"preview");
        course.put("last",19);
        try{call("PrismBackup","commit",backup.toString()); throw new AssertionError("bad weeks");}
        catch(InvocationTargetException expected){check(expected.getCause() instanceof IllegalArgumentException,"invalid");}
        course.put("last",16);
        JSONObject state=new JSONObject((String)call("PrismBackup","commit",backup.toString()));
        check(state.getJSONObject("importReport").getInt("termsAdded")==1,"restore");
        check(state.getJSONArray("terms").length()>0,"state");
        JSONObject duplicate=(JSONObject)call("PrismBackup","preview",backup.toString());
        check(duplicate.getInt("skipped")==1&&duplicate.getInt("imported")==0,"duplicate");
        String exported=(String)call("PrismBackup","exportJson");
        check(exported.contains("数值分析") && exported.contains("测试期末考试"),"export");
    }
    public void onStart(){
        c=getTargetContext();
        Bundle out=new Bundle();
        try{exercise();out.putString("study",stage+" PASS");finish(-1,out);}
        catch(Throwable t){out.putString("error",android.util.Log.getStackTraceString(t));finish(0,out);}
    }
}
