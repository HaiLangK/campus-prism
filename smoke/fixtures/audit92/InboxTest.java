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

            String marker = "合成验收" + System.currentTimeMillis();
            c.getSharedPreferences("campus", 0).edit()
                .putString("target", marker)
                .putLong("targetSetAt", System.currentTimeMillis() - 1000L)
                .putBoolean("auto", true)
                .commit();

            String g1 = marker + "_s1";
            String g2 = marker + "_s2";
            String g3 = marker + "_s3";

            long now = System.currentTimeMillis();
            commitOne(c,store,commitBatch,batchCtor,partCtor,g1,"辅导员","明天下午三点开班会",now);
            commitOne(c,store,commitBatch,batchCtor,partCtor,g1,"辅导员","地点在教四302",now+58000);
            List<JSONObject> rows = loadGroup(c,g1);
            check(rows.size()==1, "meeting split: "+rows.size());
            JSONObject task=rows.get(0);
            check(task.getJSONArray("timeline").length()==2,"lost evidence");
            Calendar date=Calendar.getInstance();
            date.setTimeInMillis(task.getLong("at"));
            check(date.get(Calendar.HOUR_OF_DAY)==15 && task.optBoolean("timed"), "wrong clock "+date.getTime());
            check("教四302".equals(task.optString("place")),"wrong place "+task.optString("place"));
            task.put("active",true);
            save.invoke(store,c,task);
            commitOne(c,store,commitBatch,batchCtor,partCtor,g1,"辅导员","改成四点了，大家注意",now+240000);
            rows=loadGroup(c,g1);
            check(rows.size()==2,"change missing "+rows.size());
            JSONObject change = rows.get(0).has("proposal")? rows.get(0) : rows.get(1);
            check("时间".equals(change.getJSONObject("proposal").getString("type")) && !change.optBoolean("active"),"wrong change");
            check(((JSONObject)find.invoke(store,c,task.getString("id"))).getLong("at")==task.getLong("at"),"silent update");
            date.set(Calendar.HOUR_OF_DAY,16);
            long next=date.getTimeInMillis();
            String id=task.getString("id");
            JSONObject req=new JSONObject().put("op","apply").put("id",change.getString("id")).put("rev",change.getString("threadRev"))
                .put("target",id).put("oldAt",task.getLong("at")).put("oldPlace","教四302").put("expectedAt",next);
            apply.invoke(plan,c,req);
            JSONObject changed=(JSONObject)find.invoke(store,c,id);
            check(changed.getLong("at")==next && "教四302".equals(changed.getString("place")),"PM preview mismatch");
            JSONObject undo=new JSONObject().put("op","undo").put("id",id).put("rev",changed.getString("threadRev"))
                .put("changeId",changed.getJSONArray("changes").getJSONObject(0).getString("id"));
            apply.invoke(plan,c,undo);
            JSONObject reverted=(JSONObject)find.invoke(store,c,id);
            check(reverted.getLong("at")==task.getLong("at") && reverted.optLong("endAt")==task.optLong("endAt"),"undo date");
            check(!((JSONObject)find.invoke(store,c,change.getString("id"))).has("resolved"),"undo proposal");
            try{apply.invoke(plan,c,undo);throw new AssertionError("repeated undo");}
            catch(InvocationTargetException e){check(e.getCause() instanceof IllegalArgumentException,"undo guard");}
            String body="【寒假社会实践】第"+now+"期请全体同学明天下午16:00前提交志愿服务项目申请表至学院办公室";
            commitOne(c,store,commitBatch,batchCtor,partCtor,g2,"甲",body,now);
            commitOne(c,store,commitBatch,batchCtor,partCtor,g3,"乙",body,now+34000);
            JSONObject copy=loadGroup(c,g3).get(0);
            check(copy.optBoolean("forwardExact") && !copy.optBoolean("active") && copy.getString("forwardOf").equals(loadGroup(c,g2).get(0).getString("id")),"cross-group protection");
            String g4=marker+"_s4";
            commitOne(c,store,commitBatch,batchCtor,partCtor,g4,"丙",body.replace("16:00","17:00"),now+35000);
            check(!loadGroup(c,g4).get(0).has("forwardOf"),"time conflict swallowed");
            result.putString("status","PASS Chinese time, location, evidence, change review, 15 to 16 same day, undo+replay guard, duplicate prevention and conflicting deadline isolation");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", android.util.Log.getStackTraceString(e));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
