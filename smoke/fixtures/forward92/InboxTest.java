package com.campus.previewtest;

import android.app.*;
import android.content.*;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.os.*;
import org.json.*;
import java.lang.reflect.*;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;

public class InboxTest extends Instrumentation {
    private static final String PKG = "com.campus.campus_prism";
    private static final String PREFIX = "fwd92-";
    private static final long HOUR_MS = 3600_000L;

    private Context c;
    private Object store;
    private Object matcher;
    private Method dbMethod;
    private Method saveMethod;
    private Method findItemMethod;
    private Method matchFindMethod;
    private ExecutorService worker;

    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    private void check(boolean pass, String msg) {
        if (!pass) throw new AssertionError(msg);
    }

    private void save(JSONObject item) throws Exception {
        saveMethod.invoke(store, c, item);
    }

    private JSONObject findItem(String id) throws Exception {
        return (JSONObject) findItemMethod.invoke(store, c, id);
    }

    private JSONObject match(JSONObject incoming) throws Exception {
        return (JSONObject) matchFindMethod.invoke(matcher, c, incoming);
    }

    private SQLiteDatabase db() throws Exception {
        return (SQLiteDatabase) dbMethod.invoke(store, c);
    }

    private int countItems() throws Exception {
        Cursor cur = db().rawQuery("SELECT COUNT(*) FROM items", null);
        try {
            return cur.moveToFirst() ? cur.getInt(0) : 0;
        } finally {
            cur.close();
        }
    }

    private void cleanupFixtureRows() throws Exception {
        if (dbMethod != null && store != null && c != null) {
            db().delete("items", "id LIKE ?", new String[]{PREFIX + "%"});
        }
    }

    private void drainWorker() throws Exception {
        if (worker != null) {
            worker.submit(new Runnable() {
                public void run() {}
            }).get(10, TimeUnit.SECONDS);
        }
    }

    private JSONObject makeInboxItem(
        String id,
        String group,
        String raw,
        long created,
        long at,
        boolean timed,
        String place,
        boolean active,
        boolean done,
        boolean archived
    ) throws Exception {
        JSONObject j = new JSONObject()
            .put("id", id)
            .put("name", raw.length() > 28 ? raw.substring(0, 28) : raw)
            .put("raw", raw)
            .put("place", place)
            .put("note", raw)
            .put("group", group)
            .put("sender", "模拟辅导员")
            .put("tag", "事务通知")
            .put("at", at)
            .put("created", created)
            .put("updated", created)
            .put("timed", timed)
            .put("active", active)
            .put("done", done)
            .put("archived", archived)
            .put("cancelled", false)
            .put("remindMinutes", -1)
            .put("inbox", true);
        return j;
    }

