package com.campus.previewtest;

import android.app.*;
import android.content.*;
import android.database.Cursor;
import android.database.sqlite.*;
import android.graphics.*;
import android.os.*;
import android.service.notification.*;
import java.lang.reflect.*;
import java.util.*;
import org.json.*;

public class InboxTest extends Instrumentation {
    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    private void check(boolean cond, String label) {
        if (!cond) throw new AssertionError(label);
    }

    private void send(
        NotificationListenerService s,
        String group,
        String text,
        Bitmap picture,
        Bitmap largeIcon,
        long postTime
    ) {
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

    private List<JSONObject> loadGroup(Context c, String group) throws Exception {
        List<JSONObject> out = new ArrayList<JSONObject>();
        try (SQLiteDatabase db = SQLiteDatabase.openDatabase(
                c.getDatabasePath("campus.db").getPath(), null, SQLiteDatabase.OPEN_READONLY)) {
            try (Cursor r = db.rawQuery(
                    "SELECT data FROM items WHERE instr(data, ?) > 0 ORDER BY rowid ASC",
                    new String[]{JSONObject.quote(group)})) {
                while (r.moveToNext()) {
                    JSONObject j = new JSONObject(r.getString(0));
                    if (group.equals(j.optString("group"))) out.add(j);
                }
            }
        }
        return out;
    }

    private void commitOne(
        Context c,
        Object store,
        Method commitBatch,
        Constructor<?> batchCtor,
        Constructor<?> partCtor,
        String group,
        String sender,
        String body,
        long ts
    ) throws Exception {
        Object part = partCtor.newInstance(sender, body, ts, null);
        List<String> texts = Collections.singletonList(body);
        List<String> emptyStr = Collections.emptyList();
        List<Object> parts = Collections.singletonList(part);
        Object batch = batchCtor.newInstance(group, sender, texts, emptyStr, ts, ts, emptyStr, parts);
        commitBatch.invoke(store, c, batch);
    }

    public void onStart() {
        Bundle result = new Bundle();
        try {
            Context c = getTargetContext();
            ClassLoader cl = c.getClassLoader();
            NotificationListenerService s = (NotificationListenerService) cl
                .loadClass("com.campus.campus_prism.CampusListener")
                .getConstructor()
                .newInstance();
            Method attach = ContextWrapper.class.getDeclaredMethod("attachBaseContext", Context.class);
            attach.setAccessible(true);
            attach.invoke(s, c);

            Class<?> stCls = cl.loadClass("com.campus.campus_prism.Store");
            Object store = stCls.getField("INSTANCE").get(null);
            Method find = stCls.getMethod("findItem", Context.class, String.class);
            Method save = stCls.getMethod("save", Context.class, JSONObject.class);

            Class<?> batchCls = cl.loadClass("com.campus.noticetodo.service.NoticeBatch");
            Class<?> partCls = cl.loadClass("com.campus.noticetodo.service.NoticePart");
            Constructor<?> batchCtor = batchCls.getConstructor(
                String.class, String.class, List.class, List.class, long.class, long.class, List.class, List.class);
            Constructor<?> partCtor = partCls.getConstructor(String.class, String.class, long.class, String.class);
            Method commitBatch = stCls.getMethod("commitNoticeBatch", Context.class, batchCls);

            Class<?> plCls = cl.loadClass("com.campus.campus_prism.NoticePlan");
            Object plan = plCls.getField("INSTANCE").get(null);
            Method apply = plCls.getMethod("apply", Context.class, JSONObject.class);

            Class<?> tlCls = cl.loadClass("com.campus.campus_prism.Timeline");
            Object timeline = tlCls.getField("INSTANCE").get(null);
            Method arrange = tlCls.getMethod("arrange", Context.class, JSONObject.class);

            String group="校园通知群";
            c.getSharedPreferences("campus",0).edit().putString("target",group).putBoolean("auto",false).commit();
            long now=System.currentTimeMillis();
            String[] titles={"交课程设计初稿","图书馆志愿服务","小组进度汇报","完成实践问卷"};
            String[] places={"课程平台","图书馆一楼","教学楼 A203","线上提交"};
            for (int i=0;i<4;i++) {
                Calendar date=Calendar.getInstance();
                date.set(Calendar.HOUR_OF_DAY,new int[]{10,16,18,21}[i]);
                date.set(Calendar.MINUTE,i==1?30:0);
                long at=date.getTimeInMillis();
                save.invoke(store,c,new JSONObject().put("id","campus-demo-"+i).put("name",titles[i])
                    .put("at",at).put("place",places[i]).put("tag",i==1?"活动竞赛":"课程作业")
                    .put("created",now-i*60000).put("done",i==0).put("active",true)
                    .put("timed",true).put("remindMinutes",-1).put("inbox",false));
            }
            commitOne(c,store,commitBatch,batchCtor,partCtor,group,"班长","明天下午三点开班会",now-300000);
            commitOne(c,store,commitBatch,batchCtor,partCtor,group,"班长","地点在教四302",now-240000);
            JSONObject t=loadGroup(c,group).get(0);
            save.invoke(store,c,t.put("active",true).put("name","班会"));
            commitOne(c,store,commitBatch,batchCtor,partCtor,group,"学习委员","【课程设计】周三提交实验报告，周五参加课程答辩。",now-180000);
            commitOne(c,store,commitBatch,batchCtor,partCtor,group,"班长","改成四点了，大家注意",now-60000);
            result.putString("status","PASS synthetic demo");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", android.util.Log.getStackTraceString(e));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
