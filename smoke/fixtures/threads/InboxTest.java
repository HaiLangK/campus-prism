package com.campus.previewtest;

import android.app.*;
import android.content.*;
import android.database.sqlite.*;
import android.graphics.*;
import android.os.*;
import android.service.notification.*;
import java.io.File;
import java.lang.reflect.*;
import org.json.*;

public class InboxTest extends Instrumentation {
    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    void send(NotificationListenerService s, String group, String text, Bitmap picture, Bitmap largeIcon, long postTime) {
        Notification n = new Notification();
        n.extras.putString(Notification.EXTRA_TITLE, group);
        n.extras.putString(Notification.EXTRA_TEXT, text);
        if (picture != null) n.extras.putParcelable(Notification.EXTRA_PICTURE, picture);
        if (largeIcon != null) n.extras.putParcelable(Notification.EXTRA_LARGE_ICON, largeIcon);
        s.onNotificationPosted(new StatusBarNotification(
            "com.tencent.mobileqq",
            "com.tencent.mobileqq",
            1,
            null,
            10001,
            0,
            0,
            n,
            android.os.Process.myUserHandle(),
            postTime
        ));
    }

    public void onStart() {
        Bundle result = new Bundle();
        try {
            Context c = getTargetContext();
            NotificationListenerService s = (NotificationListenerService) c.getClassLoader()
                .loadClass("com.campus.campus_prism.CampusListener")
                .getConstructor()
                .newInstance();
            Method attach = ContextWrapper.class.getDeclaredMethod("attachBaseContext", Context.class);
            attach.setAccessible(true);
            attach.invoke(s, c);

            String marker = "测试学院" + System.currentTimeMillis();
            c.getSharedPreferences("campus", 0).edit()
                .putString("target", marker)
                .putLong("targetSetAt", System.currentTimeMillis() - 1000)
                .putBoolean("auto", false)
                .commit();

            Bitmap poster=Bitmap.createBitmap(640,480,Bitmap.Config.ARGB_8888);
            poster.eraseColor(Color.rgb(125,100,200));
            long now=System.currentTimeMillis();
            send(s,marker,"[特别关心] 王老师: [群文件]",null,null,now);
            send(s,marker,"王老师：【实践答辩】明天下午三点开始",null,null,now+1);
            send(s,marker,"李同学：收到",null,null,now+2);
            Thread.sleep(7300);
            send(s,marker,"王老师：实践答辩补充说明，地点：报告厅",null,null,now+3);
            send(s,marker,"王老师：[图片]",poster,null,now+4);
            send(s,marker,"王老师：https://example.org/signup",null,null,now+5);
            Thread.sleep(7400);
            Class<?> st=c.getClassLoader().loadClass("com.campus.campus_prism.Store");
            Object store=st.getField("INSTANCE").get(null);
            Method find=st.getMethod("findItem",Context.class,String.class);
            Class<?> tl=c.getClassLoader().loadClass("com.campus.campus_prism.Timeline");
            Object timeline=tl.getField("INSTANCE").get(null);
            Method arrange=tl.getMethod("arrange",Context.class,JSONObject.class);
            try(SQLiteDatabase db=SQLiteDatabase.openDatabase(c.getDatabasePath("campus.db").getPath(),null,0)){
                JSONObject a=null;
                try(android.database.Cursor r=db.rawQuery("SELECT data FROM items WHERE data LIKE ?",new String[]{"%"+marker+"%"})){
                    if(r.getCount()!=2)throw new AssertionError("expected 2 threads, got "+r.getCount());
                    while(r.moveToNext()){
                        JSONObject j=new JSONObject(r.getString(0));
                        if(j.getString("sender").equals("王老师"))a=j;
                    }
                }
                String id=a.getString("id");
                JSONArray rows=a.getJSONArray("timeline");
                if(rows.length()!=5||!rows.getJSONObject(0).getString("body").equals("[群文件]")||
                    !rows.getJSONObject(4).getString("body").contains("signup"))throw new AssertionError(rows.toString());
                String image=a.getJSONArray("images").getString(0);
                a.put("active",true).put("name","我修改的标题").put("remindMinutes",15);
                st.getMethod("save",Context.class,JSONObject.class).invoke(store,c,a);
                JSONObject split=new JSONObject().put("id",id).put("idRev",a.getString("threadRev")).put("operation","split").put("index",3);
                arrange.invoke(timeline,c,split);
                try{arrange.invoke(timeline,c,split);throw new AssertionError("stale edit accepted");}
                catch(InvocationTargetException expected){if(!(expected.getCause() instanceof IllegalArgumentException))throw expected;}
                a=(JSONObject)find.invoke(store,c,id);
                if(a.getJSONArray("images").length()!=0||a.getJSONArray("timeline").length()!=4)throw new AssertionError("split");
                JSONObject other=null;
                try(android.database.Cursor r=db.rawQuery("SELECT data FROM items WHERE data LIKE ?",new String[]{"%"+marker+"%"})){
                    if(r.getCount()!=3)throw new AssertionError("split count");
                    while(r.moveToNext()){
                        JSONObject j=new JSONObject(r.getString(0));
                        if(j.optJSONArray("images").length()>0)other=j;
                    }
                }
                if(other.getBoolean("active")||!other.getJSONArray("images").getString(0).equals(image))throw new AssertionError("image ownership");
                JSONObject join=new JSONObject().put("id",id).put("idRev",a.getString("threadRev")).put("operation","join")
                    .put("other",other.getString("id")).put("otherRev",other.getString("threadRev"));
                arrange.invoke(timeline,c,join);
                a=(JSONObject)find.invoke(store,c,id);
                if(!a.getString("name").equals("我修改的标题")||a.getInt("remindMinutes")!=15||a.getJSONArray("timeline").length()!=5||
                   !new File(image).exists()||a.getJSONArray("images").length()!=1||find.invoke(store,c,other.getString("id"))!=null)
                   throw new AssertionError("join data");
            }
            result.putString("status","PASS interleaved sender, 5 ordered messages, split, stale rejection, join, attachment preserved, task fields preserved");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", android.util.Log.getStackTraceString(e));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