    public void onStart() {
        Bundle out = new Bundle();
        try {
            c = getTargetContext();
            ClassLoader cl = c.getClassLoader();

            Class<?> storeCls = cl.loadClass(PKG + ".Store");
            store = storeCls.getField("INSTANCE").get(null);
            dbMethod = storeCls.getMethod("db", Context.class);
            saveMethod = storeCls.getMethod("save", Context.class, JSONObject.class);
            findItemMethod = storeCls.getMethod("findItem", Context.class, String.class);
            worker = (ExecutorService) storeCls.getMethod("getWorker").invoke(store);

            Class<?> matcherCls = cl.loadClass(PKG + ".ForwardMatcher");
            matcher = matcherCls.getField("INSTANCE").get(null);
            matchFindMethod = matcherCls.getMethod("find", Context.class, JSONObject.class);

            cleanupFixtureRows();

            ZoneId zone = ZoneId.systemDefault();
            LocalDate baseDay = LocalDate.of(2026, 12, 27);
            long t0 = baseDay.atTime(14, 0).atZone(zone).toInstant().toEpochMilli();
            long eventDec28 = LocalDate.of(2026, 12, 28).atTime(15, 0).atZone(zone).toInstant().toEpochMilli();
            long deadlineDec29 = LocalDate.of(2026, 12, 29).atTime(18, 0).atZone(zone).toInstant().toEpochMilli();
            long examDec29 = LocalDate.of(2026, 12, 29).atTime(14, 0).atZone(zone).toInstant().toEpochMilli();

            // 1. Seed primary original in Group A (t0 - 5h) and a later cross-group copy in Group B (t0 - 1h)
            String lectureOrigId = PREFIX + "lecture-orig";
            String lectureLaterId = PREFIX + "lecture-later";
            String lectureRaw = "【人工智能前沿讲座】12月28日15:00在九龙湖大礼堂举行，请各位同学携带学生证准时参加。";
            save(makeInboxItem(lectureOrigId, "模拟学院通知群", lectureRaw, t0 - 5 * HOUR_MS, eventDec28, true, "九龙湖大礼堂", false, false, false));
            save(makeInboxItem(lectureLaterId, "模拟年级通知群", "转发：" + lectureRaw, t0 - 1 * HOUR_MS, eventDec28, true, "九龙湖大礼堂", false, false, false));

            // 2. Superficial forwarding / mentions / punctuation / full-width / footer -> returns EARLIEST original
            JSONObject incSuperficial = makeInboxItem(
                PREFIX + "inc-1",
                "模拟计算机1班群",
                "@全体成员 转发学院通知：\n【重要通知】【人工智能前沿讲座】12月28日 15：00 在九龙湖大礼堂举行，请各位同学携带学生证准时参加！\n请相互转告",
                t0,
                eventDec28,
                true,
                "九龙湖大礼堂",
                false,
                false,
                false
            );
            String beforeIncomingStr = incSuperficial.toString();
            String beforeOrigStr = findItem(lectureOrigId).toString();
            int beforeCount = countItems();

            JSONObject res1 = match(incSuperficial);
            check(res1 != null, "superficial forward should match");
            check(lectureOrigId.equals(res1.optString("id")), "should pick earliest original, got: " + res1.optString("id"));
            // Non-mutation checks
            check(beforeIncomingStr.equals(incSuperficial.toString()), "incoming item was mutated");
            check(beforeOrigStr.equals(findItem(lectureOrigId).toString()), "stored original item was mutated");
            check(beforeCount == countItems(), "database item count changed during read-only find");

            // 3. Strong near match with same topic / action / time (relative time + Chinese numeral clock)
            JSONObject incNear = makeInboxItem(
                PREFIX + "inc-2",
                "模拟软件2班群",
                "@全体成员 转发：明天下午三点在九龙湖大礼堂有人工智能前沿讲座，请大家带好学生证按时参加",
                t0,
                eventDec28,
                true,
                "九龙湖大礼堂",
                false,
                false,
                false
            );
            JSONObject res2 = match(incNear);
            check(res2 != null && lectureOrigId.equals(res2.optString("id")), "strong near match should return earliest original");

            // 4. Active (non-done, non-archived) inbox item IS eligible + synonym action near match
            String grantId = PREFIX + "grant-active";
            save(makeInboxItem(
                grantId,
                "模拟学工通知群",
                "【国家奖学金】请于12月29日18:00前提交国家奖学金申请表至学工办",
                t0 - 3 * HOUR_MS,
                deadlineDec29,
                true,
                "学工办",
                true,
                false,
                false
            ));
            JSONObject incGrant = makeInboxItem(
                PREFIX + "inc-grant",
                "模拟计算机1班群",
                "转发：12月29日下午6点前务必把国家奖学金申请表交到学工办",
                t0,
                deadlineDec29,
                true,
                "学工办",
                false,
                false,
                false
            );
            JSONObject resGrant = match(incGrant);
            check(resGrant != null && grantId.equals(resGrant.optString("id")), "active non-done original should match");

            // 5. Same group (exact & with QQ count suffix) must NOT match
            JSONObject incSameGroup = makeInboxItem(
                PREFIX + "inc-same-grp",
                "模拟学院通知群（3条消息）",
                lectureRaw,
                t0,
                eventDec28,
                true,
                "九龙湖大礼堂",
                false,
                false,
                false
            );
            // Delete lectureLaterId first so only 模拟学院通知群 has this notice
            db().delete("items", "id=?", new String[]{lectureLaterId});
            check(match(incSameGroup) == null, "same group (with count suffix) must not match");

            // 6. Outside 24h window & newer-than-incoming must NOT match
            String oldId = PREFIX + "old-25h";
            String oldRaw = "【数学建模竞赛】请于12月30日20:00前完成数学建模竞赛团队报名登记";
            save(makeInboxItem(oldId, "模拟竞赛通知群", oldRaw, t0 - 25 * HOUR_MS, deadlineDec29 + HOUR_MS, true, "", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-old", "模拟班群B", oldRaw, t0, deadlineDec29 + HOUR_MS, true, "", false, false, false)) == null,
                "candidate older than 24h must not match");

            String futureId = PREFIX + "future-cand";
            String futureRaw = "【创新创业大赛】请于12月30日19:00前提交创新创业项目计划书";
            save(makeInboxItem(futureId, "模拟竞赛通知群", futureRaw, t0 + HOUR_MS, deadlineDec29 + HOUR_MS, true, "", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-future", "模拟班群B", futureRaw, t0, deadlineDec29 + HOUR_MS, true, "", false, false, false)) == null,
                "candidate newer than incoming must not match");

            // 7. Numeric differences (room, clock, date, ordinal, decimal, alphanumeric code) must NOT match
            save(makeInboxItem(PREFIX + "num-room", "模拟教务通知群", "12月29日14:00在教三-201举行高等数学期中答疑", t0 - 2 * HOUR_MS, examDec29, true, "教三-201", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-num-room", "模拟班群B", "12月29日14:00在教三-202举行高等数学期中答疑", t0, examDec29, true, "教三-202", false, false, false)) == null,
                "different room number must not match");

            check(match(makeInboxItem(PREFIX + "inc-num-clock", "模拟班群B", "【人工智能前沿讲座】12月28日16:00在九龙湖大礼堂举行，请各位同学携带学生证准时参加。", t0, eventDec28 + HOUR_MS, true, "九龙湖大礼堂", false, false, false)) == null,
                "different clock hour must not match");

            check(match(makeInboxItem(PREFIX + "inc-num-date", "模拟班群B", "【人工智能前沿讲座】12月29日15:00在九龙湖大礼堂举行，请各位同学携带学生证准时参加。", t0, eventDec28 + 24 * HOUR_MS, true, "九龙湖大礼堂", false, false, false)) == null,
                "different date must not match");

            save(makeInboxItem(PREFIX + "num-ord", "模拟课程通知群", "请于12月29日18:00前提交第1次数据结构实验报告", t0 - 2 * HOUR_MS, deadlineDec29, true, "", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-num-ord", "模拟班群B", "请于12月29日18:00前提交第2次数据结构实验报告", t0, deadlineDec29, true, "", false, false, false)) == null,
                "different ordinal number must not match");

            save(makeInboxItem(PREFIX + "num-dec", "模拟学工通知群", "【奖学金评定】绩点3.5以上同学请于12月29日18:00前提交评选材料", t0 - 2 * HOUR_MS, deadlineDec29, true, "", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-num-dec", "模拟班群B", "【奖学金评定】绩点3.8以上同学请于12月29日18:00前提交评选材料", t0, deadlineDec29, true, "", false, false, false)) == null,
                "different decimal threshold must not match");

            save(makeInboxItem(PREFIX + "num-code", "模拟教务通知群", "12月29日14:00在教学楼A201举行编译原理实验指导", t0 - 2 * HOUR_MS, examDec29, true, "教学楼A201", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-num-code", "模拟班群B", "12月29日14:00在教学楼B201举行编译原理实验指导", t0, examDec29, true, "教学楼B201", false, false, false)) == null,
                "different alphanumeric room code must not match");

            // 8. Negation & polarity conflicts must NOT match
            check(match(makeInboxItem(PREFIX + "inc-neg-1", "模拟班群B", "【人工智能前沿讲座】12月28日15:00在九龙湖大礼堂举行，本班不用参加", t0, eventDec28, true, "九龙湖大礼堂", false, false, false)) == null,
                "negated attendance must not match positive original");
            check(match(makeInboxItem(PREFIX + "inc-neg-2", "模拟班群B", "【国家奖学金】12月29日18:00前无需提交国家奖学金申请表至学工办", t0, deadlineDec29, true, "学工办", false, false, false)) == null,
                "negated submission must not match positive original");

            save(makeInboxItem(PREFIX + "pol-mand", "模拟安全通知群", "【实验室安全培训】12月29日14:00在教一-105举行，全员必须参加", t0 - 2 * HOUR_MS, examDec29, true, "教一-105", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-pol-opt", "模拟班群B", "【实验室安全培训】12月29日14:00在教一-105举行，自愿报名参加", t0, examDec29, true, "教一-105", false, false, false)) == null,
                "optional vs mandatory polarity conflict must not match");

            // 9. Location conflicts (different venue, different campus, online vs offline) must NOT match
            check(match(makeInboxItem(PREFIX + "inc-loc-venue", "模拟班群B", "【人工智能前沿讲座】12月28日15:00在润良报告厅举行，请各位同学携带学生证准时参加。", t0, eventDec28, true, "润良报告厅", false, false, false)) == null,
                "different venue must not match");
            check(match(makeInboxItem(PREFIX + "inc-loc-campus", "模拟班群B", "【人工智能前沿讲座】12月28日15:00在四牌楼大礼堂举行，请各位同学携带学生证准时参加。", t0, eventDec28, true, "四牌楼大礼堂", false, false, false)) == null,
                "different campus must not match");
            check(match(makeInboxItem(PREFIX + "inc-loc-online", "模拟班群B", "【人工智能前沿讲座】12月28日15:00在腾讯会议举行，请各位同学准时参加。", t0, eventDec28, true, "线上 · 腾讯会议", false, false, false)) == null,
                "online vs offline location conflict must not match");

            // 10. Attachments-only must NOT match
            String[] attachRaws = {"[图片]", "[群文件] 申请表.docx", "@全体成员 [群文件]", "详见附件"};
            for (int i = 0; i < attachRaws.length; i++) {
                save(makeInboxItem(PREFIX + "att-" + i, "模拟附件群A", attachRaws[i], t0 - HOUR_MS, t0 - HOUR_MS, false, "", false, false, false));
                check(match(makeInboxItem(PREFIX + "inc-att-" + i, "模拟附件群B", attachRaws[i], t0, t0, false, "", false, false, false)) == null,
                    "attachments-only must not match: " + attachRaws[i]);
            }

            // 11. Change notices must NOT match (neither against original nor against another change notice)
            check(match(makeInboxItem(PREFIX + "inc-chg-1", "模拟班群B", "【变更】原定12月28日15:00在九龙湖大礼堂举行的人工智能前沿讲座改为12月29日15:00", t0, eventDec28 + 24 * HOUR_MS, true, "九龙湖大礼堂", false, false, false)) == null,
                "change notice must not match original");
            String chgRaw = "原定12月28日15:00举行的人工智能前沿讲座地点改为教二-101，请相互转告";
            save(makeInboxItem(PREFIX + "chg-cand", "模拟变更群A", chgRaw, t0 - HOUR_MS, eventDec28, true, "教二-101", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-chg-2", "模拟变更群B", chgRaw, t0, eventDec28, true, "教二-101", false, false, false)) == null,
                "change notice must not match another change notice");

            // 12. Short generic notices must NOT match
            String[] genericRaws = {"收到", "明天下午3点开会", "请各位同学今晚前提交相关材料", "@全体成员 请注意查看"};
            for (int i = 0; i < genericRaws.length; i++) {
                save(makeInboxItem(PREFIX + "gen-" + i, "模拟通用群A", genericRaws[i], t0 - HOUR_MS, t0, false, "", false, false, false));
                check(match(makeInboxItem(PREFIX + "inc-gen-" + i, "模拟通用群B", genericRaws[i], t0, t0, false, "", false, false, false)) == null,
                    "short generic must not match: " + genericRaws[i]);
            }

            // 13. Done, archived, cancelled, and non-inbox candidates must NOT match
            String doneRaw = "【志愿服务培训】12月29日14:00在学生活动中心举行志愿服务岗前培训";
            save(makeInboxItem(PREFIX + "state-done", "模拟状态群A", doneRaw, t0 - HOUR_MS, examDec29, true, "学生活动中心", true, true, false));
            check(match(makeInboxItem(PREFIX + "inc-done", "模拟状态群B", doneRaw, t0, examDec29, true, "学生活动中心", false, false, false)) == null,
                "done candidate must not match");

            String archRaw = "【学术论坛报名】12月29日14:00在纪忠楼报告厅举行青年学术论坛";
            save(makeInboxItem(PREFIX + "state-arch", "模拟状态群A", archRaw, t0 - HOUR_MS, examDec29, true, "纪忠楼报告厅", false, false, true));
            check(match(makeInboxItem(PREFIX + "inc-arch", "模拟状态群B", archRaw, t0, examDec29, true, "纪忠楼报告厅", false, false, false)) == null,
                "archived candidate must not match");

            String cancelRaw = "【音乐会领票】12月29日14:00在焦廷标馆领取新年音乐会门票";
            JSONObject cancelCand = makeInboxItem(PREFIX + "state-cancel", "模拟状态群A", cancelRaw, t0 - HOUR_MS, examDec29, true, "焦廷标馆", true, false, false)
                .put("cancelled", true);
            save(cancelCand);
            check(match(makeInboxItem(PREFIX + "inc-cancel", "模拟状态群B", cancelRaw, t0, examDec29, true, "焦廷标馆", false, false, false)) == null,
                "cancelled candidate must not match");

            String nonInboxRaw = "【手动自建日程】12月29日14:00在图书馆三楼研讨室开展小组讨论";
            JSONObject nonInboxCand = makeInboxItem(PREFIX + "state-manual", "模拟状态群A", nonInboxRaw, t0 - HOUR_MS, examDec29, true, "图书馆三楼研讨室", true, false, false)
                .put("inbox", false);
            save(nonInboxCand);
            check(match(makeInboxItem(PREFIX + "inc-manual", "模拟状态群B", nonInboxRaw, t0, examDec29, true, "图书馆三楼研讨室", false, false, false)) == null,
                "non-inbox candidate must not match");

            // 14. Different topic at same time & venue must NOT match
            check(match(makeInboxItem(
                PREFIX + "inc-diff-topic",
                "模拟班群B",
                "【职业规划指导报告】12月28日15:00在九龙湖大礼堂举行，请各位同学携带学生证准时参加。",
                t0,
                eventDec28,
                true,
                "九龙湖大礼堂",
                false,
                false,
                false
            )) == null, "different topic at same time and venue must not match");

            // 15. Bounded read verification: >200 newer rows push older item past scan limit
            String deepId = PREFIX + "deep-orig";
            String deepRaw = "【量子计算研讨会】12月29日14:00在田家炳楼报告厅举行量子计算专题研讨会";
            save(makeInboxItem(deepId, "模拟量子群A", deepRaw, t0 - 2 * HOUR_MS, examDec29, true, "田家炳楼报告厅", false, false, false));
            check(match(makeInboxItem(PREFIX + "inc-deep-hit", "模拟量子群B", deepRaw, t0, examDec29, true, "田家炳楼报告厅", false, false, false)) != null,
                "deep item should match before exceeding scan bound");

            SQLiteDatabase database = db();
            database.beginTransaction();
            try {
                for (int i = 0; i < 210; i++) {
                    String padId = PREFIX + "pad-" + i;
                    JSONObject pad = makeInboxItem(
                        padId,
                        "模拟填充群",
                        "【独立通知条目" + i + "】12月30日10:00在综合楼" + (100 + i) + "室开展专项核验",
                        t0 - 10_000L,
                        examDec29 + 24 * HOUR_MS,
                        true,
                        "",
                        false,
                        false,
                        false
                    );
                    database.execSQL("INSERT OR REPLACE INTO items VALUES(?,?)", new Object[]{padId, pad.toString()});
                }
                database.setTransactionSuccessful();
            } finally {
                database.endTransaction();
            }
            check(match(makeInboxItem(PREFIX + "inc-deep-miss", "模拟量子群B", deepRaw, t0, examDec29, true, "田家炳楼报告厅", false, false, false)) == null,
                "bounded read should stop before scanning past 200 newest rows");

            out.putString(
                "result",
                "PASS superficial/near/earliest-original/active match, non-mutation, same-group/24h/numeric/negation/polarity/location/attachments/changes/generic/done/archived/topic/bounded guards"
            );
            finish(-1, out);
        } catch (Throwable e) {
            out.putString("error", android.util.Log.getStackTraceString(e));
            finish(0, out);
        } finally {
            try {
                cleanupFixtureRows();
                drainWorker();
            } catch (Throwable ignored) {}
        }
    }
}
