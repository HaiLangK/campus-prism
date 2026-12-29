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

    private void commitLines(
        Context c,
        Object store,
        Method commitBatch,
        Constructor<?> batchCtor,
        Constructor<?> partCtor,
        String group,
        String sender,
        List<String> bodies,
        long firstTs,
        long lastTs
    ) throws Exception {
        List<Object> parts = new ArrayList<Object>();
        long step = bodies.size() > 1 ? Math.max(1L, (lastTs - firstTs) / (bodies.size() - 1)) : 0L;
        for (int i = 0; i < bodies.size(); i++) {
            parts.add(partCtor.newInstance(sender, bodies.get(i), firstTs + i * step, null));
        }
        List<String> emptyStr = Collections.emptyList();
        Object batch = batchCtor.newInstance(group, sender, bodies, emptyStr, firstTs, lastTs, emptyStr, parts);
        commitBatch.invoke(store, c, batch);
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
        commitLines(c, store, commitBatch, batchCtor, partCtor, group, sender, Collections.singletonList(body), ts, ts);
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

            Class<?> batchCls = cl.loadClass("com.campus.noticetodo.service.NoticeBatch");
            Class<?> partCls = cl.loadClass("com.campus.noticetodo.service.NoticePart");
            Constructor<?> batchCtor = batchCls.getConstructor(
                String.class, String.class, List.class, List.class, long.class, long.class, List.class, List.class);
            Constructor<?> partCtor = partCls.getConstructor(String.class, String.class, long.class, String.class);
            Method commitBatch = stCls.getMethod("commitNoticeBatch", Context.class, batchCls);

            Class<?> inboxCls = cl.loadClass("com.campus.noticetodo.service.NoticeInbox");
            Class<?> incomingCls = cl.loadClass("com.campus.noticetodo.service.IncomingNotice");
            Constructor<?> incomingCtor = incomingCls.getConstructor(String.class, String.class, String.class);
            Class<?> fn1Cls = cl.loadClass("kotlin.jvm.functions.Function1");
            Method inboxAccept = inboxCls.getMethod("accept", incomingCls, String.class, long.class, fn1Cls);
            Method inboxDrain = inboxCls.getMethod("drainAll");
            Method batchSnippets = batchCls.getMethod("getTextSnippets");
            Method batchSupplementary = batchCls.getMethod("getSupplementary");

            Class<?> tlCls = cl.loadClass("com.campus.campus_prism.Timeline");
            Object timeline = tlCls.getField("INSTANCE").get(null);
            Method arrange = tlCls.getMethod("arrange", Context.class, JSONObject.class);

            String marker = "线程九二测试" + System.currentTimeMillis();
            c.getSharedPreferences("campus", 0).edit()
                .putString("target", marker)
                .putLong("targetSetAt", System.currentTimeMillis() - 1000L)
                .putBoolean("auto", true)
                .commit();

            String g1 = marker + "_s1";
            String g2 = marker + "_s2";
            String g3 = marker + "_s3";

            // Wave 1 (listener end-to-end):
            // g1: 明天下午三点开班会 + interleaved aside
            // g2: [有人@我] @全体成员 split before bare file + notice
            // g3: named file before @全体成员 + body + deadline continuation
            long tNow = System.currentTimeMillis();
            send(s, g1, "辅导员：明天下午三点开班会", null, null, tNow);
            send(s, g1, "同学甲：收到", null, null, tNow + 20);
            send(s, g2, "[有人@我] 辅导员：@全体成员", null, null, tNow + 30);
            send(s, g3, "[特别关心] 辅导员: [群文件] 社会实践报名表.xlsx", null, null, tNow + 40);
            Thread.sleep(7400);

            // Wave 2:
            // g1: 地点在教四302 following 明天下午三点开班会
            // g2: bare [群文件] after @全体成员 (before body)
            // g3: @全体成员 between file and body
            tNow = System.currentTimeMillis();
            send(s, g1, "辅导员：地点在教四302", null, null, tNow);
            send(s, g2, "辅导员：[群文件]", null, null, tNow + 20);
            send(s, g3, "辅导员：@全体成员", null, null, tNow + 30);
            Thread.sleep(7400);

            // Wave 3:
            // g1: trailing @全体成员 + trailing named file after notice
            // g2: notice body + bare room continuation
            // g3: notice body + deadline continuation
            tNow = System.currentTimeMillis();
            send(s, g1, "辅导员：@全体成员", null, null, tNow);
            send(s, g1, "辅导员：[群文件] 班会材料.pdf", null, null, tNow + 20);
            send(s, g2, "辅导员：明天下午三点开班会", null, null, tNow + 30);
            send(s, g2, "辅导员：教四302", null, null, tNow + 40);
            send(s, g3, "辅导员：请大家填写社会实践报名表", null, null, tNow + 50);
            send(s, g3, "辅导员：明天下午五点前交给班长", null, null, tNow + 60);
            Thread.sleep(7400);

            // Verify Suite 1a (g1): 明天下午三点开班会 + 地点在教四302 + @全体成员 + file after notice -> 1 item + 1 aside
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
            check(s1Aside.optBoolean("quiet") && s1Aside.optBoolean("isChitchat"), "s1 aside quiet");
            JSONArray s1Tl = s1Main.getJSONArray("timeline");
            check(s1Tl.length() == 4, "s1 timeline expected 4, got " + s1Tl.length());
            check("明天下午三点开班会".equals(s1Tl.getJSONObject(0).getString("body")), "s1 tl[0]");
            check("地点在教四302".equals(s1Tl.getJSONObject(1).getString("body")), "s1 tl[1]");
            check("@全体成员".equals(s1Tl.getJSONObject(2).getString("body")), "s1 tl[2]");
            check("[群文件] 班会材料.pdf".equals(s1Tl.getJSONObject(3).getString("body")), "s1 tl[3]");
            check(s1Main.optString("name").contains("班会"), "s1 title=" + s1Main.optString("name"));
            check(s1Main.optString("place").contains("教四302"), "s1 place=" + s1Main.optString("place"));
            check(s1Main.optString("raw").contains("班会材料.pdf"), "s1 raw has file");

            // Verify Suite 1b (g2): @全体成员 + bare [群文件] hydrated by body + bare room continuation
            List<JSONObject> s2Items = loadGroup(c, g2);
            check(s2Items.size() == 1, "s2 expected 1 item, got " + s2Items.size());
            JSONObject s2Main = s2Items.get(0);
            check(s2Main.getJSONArray("timeline").length() == 4, "s2 timeline=" + s2Main.getJSONArray("timeline").length());
            check(s2Main.optString("name").contains("班会") && !s2Main.optString("name").startsWith("@") &&
                !s2Main.optString("name").startsWith("[群文件]"), "s2 title=" + s2Main.optString("name"));
            check(s2Main.optString("place").contains("教四302"), "s2 place=" + s2Main.optString("place"));

            // Verify Suite 1c (g3): named file + @全体成员 + body + deadline continuation hydrated into 1 item
            List<JSONObject> s3Items = loadGroup(c, g3);
            check(s3Items.size() == 1, "s3 expected 1 item, got " + s3Items.size());
            JSONObject s3Main = s3Items.get(0);
            check(s3Main.getJSONArray("timeline").length() == 4, "s3 timeline=" + s3Main.getJSONArray("timeline").length());
            check(s3Main.optString("name").contains("社会实践报名表"), "s3 title=" + s3Main.optString("name"));
            check("deadline".equals(s3Main.optString("timeKind")), "s3 deadline=" + s3Main.optString("timeKind"));

            // Suite 2: Short continuations & inline @全体成员 split vs unrelated topics (delayed commits)
            String g4 = marker + "_s4";
            long base = System.currentTimeMillis() - 3600_000L;
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员", "明天下午三点开班会", base);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员", "地点在教四302", base + 20_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员", "记得带笔记本", base + 40_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员", "请大家准时参加，不要迟到", base + 60_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g4, "辅导员", "@全体成员 附件见群文件", base + 80_000L);
            List<JSONObject> s4Items = loadGroup(c, g4);
            check(s4Items.size() == 1, "s4 expected 1 merged item, got " + s4Items.size());
            JSONObject s4Main = s4Items.get(0);
            check(s4Main.getJSONArray("timeline").length() == 5, "s4 timeline=5, got " + s4Main.getJSONArray("timeline").length());
            check(s4Main.optString("place").contains("教四302"), "s4 place=" + s4Main.optString("place"));

            // Suite 3: Prevent unrelated topics (even with leading @全体成员 or conflicting named file)
            String g5 = marker + "_s5";
            commitOne(c, store, commitBatch, batchCtor, partCtor, g5, "辅导员", "明天下午三点开班会", base);
            commitLines(c, store, commitBatch, batchCtor, partCtor, g5, "辅导员",
                Arrays.asList("@全体成员", "请大家本周五前领取教材"), base + 20_000L, base + 21_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g5, "辅导员", "周五下午两点到体育馆领取毕业照", base + 30_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g5, "辅导员", "[群文件] 高数期末复习资料.pdf", base + 40_000L);
            List<JSONObject> s5Items = loadGroup(c, g5);
            check(s5Items.size() == 4, "s5 unrelated topics must stay 4 separate items, got " + s5Items.size());

            // Suite 4: NoticeInbox burst-level rules (short continuation, unrelated split, file conflict, change/cancel, sender)
            final List<Object> emitted = new ArrayList<Object>();
            Object emitFn = Proxy.newProxyInstance(cl, new Class<?>[]{fn1Cls}, new InvocationHandler() {
                public Object invoke(Object proxy, Method method, Object[] args) {
                    String name = method.getName();
                    if ("invoke".equals(name) && args != null && args.length == 1) {
                        emitted.add(args[0]);
                        return null;
                    }
                    if ("hashCode".equals(name)) return System.identityHashCode(proxy);
                    if ("equals".equals(name)) return args != null && args.length == 1 && proxy == args[0];
                    if ("toString".equals(name)) return "EmitFn";
                    return null;
                }
            });
            Object inbox = inboxCls.getConstructor().newInstance();
            // 4a: 明天下午三点开班会 + 地点在教四302 -> 1 burst batch
            emitted.clear();
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "明天下午三点开班会"), null, 1000L, emitFn);
            Object b4a = inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "地点在教四302"), null, 3000L, emitFn);
            check(emitted.isEmpty() && ((List<?>) batchSnippets.invoke(b4a)).size() == 2, "burst 4a merge");
            // 4b: followed by unrelated topic -> flushes previous
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "周五下午两点到体育馆领取毕业照"), null, 4500L, emitFn);
            check(emitted.size() == 1, "burst 4b unrelated topic flushed");
            inboxDrain.invoke(inbox);

            // 4c: conflicting named file before notice -> must not merge in burst
            emitted.clear();
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "[群文件] 高数期末复习资料.pdf"), null, 10_000L, emitFn);
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "明天下午三点开班会"), null, 12_000L, emitFn);
            check(emitted.size() == 1, "burst 4c conflicting file before notice flushed");
            inboxDrain.invoke(inbox);

            // 4d: change (incl 改成) and cancel never merge in burst, neither into nor after
            emitted.clear();
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "明天下午三点开班会"), null, 20_000L, emitFn);
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "地点改成教五101"), null, 21_500L, emitFn);
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "原定班会取消"), null, 23_000L, emitFn);
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "周五下午提交实验报告"), null, 24_500L, emitFn);
            check(emitted.size() == 3, "burst 4d changes/cancels never merge, emitted=" + emitted.size());
            inboxDrain.invoke(inbox);

            // 4e: different sender never mixes in burst
            emitted.clear();
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "明天下午三点开班会"), null, 30_000L, emitFn);
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "张老师", "地点在教四302"), null, 31_000L, emitFn);
            check(emitted.size() == 1, "burst 4e sender isolation");
            inboxDrain.invoke(inbox);

            // 4f: @全体成员 + new topic batch is NOT supplementary
            emitted.clear();
            inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "@全体成员"), null, 40_000L, emitFn);
            Object b4f = inboxAccept.invoke(inbox, incomingCtor.newInstance("测试群A", "辅导员", "请大家本周五前领取教材"), null, 41_000L, emitFn);
            check(!((Boolean) batchSupplementary.invoke(b4f)).booleanValue(), "burst 4f @all+newTopic not supplementary");
            inboxDrain.invoke(inbox);

            // Suite 5: Sender isolation, group isolation, and interleaved topics across time
            String g6 = marker + "_s6";
            String g7 = marker + "_s7";
            commitOne(c, store, commitBatch, batchCtor, partCtor, g6, "辅导员", "明天下午三点开班会", base);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g6, "张老师", "地点在教四302", base + 5_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g7, "辅导员", "地点在教四302", base + 8_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g6, "辅导员", "@全体成员", base + 12_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g6, "辅导员", "地点在教四302", base + 20_000L);
            List<JSONObject> s6Items = loadGroup(c, g6);
            List<JSONObject> s7Items = loadGroup(c, g7);
            check(s6Items.size() == 2, "s6 sender isolation expected 2 items, got " + s6Items.size());
            check(s7Items.size() == 1, "s7 group isolation expected 1 item, got " + s7Items.size());
            JSONObject s6Counselor = null;
            JSONObject s6Zhang = null;
            for (int i = 0; i < s6Items.size(); i++) {
                JSONObject it = s6Items.get(i);
                if ("辅导员".equals(it.optString("sender"))) s6Counselor = it;
                else if ("张老师".equals(it.optString("sender"))) s6Zhang = it;
            }
            check(s6Counselor != null && s6Zhang != null, "s6 both senders present");
            check(s6Counselor.getJSONArray("timeline").length() == 3, "s6 counselor timeline=3");
            check(s6Zhang.getJSONArray("timeline").length() == 1, "s6 zhang untouched timeline=1");
            check(s6Counselor.optString("place").contains("教四302"), "s6 counselor place");

            // Interleaved topics + synonym match across 25-35 min
            String g8 = marker + "_s8";
            commitOne(c, store, commitBatch, batchCtor, partCtor, g8, "辅导员",
                "【社会实践】请大家填写社会实践报名表，明天下午5点前提交", base);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g8, "辅导员",
                "【期末考试】高等数学12月30日上午9点在教三-201举行", base + 20_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g8, "辅导员",
                "[群文件] 社会实践报名表.xlsx", base + 25 * 60_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g8, "辅导员",
                "高等数学考试补充说明：请携带学生证", base + 35 * 60_000L);
            List<JSONObject> s8Items = loadGroup(c, g8);
            check(s8Items.size() == 2, "s8 interleaved expected 2 items, got " + s8Items.size());

            // Suite 6: Never merge changes/cancels across waves (including 改成, 改到, 取消, 不再举行)
            String g9 = marker + "_s9";
            commitOne(c, store, commitBatch, batchCtor, partCtor, g9, "辅导员", "明天下午三点开班会", base);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g9, "辅导员", "地点在教四302", base + 15_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g9, "辅导员", "地点改成教五101", base + 30_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g9, "辅导员", "班会时间改到明天下午四点", base + 45_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g9, "辅导员", "原定班会取消", base + 60_000L);
            commitOne(c, store, commitBatch, batchCtor, partCtor, g9, "辅导员", "本次班会不再举行", base + 75_000L);
            List<JSONObject> s9Items = loadGroup(c, g9);
            check(s9Items.size() == 5, "s9 expected 1 notice + 4 unmerged changes/cancels, got " + s9Items.size());
            JSONObject s9Main = s9Items.get(0);
            check(s9Main.getJSONArray("timeline").length() == 2, "s9 main timeline untouched=2");
            check(s9Main.optString("place").contains("教四302"), "s9 main place preserved=" + s9Main.optString("place"));
            check(!s9Main.optString("raw").contains("改成") && !s9Main.optString("raw").contains("取消"), "s9 main raw clean");

            // Manual split/join still works on v0.9.2 merged thread
            String s1Id = s1Main.getString("id");
            JSONObject splitReq = new JSONObject()
                .put("id", s1Id)
                .put("idRev", s1Main.getString("threadRev"))
                .put("operation", "split")
                .put("index", 2);
            arrange.invoke(timeline, c, splitReq);
            s1Main = (JSONObject) find.invoke(store, c, s1Id);
            check(s1Main.getJSONArray("timeline").length() == 3 && s1Main.optBoolean("manualArrange"), "s6 manual split");

            result.putString(
                "status",
                "PASS v0.9.2 contextual merge: file before/after, location continuation, @all split, short continuations, unrelated/sender/group isolation, change/cancel guard"
            );
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", android.util.Log.getStackTraceString(e));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
