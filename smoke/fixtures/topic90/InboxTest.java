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

            String marker = "专题九零测试" + System.currentTimeMillis();
            c.getSharedPreferences("campus", 0).edit()
                .putString("target", marker)
                .putLong("targetSetAt", System.currentTimeMillis() - 1000L)
                .putBoolean("auto", true)
                .commit();

            String g1 = marker + "_s1";
            String g2 = marker + "_s2";
            String g3 = marker + "_s3";

            // Wave 1 (listener end-to-end): 5-part example with interleaved aside, opener-alone, and file-first
            long tNow = System.currentTimeMillis();
            send(s, g1, "辅导员：同学们注意一下", null, null, tNow);
            send(s, g1, "辅导员：请大家填写社会实践报名表", null, null, tNow + 10);
            send(s, g1, "同学甲：收到", null, null, tNow + 20);
            send(s, g2, "辅导员：同学们注意一下", null, null, tNow + 30);
            send(s, g3, "[特别关心] 辅导员: [群文件]", null, null, tNow + 40);
            Thread.sleep(7400);

            // Wave 2: file + deadline continuation, opener hydration, and file-first hydration
            tNow = System.currentTimeMillis();
            send(s, g1, "辅导员：[群文件] 社会实践报名表.xlsx", null, null, tNow);
            send(s, g1, "辅导员：明天下午五点前交给班长", null, null, tNow + 10);
            send(s, g2, "辅导员：请大家填写社会实践报名表", null, null, tNow + 20);
            send(s, g3, "辅导员：@全体成员 合成实践评审结果已出", null, null, tNow + 30);
            Thread.sleep(7400);

            // Wave 3: trailing @全体成员 + duplicate dedup + remaining burst for g2
            tNow = System.currentTimeMillis();
            send(s, g1, "辅导员：@全体成员", null, null, tNow);
            send(s, g1, "辅导员：@全体成员", null, null, tNow + 10);
            send(s, g2, "辅导员：[群文件] 社会实践报名表.xlsx", null, null, tNow + 20);
            send(s, g2, "辅导员：明天下午五点前交给班长", null, null, tNow + 30);
            send(s, g2, "辅导员：@全体成员", null, null, tNow + 40);
            Thread.sleep(7400);

            // Verify Suite 1: 5-part example -> 1 item + 1 separate quiet chitchat
            List<JSONObject> s1Items = loadGroup(c, g1);
            check(s1Items.size() == 2, "s1 expected 2 items (1 notice + 1 aside), got " + s1Items.size());
            JSONObject s1Main = null;
            JSONObject s1Aside = null;
            for (int i = 0; i < s1Items.size(); i++) {
                JSONObject it = s1Items.get(i);
                if ("辅导员".equals(it.optString("sender"))) s1Main = it;
                else if ("同学甲".equals(it.optString("sender"))) s1Aside = it;
            }
            check(s1Main != null && s1Aside != null, "s1 senders");
            check(s1Aside.optBoolean("quiet") && s1Aside.optBoolean("isChitchat"), "s1 aside quiet chitchat");
            JSONArray s1Tl = s1Main.getJSONArray("timeline");
            check(s1Tl.length() == 5, "s1 timeline expected 5, got " + s1Tl.length());
            check(s1Tl.getJSONObject(0).getString("body").equals("同学们注意一下"), "s1 tl[0]");
            check(s1Tl.getJSONObject(1).getString("body").equals("请大家填写社会实践报名表"), "s1 tl[1]");
            check(s1Tl.getJSONObject(2).getString("body").equals("[群文件] 社会实践报名表.xlsx"), "s1 tl[2]");
            check(s1Tl.getJSONObject(3).getString("body").equals("明天下午五点前交给班长"), "s1 tl[3]");
            check(s1Tl.getJSONObject(4).getString("body").equals("@全体成员"), "s1 tl[4]");
            check(s1Main.optString("name").contains("社会实践报名表"), "s1 title=" + s1Main.optString("name"));
            check(!s1Main.optBoolean("isChitchat") && "deadline".equals(s1Main.optString("timeKind")), "s1 deadline");

            // Verify Suite 2a: opener-alone hydrated across waves into 1 item with 5 timeline parts
            List<JSONObject> s2Items = loadGroup(c, g2);
            check(s2Items.size() == 1, "s2 expected 1 item, got " + s2Items.size());
            JSONObject s2Main = s2Items.get(0);
            check(s2Main.getJSONArray("timeline").length() == 5, "s2 timeline=" + s2Main.getJSONArray("timeline").length());
            check(!s2Main.optBoolean("isChitchat") && !s2Main.optBoolean("quiet"), "s2 hydrated non-chitchat");
            check(s2Main.optString("name").contains("社会实践报名表"), "s2 title=" + s2Main.optString("name"));

            // Verify Suite 2b: attachment-first then body preserved
            List<JSONObject> s3Items = loadGroup(c, g3);
            check(s3Items.size() == 1, "s3 expected 1 item, got " + s3Items.size());
            JSONObject s3Main = s3Items.get(0);
            check(s3Main.getJSONArray("timeline").length() == 2, "s3 timeline=2");
            check(s3Main.getJSONArray("timeline").getJSONObject(0).getString("body").equals("[群文件]"), "s3 file first");
            check(!s3Main.optString("name").startsWith("[群文件]"), "s3 title not placeholder");

            // Suite 3: interleaved topics from the SAME sender across time (25-35 min later)
            String g4 = marker + "_s4";
            long base = System.currentTimeMillis() - 3600_000L;
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员",
                "【社会实践】请大家填写社会实践报名表，明天下午5点前提交", base);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员",
                "【期末考试】高等数学12月30日上午9点在教三-201举行", base + 20_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员",
                "[群文件] 社会实践报名表.xlsx", base + 25 * 60_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员",
                "高等数学考试补充说明：请携带学生证", base + 35 * 60_000L);
            List<JSONObject> s4Items = loadGroup(c, g4);
            check(s4Items.size() == 2, "s4 interleaved expected 2 items, got " + s4Items.size());
            JSONObject s4Practice = null;
            JSONObject s4Exam = null;
            for (int i = 0; i < s4Items.size(); i++) {
                JSONObject it = s4Items.get(i);
                if (it.optString("raw").contains("社会实践")) s4Practice = it;
                if (it.optString("raw").contains("期末考试")) s4Exam = it;
            }
            check(s4Practice != null && s4Exam != null && !s4Practice.getString("id").equals(s4Exam.getString("id")), "s4 distinct");
            check(s4Practice.optString("raw").contains("社会实践报名表.xlsx") && !s4Practice.optString("raw").contains("学生证"), "s4 practice file match");
            check(s4Exam.optString("raw").contains("学生证") && !s4Exam.optString("raw").contains("报名表.xlsx"), "s4 exam followup match");

            // Suite 4: unrelated sender, unrelated group, and distinct untitled topic never combine
            String g5 = marker + "_s5";
            String g6 = marker + "_s6";
            String gIgnored = "无关群" + System.currentTimeMillis();
            commitOne(c, store, commitBatch, batchCtor, partCtor, g5, "辅导员", "请大家填写社会实践报名表", base);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g5, "张老师", "[群文件] 社会实践报名表.xlsx", base + 5_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g5, "辅导员", "本周五下午两点在教三召开班会，请准时参加", base + 10_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g6, "辅导员", "[群文件] 社会实践报名表.xlsx", base + 12_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, gIgnored, "辅导员", "不应入库的无关通知", base + 15_000L);
            check(loadGroup(c, g5).size() == 3, "s5 expected 3 separate items, got " + loadGroup(c, g5).size());
            check(loadGroup(c, g6).size() == 1, "s6 expected 1 item");
            check(loadGroup(c, gIgnored).size() == 0, "ignored group must not commit");

            // Suite 5: high-confidence followup updates active task without overwriting manual edits
            String g7 = marker + "_s7";
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员",
                "【社会实践】请大家填写社会实践报名表，明天下午5点前提交", base);
            List<JSONObject> s7List = loadGroup(c, g7);
            check(s7List.size() == 1, "s7 initial");
            JSONObject s7Task = s7List.get(0);
            String s7Id = s7Task.getString("id");
            long s7OrigAt = s7Task.getLong("at");
            s7Task.put("active", true)
                .put("name", "手动社会实践标题")
                .put("note", "手动备注：先找组长签字")
                .put("place", "")
                .put("remindMinutes", 15);
            save.invoke(store, c, s7Task);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员",
                "社会实践报名表补充说明：地点：教三-201，扫码登记 https://example.org/reg", base + 15 * 60_000L);
            s7Task = (JSONObject) find.invoke(store, c, s7Id);
            check(loadGroup(c, g7).size() == 1, "s7 merged into active task");
            check("手动社会实践标题".equals(s7Task.getString("name")), "s7 manual name preserved");
            check(s7Task.getInt("remindMinutes") == 15, "s7 manual remind preserved");
            check(s7Task.getLong("at") == s7OrigAt, "s7 time preserved");
            check(s7Task.optString("note").contains("手动备注：先找组长签字") && s7Task.optString("note").contains("教三-201"), "s7 note merged");
            check(s7Task.optString("place").contains("教三-201"), "s7 blank place filled");
            // Followup with another location must NOT overwrite existing non-blank place
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员",
                "社会实践报名表补充说明：也可在教四-101咨询", base + 20 * 60_000L);
            s7Task = (JSONObject) find.invoke(store, c, s7Id);
            check(s7Task.optString("place").contains("教三-201"), "s7 non-blank place preserved");

            // Suite 6: linked multi-step child task updated safely without overwriting manual edits
            String g8 = marker + "_s8";
            c.getSharedPreferences("campus", 0).edit().putBoolean("auto", false).commit();
            commitOne(c, store, commitBatch, batchCtor, partCtor, g8, "辅导员",
                "请于12月28日前完成社会实践报名，12月30日前提交实践策划书，1月3日下午参加实践答辩。", base);
            List<JSONObject> s8List = loadGroup(c, g8);
            check(s8List.size() == 1, "s8 parent");
            JSONObject s8Parent = s8List.get(0);
            JSONArray s8Steps = s8Parent.getJSONArray("steps");
            check(s8Steps.length() == 3, "s8 steps=3");
            String step2Id = s8Steps.getJSONObject(1).getString("id");
            JSONObject addReq = new JSONObject()
                .put("op", "add")
                .put("id", s8Parent.getString("id"))
                .put("rev", s8Parent.optString("threadRev"))
                .put("ids", new JSONArray().put(step2Id));
            apply.invoke(plan, c, addReq);
            JSONObject child = (JSONObject) find.invoke(store, c, step2Id);
            check(child != null && child.optBoolean("active"), "s8 child added");
            long childOrigAt = child.getLong("at");
            child.put("name", "手动策划书").put("note", "手动附封面").put("place", "").put("remindMinutes", 60);
            save.invoke(store, c, child);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g8, "辅导员",
                "实践策划书补充说明：地点：教三-305，电子版发班长邮箱", base + 30 * 60_000L);
            JSONObject updatedParent = (JSONObject) find.invoke(store, c, s8Parent.getString("id"));
            check(updatedParent.getJSONArray("timeline").length() == 2, "s8 parent timeline updated");
            child = (JSONObject) find.invoke(store, c, step2Id);
            check("手动策划书".equals(child.getString("name")), "s8 child manual name preserved");
            check(child.getInt("remindMinutes") == 60, "s8 child manual remind preserved");
            check(child.getLong("at") == childOrigAt, "s8 child time preserved");
            check(child.optString("note").contains("手动附封面") && child.optString("note").contains("教三-305"), "s8 child note appended");
            check(child.optString("place").contains("教三-305"), "s8 child blank place filled");

            // Suite 7: cancellation / reschedule / deadline change -> proposal workflow, no destructive auto-change
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员",
                "社会实践报名表截止时间延后至1月3日18:00", base + 40 * 60_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员",
                "社会实践答辩改期至1月5日下午三点", base + 41 * 60_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员",
                "原定社会实践报名表提交取消", base + 42 * 60_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员",
                "本次社会实践活动不再举行", base + 43 * 60_000L);

            s7Task = (JSONObject) find.invoke(store, c, s7Id);
            check(s7Task.getLong("at") == s7OrigAt && !s7Task.optBoolean("done") && !s7Task.optBoolean("cancelled"),
                "s7 no destructive mutation before confirmation");
            List<JSONObject> s7All = loadGroup(c, g7);
            check(s7All.size() == 5, "s7 expected 1 task + 4 proposals, got " + s7All.size());
            JSONObject deadlineProp = null;
            JSONObject rescheduleProp = null;
            JSONObject cancelProp1 = null;
            JSONObject cancelProp2 = null;
            for (int i = 0; i < s7All.size(); i++) {
                JSONObject it = s7All.get(i);
                String raw = it.optString("raw");
                if (raw.contains("延后至1月3日")) deadlineProp = it;
                else if (raw.contains("改期至1月5日")) rescheduleProp = it;
                else if (raw.contains("提交取消")) cancelProp1 = it;
                else if (raw.contains("不再举行")) cancelProp2 = it;
            }
            check(deadlineProp != null && !deadlineProp.optBoolean("active") && deadlineProp.optBoolean("reviewOnly"), "deadline proposal pending");
            check("时间".equals(deadlineProp.getJSONObject("proposal").getString("type")) &&
                deadlineProp.getJSONObject("proposal").optLong("at") > 0L &&
                deadlineProp.getJSONObject("proposal").optBoolean("timed"), "deadline proposal parsed");
            check(rescheduleProp != null && "时间".equals(rescheduleProp.getJSONObject("proposal").getString("type")) &&
                rescheduleProp.getJSONObject("proposal").optLong("at") > 0L, "reschedule proposal parsed");
            check(cancelProp1 != null && "取消".equals(cancelProp1.getJSONObject("proposal").getString("type")), "cancel1 proposal");
            check(cancelProp2 != null && "取消".equals(cancelProp2.getJSONObject("proposal").getString("type")), "cancel2 proposal");

            // Confirm deadline change via existing proposal workflow
            JSONObject applyDeadline = new JSONObject()
                .put("op", "apply")
                .put("id", deadlineProp.getString("id"))
                .put("rev", deadlineProp.optString("threadRev"))
                .put("target", s7Id)
                .put("oldAt", s7Task.getLong("at"))
                .put("oldPlace", s7Task.optString("place"));
            apply.invoke(plan, c, applyDeadline);
            s7Task = (JSONObject) find.invoke(store, c, s7Id);
            check(s7Task.getLong("at") == deadlineProp.getJSONObject("proposal").getLong("at"), "deadline confirmed");
            check(s7Task.getJSONArray("changes").length() == 1, "change log 1");

            // Confirm cancellation via existing proposal workflow
            JSONObject applyCancel = new JSONObject()
                .put("op", "apply")
                .put("id", cancelProp1.getString("id"))
                .put("rev", cancelProp1.optString("threadRev"))
                .put("target", s7Id)
                .put("oldAt", s7Task.getLong("at"))
                .put("oldPlace", s7Task.optString("place"));
            apply.invoke(plan, c, applyCancel);
            s7Task = (JSONObject) find.invoke(store, c, s7Id);
            check(s7Task.optBoolean("cancelled") && s7Task.optBoolean("done"), "cancel confirmed");
            check(s7Task.getJSONArray("changes").length() == 2, "change log 2");

            // Suite 8: manual split & join preserved and manual arrange blocks subsequent auto-merge
            String s1Id = s1Main.getString("id");
            JSONObject splitReq = new JSONObject()
                .put("id", s1Id)
                .put("idRev", s1Main.getString("threadRev"))
                .put("operation", "split")
                .put("index", 4);
            arrange.invoke(timeline, c, splitReq);
            s1Main = (JSONObject) find.invoke(store, c, s1Id);
            check(s1Main.getJSONArray("timeline").length() == 4 && s1Main.optBoolean("manualArrange"), "s8 manual split");
            commitOne(c, store, commitBatch, batchCtor, partCtor, g1, "辅导员",
                "社会实践报名表补充说明：手动整理后不应再自动并入", System.currentTimeMillis());
            s1Main = (JSONObject) find.invoke(store, c, s1Id);
            check(s1Main.getJSONArray("timeline").length() == 4, "manualArrange blocked auto-merge");
            JSONObject splitOut = null;
            List<JSONObject> s1After = loadGroup(c, g1);
            for (int i = 0; i < s1After.size(); i++) {
                JSONObject it = s1After.get(i);
                if (!it.getString("id").equals(s1Id) && "@全体成员".equals(it.optString("raw"))) {
                    splitOut = it;
                }
            }
            check(splitOut != null, "split item located");
            JSONObject joinReq = new JSONObject()
                .put("id", s1Id)
                .put("idRev", s1Main.getString("threadRev"))
                .put("operation", "join")
                .put("other", splitOut.getString("id"))
                .put("otherRev", splitOut.getString("threadRev"));
            arrange.invoke(timeline, c, joinReq);
            s1Main = (JSONObject) find.invoke(store, c, s1Id);
            check(s1Main.getJSONArray("timeline").length() == 5, "s8 manual join restored 5 rows");

            result.putString(
                "status",
                "PASS v0.9.0 5-part example, opener/file hydration, interleaved topics, isolation, safe active/linked task updates, change proposals, manual split/join"
            );
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", android.util.Log.getStackTraceString(e));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
