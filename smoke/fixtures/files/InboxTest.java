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
                .putBoolean("auto", true)
                .commit();

            String f = "[特别关心] 测试老师: [群文件]";
            String t = "【特别关心】测试老师：@全体成员 合成评审结果已出";
            String[] first = {f,t,f,f,t};
            String[] next = {t,f,"测试老师：【公告】合成评审结果已出","其他老师：合成评审结果已出","测试老师：【考试】明天举行"};
            for(int i=0;i<5;i++) send(s,marker+i,first[i],null,null,System.currentTimeMillis());
            send(s,marker+2,next[2],null,null,System.currentTimeMillis()+1);
            Thread.sleep(7400);
            for(int i=0;i<5;i++) if(i!=2) send(s,marker+i,next[i],null,null,System.currentTimeMillis());
            Thread.sleep(7400);
            try(SQLiteDatabase db=SQLiteDatabase.openDatabase(c.getDatabasePath("campus.db").getPath(),null,SQLiteDatabase.OPEN_READONLY)){
                for(int i=0;i<5;i++){
                    try(android.database.Cursor r=db.rawQuery("SELECT data FROM items WHERE data LIKE ?",new String[]{"%"+marker+i+"%"})){
                        result.putInt("group"+i,r.getCount());
                        if(r.getCount()!=(i<3?1:2)) throw new AssertionError("group "+i+" count "+r.getCount());
                        if(i<3){
                            r.moveToFirst();
                            JSONObject j=new JSONObject(r.getString(0));
                            String raw=j.getString("raw");
                            if(j.optBoolean("isChitchat")||!raw.contains("结果已出")||!raw.contains("[群文件]")||!j.getString("sender").equals("测试老师")||j.getString("name").startsWith("[群文件]")) throw new AssertionError(raw);
                        }
                    }
                }
            }
            result.putString("status","PASS file-first, text-first, immediate, separate senders and topics");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", e.toString());
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
