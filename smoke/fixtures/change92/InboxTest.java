package com.campus.previewtest;

import android.app.*;
import android.content.*;
import android.os.*;
import org.json.*;
import java.lang.reflect.*;
import java.time.*;
import java.util.*;

public class InboxTest extends Instrumentation {
    Context c;
    Object store, plan;
    Method parse, save, find, loadAll, commitBatch;
    Method isChange, apply, suggestTargets, resolveProposal, canUndo;
    Constructor<?> batchCtor;
    String group;
    String otherGroup;

    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    void check(boolean condition, String label) {
        if (!condition) throw new AssertionError(label);
    }

    JSONObject load(String id) throws Exception {
        return (JSONObject) find.invoke(store, c, id);
    }

    @SuppressWarnings("unchecked")
    List<JSONObject> allItems() throws Exception {
        return (List<JSONObject>) loadAll.invoke(store, c);
    }

    void commit(String grp, String sender, String text, long ts) throws Exception {
        Object batch = batchCtor.newInstance(
            grp,
            sender,
            Collections.singletonList(text),
            Collections.emptyList(),
            ts,
            ts,
            Collections.emptyList(),
            Collections.emptyList()
        );
        commitBatch.invoke(store, c, batch);
    }

    JSONObject putTask(String grp, String sender, String text, long ts, boolean active) throws Exception {
        JSONObject j = (JSONObject) parse.invoke(store, text);
        j.put("inbox", true)
            .put("group", grp)
            .put("sender", sender)
            .put("created", ts)
            .put("updated", ts)
            .put("active", active)
            .put("done", false);
        save.invoke(store, c, j);
        return load(j.getString("id"));
    }

    JSONObject findByGroupAndRaw(String grp, String needle) throws Exception {
        for (JSONObject j : allItems()) {
            if (grp.equals(j.optString("group")) && j.optString("raw").contains(needle)) {
                return j;
            }
        }
        return null;
    }

    JSONObject req(JSONObject j, String op) throws Exception {
        return new JSONObject()
            .put("op", op)
            .put("id", j.getString("id"))
            .put("rev", j.optString("threadRev"));
    }

    void expectInvalid(JSONObject request, String label) throws Exception {
        try {
            apply.invoke(plan, c, request);
            throw new AssertionError("expected failure: " + label);
        } catch (InvocationTargetException ok) {
            check(ok.getCause() instanceof IllegalArgumentException, label + " -> " + ok.getCause());
        }
    }

