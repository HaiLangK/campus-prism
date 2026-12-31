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
    Object invoke(String name,String method,Class<?>[] types,Object... args)throws Exception{
        Class<?> cl=c.getClassLoader().loadClass("com.campus.campus_prism."+name);
        return cl.getMethod(method,types).invoke(cl.getField("INSTANCE").get(null),args);
    }
    void exercise()throws Exception{
        SQLiteDatabase db=(SQLiteDatabase)call("Store","db");
        Class<?>[] dbType={SQLiteDatabase.class};
        JSONArray old=(JSONArray)invoke("StudyStore","read",dbType,db);
        SharedPreferences prefs=c.getSharedPreferences("campus",0);
        int lead=prefs.getInt("courseLead",-1);
        Class<?>[] write={SQLiteDatabase.class,JSONArray.class};
        Class<?>[] sync={Context.class,long.class};
        Class<?>[] day={JSONObject.class,java.time.LocalDate.class};
        java.time.LocalDate today=java.time.LocalDate.now();
        String start=today.minusDays(today.getDayOfWeek().getValue()-1).toString();
        JSONObject course=new JSONObject().put("name","课程验收").put("weekday",today.getDayOfWeek().getValue())
            .put("first",1).put("last",18).put("parity",1).put("id","cx").put("place","东楼")
            .put("from","00:00").put("to","23:59");
        JSONObject term=new JSONObject().put("id","sx").put("start",start).put("weeks",18)
            .put("name","课程验收学期").put("courses",new JSONArray().put(course));
        check(((java.util.List)invoke("CourseSchedule","lessons",day,term,today)).size()==1,"odd");
        check(((java.util.List)invoke("CourseSchedule","lessons",day,term,today.plusWeeks(1))).isEmpty(),"even");
        check(((java.util.List)invoke("CourseSchedule","lessons",day,term,today.plusWeeks(18))).isEmpty(),"end");
        try{
            invoke("StudyStore","write",write,db,new JSONArray().put(term));
            prefs.edit().putInt("courseLead",15).commit();
            invoke("CourseSchedule","sync",sync,c,0L);
            long due=prefs.getLong("courseDue",0);
            check(due==today.plusWeeks(2).atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()-900000L,"next");
            invoke("CourseSchedule","sync",sync,c,due-1);
            check(prefs.getLong("courseDue",0)==due,"stale");
            android.widget.RemoteViews rv=(android.widget.RemoteViews)invoke("PrismRender","render",
                new Class<?>[]{Context.class,int.class,String.class,Bundle.class,java.util.List.class},
                c,111,"study",new Bundle(),new java.util.ArrayList<>());
            runOnMainSync(()->{
                android.view.View root=rv.apply(c,new android.widget.FrameLayout(c));
                android.widget.TextView title=root.findViewById(c.getResources().getIdentifier("study_next","id",c.getPackageName()));
                check(title.getText().toString().contains("课程验收"),"render");
            });
            if ("delivery".equals(stage)) {
                long fired=System.currentTimeMillis()/60000L*60000L;
                course.put("from",java.time.LocalTime.now().withSecond(0).withNano(0).toString());
                invoke("StudyStore","write",write,db,new JSONArray().put(term));
                prefs.edit().putInt("courseLead",0).putLong("courseDue",fired).commit();
                invoke("CourseSchedule","sync",sync,c,fired);
                android.app.NotificationManager nm=c.getSystemService(android.app.NotificationManager.class);
                boolean posted=false;
                for(int i=0;i<20&&!posted;i++){
                    Thread.sleep(100);
                    for(android.service.notification.StatusBarNotification n:nm.getActiveNotifications())
                        if("course".equals(n.getTag()) && n.getNotification().extras.getString("android.title","").contains("课程验收"))posted=true;
                }
                check(posted,"delivery");
                nm.cancel("course",111035);
            }
            prefs.edit().putInt("courseLead",-1).commit();
            invoke("CourseSchedule","sync",sync,c,0L);
            check(prefs.getLong("courseDue",0)==0,"cancel");
            File temp=File.createTempFile("course",".png",c.getCacheDir());
            try(FileOutputStream os=new FileOutputStream(temp)){
                android.graphics.Bitmap.createBitmap(128,128,android.graphics.Bitmap.Config.ARGB_8888)
                  .compress(android.graphics.Bitmap.CompressFormat.PNG,100,os);
            }
            String image=(String)invoke("Personal","scheduleImage",new Class<?>[]{Context.class,android.net.Uri.class},c,android.net.Uri.fromFile(temp));
            check(image.startsWith("/9j/"),"jpeg");
            temp.delete();
        }finally{
            invoke("StudyStore","write",write,db,old);
            prefs.edit().putInt("courseLead",lead).commit();
            invoke("CourseSchedule","sync",sync,c,0L);
        }
        check(old.toString().equals(invoke("StudyStore","read",dbType,db).toString()),"restore");
    }
    public void onStart(){
        c=getTargetContext();
        Bundle out=new Bundle();
        try{exercise();out.putString("study",stage+" PASS");finish(-1,out);}
        catch(Throwable t){out.putString("error",android.util.Log.getStackTraceString(t));finish(0,out);}
    }
}