    public void onStart() {
        Bundle out = new Bundle();
        SharedPreferences prefs = null;
        String prevTarget = "";
        boolean prevAuto = false;
        try {
            c = getTargetContext();
            ClassLoader cl = c.getClassLoader();
            Class<?> st = cl.loadClass("com.campus.campus_prism.Store");
            store = st.getField("INSTANCE").get(null);
            parse = st.getMethod("parse", String.class);
            save = st.getMethod("save", Context.class, JSONObject.class);
            find = st.getMethod("findItem", Context.class, String.class);
            loadAll = st.getMethod("loadAllItems", Context.class);
            Class<?> batchCls = cl.loadClass("com.campus.noticetodo.service.NoticeBatch");
            commitBatch = st.getMethod("commitNoticeBatch", Context.class, batchCls);
            batchCtor = batchCls.getConstructor(
                String.class, String.class, List.class, List.class, long.class, long.class, List.class, List.class
            );

            Class<?> pl = cl.loadClass("com.campus.campus_prism.NoticePlan");
            plan = pl.getField("INSTANCE").get(null);
            isChange = pl.getMethod("isChange", String.class);
            apply = pl.getMethod("apply", Context.class, JSONObject.class);
            suggestTargets = pl.getMethod("suggestTargets", Context.class, String.class);
            resolveProposal = pl.getMethod("resolveProposal", JSONObject.class, JSONObject.class);
            canUndo = pl.getMethod("canUndo", JSONObject.class);

            long runId = System.currentTimeMillis();
            group = "计科2301班群_" + runId;
            otherGroup = "学院通知群_" + runId;

            prefs = c.getSharedPreferences("campus", 0);
            prevTarget = prefs.getString("target", "");
            prevAuto = prefs.getBoolean("auto", false);
            prefs.edit().putString("target", group + "\n" + otherGroup).putBoolean("auto", true).commit();

            ZoneId zone = ZoneId.systemDefault();
            LocalDate tomorrow = LocalDate.now(zone).plusDays(1);
            long t0 = runId;

            // 1. False-positive guards
            check(!(Boolean) isChange.invoke(plan, "明天下午三点讲座，如有变更另行通知"), "disclaimer not change");
            check(!(Boolean) isChange.invoke(plan, "请提前15分钟到场签到"), "early arrival not change");
            check(!(Boolean) isChange.invoke(plan, "请把文件名改成学号加姓名"), "file rename not change");
            check(!(Boolean) isChange.invoke(plan, "如需取消报名请联系班长"), "opt-out instruction not change");
            check((Boolean) isChange.invoke(plan, "改成四点了，大家注意"), "colloquial change detected");
            check(!(Boolean) isChange.invoke(plan, "地点在教四302"), "location continuation not change");

            // 2. Distractors: older same-group different-sender, older same-sender, recent other-group
            JSONObject diffSender = putTask(group, "学委", "周五提交实验报告", t0 - 3 * 3600_000L, true);
            JSONObject olderSameSender = putTask(group, "班长", "下周二上午十点大物测验", t0 - 2 * 86400_000L, true);
            JSONObject otherGroupTask = putTask(otherGroup, "班长", "明天下午三点学院例会", t0 + 10_000L, true);

            // 3. Core context chain: 明天下午三点开班会 -> 地点在教四302 -> 改成四点了，大家注意
            commit(group, "班长", "明天下午三点开班会", t0);
            commit(group, "班长", "地点在教四302", t0 + 20_000L);
            commit(group, "班长", "改成四点了，大家注意", t0 + 40_000L);

            JSONObject meeting = findByGroupAndRaw(group, "明天下午三点开班会");
            JSONObject timeNotice = findByGroupAndRaw(group, "改成四点了，大家注意");
            check(meeting != null && meeting.optBoolean("active") && meeting.optBoolean("timed"), "meeting active & timed");
            ZonedDateTime meetingZdt = Instant.ofEpochMilli(meeting.getLong("at")).atZone(zone);
            check(meetingZdt.toLocalDate().equals(tomorrow) && meetingZdt.getHour() == 15 && meetingZdt.getMinute() == 0,
                "meeting parsed tomorrow 15:00 got " + meetingZdt);
            check(meeting.optString("place").contains("教四302"), "meeting place merged: " + meeting.optString("place"));
            long originalMeetingAt = meeting.getLong("at");
            long originalEndAt = meeting.optLong("endAt", 0L);
            String originalPlace = meeting.optString("place");

            check(timeNotice != null && !timeNotice.optBoolean("active") && timeNotice.optBoolean("reviewOnly"),
                "change notice stays reviewOnly");
            check("变更通知".equals(timeNotice.optString("category")), "change category");
            JSONObject timeProposal = timeNotice.getJSONObject("proposal");
            check("时间".equals(timeProposal.getString("type")) &&
                timeProposal.optBoolean("clockOnly") &&
                timeProposal.optBoolean("bareClock") &&
                timeProposal.optInt("hour") == 4 &&
                timeProposal.optInt("minute") == 0,
                "bare clock proposal");

            // 4. Smart suggestion ranks same group/sender recent meeting #1 and previews tomorrow 16:00 BEFORE apply
            JSONArray suggestions = (JSONArray) suggestTargets.invoke(plan, c, timeNotice.getString("id"));
            check(suggestions.length() >= 3, "same group candidates");
            for (int i = 0; i < suggestions.length(); i++) {
                check(!otherGroupTask.getString("id").equals(suggestions.getJSONObject(i).getString("targetId")),
                    "other group excluded");
            }
            JSONObject top = suggestions.getJSONObject(0);
            check(meeting.getString("id").equals(top.getString("targetId")),
                "top suggestion is meeting, not " + diffSender.getString("id") + " or " + olderSameSender.getString("id"));
            long previewAt = top.getLong("resolvedAt");
            ZonedDateTime previewZdt = Instant.ofEpochMilli(previewAt).atZone(zone);
            check(previewZdt.toLocalDate().equals(tomorrow) && previewZdt.getHour() == 16 && previewZdt.getMinute() == 0,
                "preview tomorrow 16:00 got " + previewZdt);
            check(top.optBoolean("resolvedTimed") && top.optBoolean("preservedDate") && top.optBoolean("preservedPm"),
                "preserved tomorrow date and PM");

            // Still unchanged in DB before explicit apply!
            check(load(meeting.getString("id")).getLong("at") == originalMeetingAt, "no silent mutation before apply");

            // Mismatched expectedAt is rejected
            JSONObject badExpected = req(timeNotice, "apply")
                .put("target", meeting.getString("id"))
                .put("oldAt", originalMeetingAt)
                .put("oldPlace", originalPlace)
                .put("expectedAt", previewAt + 3600_000L);
            expectInvalid(badExpected, "mismatched expectedAt blocked");
            check(load(meeting.getString("id")).getLong("at") == originalMeetingAt, "unchanged after rejected apply");

            // Explicit apply updates to tomorrow 16:00
            JSONObject applyTimeReq = req(timeNotice, "apply")
                .put("target", meeting.getString("id"))
                .put("oldAt", originalMeetingAt)
                .put("oldPlace", originalPlace)
                .put("oldNote", meeting.optString("note"))
                .put("oldTimed", true)
                .put("expectedAt", previewAt);
            apply.invoke(plan, c, applyTimeReq);
            expectInvalid(applyTimeReq, "replay apply blocked");

            JSONObject updatedMeeting = load(meeting.getString("id"));
            ZonedDateTime updatedZdt = Instant.ofEpochMilli(updatedMeeting.getLong("at")).atZone(zone);
            check(updatedZdt.toLocalDate().equals(tomorrow) && updatedZdt.getHour() == 16 && updatedZdt.getMinute() == 0,
                "applied tomorrow 16:00");
            check(updatedMeeting.getJSONArray("changes").length() == 1, "change history recorded");
            JSONObject resolvedTimeNotice = load(timeNotice.getString("id"));
            check(meeting.getString("id").equals(resolvedTimeNotice.optString("resolved")) && resolvedTimeNotice.optBoolean("quiet"),
                "notice marked resolved");

            // 5. Safe undo of time change restores exact pre-change state and notice
            check((Boolean) canUndo.invoke(plan, updatedMeeting), "time change undoable");
            String timeChangeId = updatedMeeting.getJSONArray("changes").getJSONObject(0).getString("id");
            JSONObject undoTimeReq = req(updatedMeeting, "undo")
                .put("changeId", timeChangeId)
                .put("expectedAt", updatedMeeting.getLong("at"))
                .put("expectedPlace", updatedMeeting.optString("place"))
                .put("expectedDone", false)
                .put("expectedCancelled", false);
            apply.invoke(plan, c, undoTimeReq);
            expectInvalid(undoTimeReq, "double undo blocked");

            JSONObject undoneMeeting = load(meeting.getString("id"));
            check(undoneMeeting.getLong("at") == originalMeetingAt &&
                undoneMeeting.optBoolean("timed") &&
                undoneMeeting.optLong("endAt", 0L) == originalEndAt &&
                undoneMeeting.getJSONArray("changes").getJSONObject(0).optBoolean("undone"),
                "time undo restored exact timestamp and endAt");
            JSONObject restoredNotice = load(timeNotice.getString("id"));
            check(!restoredNotice.has("resolved") && !restoredNotice.optBoolean("quiet") && restoredNotice.has("proposal"),
                "notice returned to pending review");
            out.putString("contextTime", "PASS 明天下午三点开班会 + 教四302 + 改成四点 -> suggest #1, preview 16:00, apply, undo");

            // 6. Relative shift, AM bare clock preservation, and colloquial place change + undo
            JSONObject shiftNotice = putTask(group, "班长", "班会推迟半小时", t0 + 50_000L, false);
            JSONArray shiftSuggestions = (JSONArray) suggestTargets.invoke(plan, c, shiftNotice.getString("id"));
            check(meeting.getString("id").equals(shiftSuggestions.getJSONObject(0).getString("targetId")), "shift suggests meeting");
            ZonedDateTime shiftZdt = Instant.ofEpochMilli(shiftSuggestions.getJSONObject(0).getLong("resolvedAt")).atZone(zone);
            check(shiftZdt.toLocalDate().equals(tomorrow) && shiftZdt.getHour() == 15 && shiftZdt.getMinute() == 30,
                "shift +30m -> 15:30 got " + shiftZdt);

            JSONObject amTask = putTask(group, "辅导员", "明天上午九点例会", t0 + 55_000L, true);
            JSONObject amChange = putTask(group, "辅导员", "改成十点了", t0 + 56_000L, false);
            JSONObject amResolved = (JSONObject) resolveProposal.invoke(plan, amChange.getJSONObject("proposal"), amTask);
            ZonedDateTime amZdt = Instant.ofEpochMilli(amResolved.getLong("at")).atZone(zone);
            check(amZdt.toLocalDate().equals(tomorrow) && amZdt.getHour() == 10 && amZdt.getMinute() == 0,
                "AM bare clock preserved 10:00 got " + amZdt);

            JSONObject placeNotice = putTask(group, "班长", "改成教四305了，大家注意", t0 + 60_000L, false);
            check("地点".equals(placeNotice.getJSONObject("proposal").getString("type")) &&
                "教四305".equals(placeNotice.getJSONObject("proposal").getString("value")),
                "colloquial place change cleaned");
            JSONObject mCur = load(meeting.getString("id"));
            apply.invoke(plan, c, req(placeNotice, "apply")
                .put("target", mCur.getString("id"))
                .put("oldAt", mCur.getLong("at"))
                .put("oldPlace", mCur.optString("place")));
            JSONObject mPlaced = load(meeting.getString("id"));
            check("教四305".equals(mPlaced.optString("place")), "place updated");
            String placeChangeId = mPlaced.getJSONArray("changes")
                .getJSONObject(mPlaced.getJSONArray("changes").length() - 1).getString("id");
            apply.invoke(plan, c, req(mPlaced, "undo")
                .put("changeId", placeChangeId)
                .put("expectedAt", mPlaced.getLong("at"))
                .put("expectedPlace", "教四305")
                .put("expectedDone", false)
                .put("expectedCancelled", false));
            check(originalPlace.equals(load(meeting.getString("id")).optString("place")), "place undo restored");
            out.putString("variants", "PASS shift +30m, AM bare clock 10:00, colloquial place apply/undo, guards");

            // 7. Cancellation suggestion, safe undo of cancel, and stale-edit protection
            commit(group, "班长", "明天班会取消了，大家不用去了", t0 + 80_000L);
            JSONObject cancelNotice = findByGroupAndRaw(group, "明天班会取消了，大家不用去了");
            check(cancelNotice != null && !cancelNotice.optBoolean("active") &&
                "取消".equals(cancelNotice.getJSONObject("proposal").getString("type")),
                "cancel proposal detected without silent cancel");
            JSONObject mBeforeCancel = load(meeting.getString("id"));
            check(!mBeforeCancel.optBoolean("done") && !mBeforeCancel.optBoolean("cancelled"),
                "meeting still active before explicit cancel");
            JSONArray cancelSugs = (JSONArray) suggestTargets.invoke(plan, c, cancelNotice.getString("id"));
            check(meeting.getString("id").equals(cancelSugs.getJSONObject(0).getString("targetId")),
                "cancel suggests meeting #1");

            apply.invoke(plan, c, req(cancelNotice, "apply")
                .put("target", mBeforeCancel.getString("id"))
                .put("oldAt", mBeforeCancel.getLong("at"))
                .put("oldPlace", mBeforeCancel.optString("place")));
            JSONObject mCancelled = load(meeting.getString("id"));
            check(mCancelled.optBoolean("done") && mCancelled.optBoolean("cancelled"), "meeting cancelled");
            check((Boolean) canUndo.invoke(plan, mCancelled), "cancel undoable");

            String cancelChangeId = mCancelled.getJSONArray("changes")
                .getJSONObject(mCancelled.getJSONArray("changes").length() - 1).getString("id");
            apply.invoke(plan, c, req(mCancelled, "undo")
                .put("changeId", cancelChangeId)
                .put("expectedAt", mCancelled.getLong("at"))
                .put("expectedPlace", mCancelled.optString("place"))
                .put("expectedDone", true)
                .put("expectedCancelled", true));
            JSONObject mRestored = load(meeting.getString("id"));
            check(!mRestored.optBoolean("done") && !mRestored.optBoolean("cancelled") && mRestored.optBoolean("active"),
                "cancel undo restored active task");
            JSONObject cancelNoticeRestored = load(cancelNotice.getString("id"));
            check(!cancelNoticeRestored.has("resolved") && !cancelNoticeRestored.optBoolean("quiet"),
                "cancel notice returned to pending");

            // Re-apply cancel, then simulate manual edit -> stale undo MUST be rejected
            apply.invoke(plan, c, req(cancelNoticeRestored, "apply")
                .put("target", mRestored.getString("id"))
                .put("oldAt", mRestored.getLong("at"))
                .put("oldPlace", mRestored.optString("place")));
            JSONObject mCancelled2 = load(meeting.getString("id"));
            String cancelChangeId2 = mCancelled2.getJSONArray("changes")
                .getJSONObject(mCancelled2.getJSONArray("changes").length() - 1).getString("id");
            JSONObject staleUndoReq = req(mCancelled2, "undo")
                .put("changeId", cancelChangeId2)
                .put("expectedAt", mCancelled2.getLong("at"))
                .put("expectedPlace", mCancelled2.optString("place"))
                .put("expectedDone", true)
                .put("expectedCancelled", true);
            // User manually edits place after cancel
            mCancelled2.put("place", "手动修改地点");
            save.invoke(store, c, mCancelled2);
            JSONObject mEdited = load(meeting.getString("id"));
            check(!(Boolean) canUndo.invoke(plan, mEdited), "stale edit disables canUndo");
            expectInvalid(staleUndoReq, "stale undo blocked after manual edit");
            check("手动修改地点".equals(load(meeting.getString("id")).optString("place")), "manual edit preserved");

            // Stale apply protection on modified active task
            JSONObject mStaleBase = load(amTask.getString("id"));
            long oldAmAt = mStaleBase.getLong("at");
            String oldAmPlace = mStaleBase.optString("place");
            mStaleBase.put("place", "已手动改地点");
            save.invoke(store, c, mStaleBase);
            JSONObject staleApplyReq = req(load(amChange.getString("id")), "apply")
                .put("target", amTask.getString("id"))
                .put("oldAt", oldAmAt)
                .put("oldPlace", oldAmPlace);
            expectInvalid(staleApplyReq, "stale apply blocked after manual edit");

            out.putString("cancelUndoStale", "PASS cancel suggest, apply, undo, re-apply, stale undo & stale apply blocked");
            finish(-1, out);
        } catch (Throwable e) {
            out.putString("error", android.util.Log.getStackTraceString(e));
            finish(0, out);
        } finally {
            if (prefs != null) {
                prefs.edit().putString("target", prevTarget).putBoolean("auto", prevAuto).commit();
            }
        }
    }
}
