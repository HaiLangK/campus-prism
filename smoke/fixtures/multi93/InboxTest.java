package com.campus.previewtest;

import android.app.Activity;
import android.app.AlarmManager;
import android.app.Instrumentation;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Bundle;
import java.lang.reflect.Constructor;
import java.lang.reflect.Method;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONObject;

public class InboxTest extends Instrumentation {
    private static final String ACTION_FIRE_REMINDER = "com.campus.campus_prism.ACTION_FIRE_REMINDER";
    private static final String EXTRA_TASK_ID = "task_id";

    @Override
    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    private static void check(boolean condition, String message) {
        if (!condition) {
            throw new AssertionError(message);
        }
    }

    private static PendingIntent findSlotPendingIntent(
        Context c,
        Class<?> receiverCls,
        String taskId,
        int requestCode
    ) {
        Intent intent = new Intent(c, receiverCls);
        intent.setAction(ACTION_FIRE_REMINDER);
        intent.setData(new android.net.Uri.Builder().scheme("campus").authority("reminder").appendPath(taskId).build());
        intent.putExtra(EXTRA_TASK_ID, taskId);
        return PendingIntent.getBroadcast(
            c,
            requestCode,
            intent,
            PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE
        );
    }

    private static int countPendingSlots(
        Context c,
        Class<?> receiverCls,
        Object planner,
        Method stableCodeSlot,
        int maxSlots,
        String taskId
    ) throws Exception {
        int count = 0;
        for (int slot = 0; slot < maxSlots; slot++) {
            int code = ((Integer) stableCodeSlot.invoke(planner, taskId, slot)).intValue();
            if (findSlotPendingIntent(c, receiverCls, taskId, code) != null) {
                count++;
            }
        }
        return count;
    }

    private static void clearAllSlotsDirectly(
        Context c,
        Class<?> receiverCls,
        Object planner,
        Method stableCodeSlot,
        int maxSlots,
        String taskId
    ) throws Exception {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        for (int slot = 0; slot < maxSlots; slot++) {
            int code = ((Integer) stableCodeSlot.invoke(planner, taskId, slot)).intValue();
            PendingIntent pi = findSlotPendingIntent(c, receiverCls, taskId, code);
            if (pi != null) {
                if (am != null) am.cancel(pi);
                pi.cancel();
            }
        }
    }

    @Override
    @SuppressWarnings("unchecked")
    public void onStart() {
        Bundle out = new Bundle();
        Context c = getTargetContext();
        SharedPreferences prefs = c.getSharedPreferences("campus", 0);
        boolean hasPrevEnabled = prefs.contains("remindEnabled");
        boolean prevEnabled = prefs.getBoolean("remindEnabled", true);
        boolean hasPrevMinutes = prefs.contains("remindMinutes");
        int prevMinutes = prefs.getInt("remindMinutes", 30);
        boolean hasPrevHour = prefs.contains("remindAllDayHour");
        int prevHour = prefs.getInt("remindAllDayHour", 8);
        boolean hasPrevMin = prefs.contains("remindAllDayMinute");
        int prevMin = prefs.getInt("remindAllDayMinute", 30);
        Object prevLeadsRaw = prefs.getAll().get("remindLeads");

        List<String> createdIds = new ArrayList<String>();
        Object store = null;
        Method deleteMethod = null;
        int resultCode = Activity.RESULT_CANCELED;

        try {
            ClassLoader cl = c.getClassLoader();
            Class<?> storeCls = cl.loadClass("com.campus.campus_prism.Store");
            Class<?> schedCls = cl.loadClass("com.campus.campus_prism.ReminderScheduler");
            Class<?> receiverCls = cl.loadClass("com.campus.campus_prism.CampusReminderReceiver");
            Class<?> plannerCls = cl.loadClass("com.campus.noticetodo.service.ReminderPlanner");
            Class<?> cfgCls = cl.loadClass("com.campus.noticetodo.service.ReminderConfig");

            store = storeCls.getField("INSTANCE").get(null);
            Object sched = schedCls.getField("INSTANCE").get(null);
            Object planner = plannerCls.getField("INSTANCE").get(null);

            Method saveMethod = storeCls.getMethod("save", Context.class, JSONObject.class);
            Method bulkMethod = storeCls.getMethod("bulk", Context.class, JSONObject.class);
            deleteMethod = storeCls.getMethod("delete", Context.class, String.class);
            Method loadFiredMethod = storeCls.getMethod("loadFiredReminderKeys", Context.class);

            Method fireMethod = schedCls.getMethod("fireIfStillValid", Context.class, String.class, String.class);
            Method syncAllMethod = schedCls.getMethod("syncAll", Context.class, boolean.class);

            Constructor<?> cfgCtor4 = cfgCls.getConstructor(boolean.class, int.class, int.class, int.class);
            Constructor<?> cfgCtor5 = cfgCls.getConstructor(boolean.class, int.class, int.class, int.class, List.class);

            Method allowedGetter = plannerCls.getMethod("getALLOWED_LEAD_MINUTES");
            int maxSlots = plannerCls.getField("MAX_REMINDER_SLOTS").getInt(null);
            Method stableCode = plannerCls.getMethod("stableRequestCode", String.class);
            Method stableCodeSlot = plannerCls.getMethod("stableRequestCode", String.class, int.class);
            Method slotForLead = plannerCls.getMethod("slotForLead", int.class);
            Method planForTask = plannerCls.getMethod(
                "planForTask",
                String.class, String.class, String.class, String.class,
                long.class, boolean.class, boolean.class, boolean.class,
                Integer.class, cfgCls, long.class, Set.class, ZoneId.class
            );
            Method plansForTask = plannerCls.getMethod(
                "plansForTask",
                String.class, String.class, String.class, String.class,
                long.class, boolean.class, boolean.class, boolean.class,
                Integer.class, Collection.class, cfgCls, long.class, Set.class, ZoneId.class
            );
            Method findByKey = plannerCls.getMethod(
                "findPlanByTriggerKey",
                String.class, String.class, String.class, String.class,
                long.class, boolean.class, boolean.class, boolean.class,
                Integer.class, Collection.class, cfgCls, String.class, ZoneId.class
            );

            // Prepare deterministic reminder prefs (restored in finally).
            prefs.edit()
                .putBoolean("remindEnabled", true)
                .putInt("remindMinutes", 30)
                .putInt("remindAllDayHour", 8)
                .putInt("remindAllDayMinute", 30)
                .remove("remindLeads")
                .commit();

            // 1. Planner contract: ALLOWED_LEAD_MINUTES, legacy compatibility, override, all-day collapse.
            List<Integer> allowed = (List<Integer>) allowedGetter.invoke(planner);
            check(
                Arrays.asList(0, 10, 15, 30, 60, 120, 1440).equals(allowed),
                "unexpected ALLOWED_LEAD_MINUTES: " + allowed
            );
            ZoneId shanghai = ZoneId.of("Asia/Shanghai");
            Object legacyCfg = cfgCtor4.newInstance(true, 30, 8, 30);
            long synthEventAt = ZonedDateTime.of(2026, 12, 30, 15, 0, 0, 0, shanghai).toInstant().toEpochMilli();
            long synthNow = ZonedDateTime.of(2026, 12, 29, 12, 0, 0, 0, shanghai).toInstant().toEpochMilli();

            Object legacyPlan = planForTask.invoke(
                planner, "synth-legacy", "模拟讲座", "教三-201", "event",
                synthEventAt, true, true, false, null, legacyCfg, synthNow, Collections.emptySet(), shanghai
            );
            check(legacyPlan != null, "legacy planForTask returned null");
            Method getTriggerAt = legacyPlan.getClass().getMethod("getTriggerAtMillis");
            Method getTriggerKey = legacyPlan.getClass().getMethod("getTriggerKey");
            Method getRequestCode = legacyPlan.getClass().getMethod("getRequestCode");
            Method getLeadMinutes = legacyPlan.getClass().getMethod("getLeadMinutes");

            int expectedLegacyCode = ((Integer) stableCode.invoke(planner, "synth-legacy")).intValue();
            check(
                ((Long) getTriggerAt.invoke(legacyPlan)).longValue() == synthEventAt - 30L * 60_000L
                    && ((Integer) getRequestCode.invoke(legacyPlan)).intValue() == expectedLegacyCode,
                "legacy planForTask mismatch"
            );

            // Nonempty remindLeads overrides legacy remindMinutes=-1 and sorts chronologically.
            List<?> multiPlans = (List<?>) plansForTask.invoke(
                planner, "synth-multi", "模拟汇报", "模拟报告厅", "event",
                synthEventAt, true, true, false,
                Integer.valueOf(-1), Arrays.asList(0, 10, 1440, 10, -5, 999),
                legacyCfg, synthNow, Collections.emptySet(), shanghai
            );
            check(multiPlans.size() == 3, "expected 3 plans, got " + multiPlans.size());
            check(((Integer) getLeadMinutes.invoke(multiPlans.get(0))).intValue() == 1440, "first lead should be 1440");
            check(((Integer) getLeadMinutes.invoke(multiPlans.get(1))).intValue() == 10, "second lead should be 10");
            check(((Integer) getLeadMinutes.invoke(multiPlans.get(2))).intValue() == 0, "third lead should be 0");

            // Empty remindLeads falls back to legacy remindMinutes=-1 (disabled).
            List<?> disabledPlans = (List<?>) plansForTask.invoke(
                planner, "synth-multi", "模拟汇报", "", "event",
                synthEventAt, true, true, false,
                Integer.valueOf(-1), Collections.emptyList(),
                legacyCfg, synthNow, Collections.emptySet(), shanghai
            );
            check(disabledPlans.isEmpty(), "empty remindLeads with remindMinutes=-1 must disable");

            // Global defaultLeadMinutesList overrides defaultLeadMinutes when task has no overrides.
            Object globalMultiCfg = cfgCtor5.newInstance(true, 30, 8, 30, Arrays.asList(10, 0));
            List<?> globalMultiPlans = (List<?>) plansForTask.invoke(
                planner, "synth-global", "模拟班会", "", "event",
                synthEventAt, true, true, false,
                null, null, globalMultiCfg, synthNow, Collections.emptySet(), shanghai
            );
            check(globalMultiPlans.size() == 2, "global defaultLeadMinutesList should produce 2 plans");

            // All-day task collapses all <1440 leads into one morning trigger and keeps 1440 separately.
            long synthAllDay = LocalDate.of(2026, 12, 31).atStartOfDay(shanghai).toInstant().toEpochMilli();
            List<?> allDayPlans = (List<?>) plansForTask.invoke(
                planner, "synth-allday", "模拟提交", "", "deadline",
                synthAllDay, false, true, false,
                null, Arrays.asList(1440, 120, 60, 30, 15, 10, 0),
                legacyCfg, synthNow, Collections.emptySet(), shanghai
            );
            check(allDayPlans.size() == 2, "all-day 7 leads should collapse to 2 triggers, got " + allDayPlans.size());
            long expPrevEve = ZonedDateTime.of(2026, 12, 30, 20, 0, 0, 0, shanghai).toInstant().toEpochMilli();
            long expMorning = ZonedDateTime.of(2026, 12, 31, 8, 30, 0, 0, shanghai).toInstant().toEpochMilli();
            check(((Long) getTriggerAt.invoke(allDayPlans.get(0))).longValue() == expPrevEve, "all-day 1440 trigger");
            check(((Long) getTriggerAt.invoke(allDayPlans.get(1))).longValue() == expMorning, "all-day morning trigger");

            List<?> allDayMorningOnly = (List<?>) plansForTask.invoke(
                planner, "synth-allday2", "模拟签到", "", "deadline",
                synthAllDay, false, true, false,
                null, Arrays.asList(120, 60, 30, 15, 10, 0),
                legacyCfg, synthNow, Collections.emptySet(), shanghai
            );
            check(allDayMorningOnly.size() == 1, "all-day <1440 leads must collapse to 1 trigger");

            // 2. End-to-end Store + ReminderScheduler: multi-lead scheduling and sequential firing.
            long runId = System.currentTimeMillis();
            long seqAt = runId + 20L * 60_000L;
            String seqId = "multi93-seq-" + runId;
            createdIds.add(seqId);
            JSONObject seqTask = new JSONObject()
                .put("id", seqId)
                .put("name", "模拟多提醒 · 小组研讨")
                .put("place", "模拟教学楼-301")
                .put("note", "合成回归用例")
                .put("tag", "事务通知")
                .put("created", runId)
                .put("at", seqAt)
                .put("active", true)
                .put("done", false)
                .put("timed", true)
                .put("timeKind", "event")
                .put("remindMinutes", -1)
                .put("remindLeads", new JSONArray(Arrays.asList(15, 10, 0)));
            saveMethod.invoke(store, c, seqTask);

            int slot15 = ((Integer) slotForLead.invoke(planner, 15)).intValue();
            int slot10 = ((Integer) slotForLead.invoke(planner, 10)).intValue();
            int slot0 = ((Integer) slotForLead.invoke(planner, 0)).intValue();
            int code15 = ((Integer) stableCodeSlot.invoke(planner, seqId, slot15)).intValue();
            int code10 = ((Integer) stableCodeSlot.invoke(planner, seqId, slot10)).intValue();
            int code0 = ((Integer) stableCodeSlot.invoke(planner, seqId, slot0)).intValue();

            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, seqId) == 3,
                "expected 3 scheduled slots for seqTask");
            check(findSlotPendingIntent(c, receiverCls, seqId, code15) != null, "slot 15 missing");
            check(findSlotPendingIntent(c, receiverCls, seqId, code10) != null, "slot 10 missing");
            check(findSlotPendingIntent(c, receiverCls, seqId, code0) != null, "slot 0 missing");

            List<?> seqPlans = (List<?>) plansForTask.invoke(
                planner, seqId, "模拟多提醒 · 小组研讨", "模拟教学楼-301", "event",
                seqAt, true, true, false,
                Integer.valueOf(-1), Arrays.asList(15, 10, 0),
                legacyCfg, runId, Collections.emptySet(), ZoneId.systemDefault()
            );
            check(seqPlans.size() == 3, "seqPlans expected 3");
            String key15 = (String) getTriggerKey.invoke(seqPlans.get(0));
            String key10 = (String) getTriggerKey.invoke(seqPlans.get(1));
            String key0 = (String) getTriggerKey.invoke(seqPlans.get(2));

            NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
            boolean notifEnabled = nm != null
                && (Build.VERSION.SDK_INT < 24 || nm.areNotificationsEnabled())
                && (Build.VERSION.SDK_INT < 26
                    || nm.getNotificationChannel("campus_todo_reminders") == null
                    || nm.getNotificationChannel("campus_todo_reminders").getImportance() != NotificationManager.IMPORTANCE_NONE);

            // Fire #1 (lead=15)
            fireMethod.invoke(sched, c, seqId, key15);
            Set<String> fired1 = (Set<String>) loadFiredMethod.invoke(store, c);
            if (notifEnabled) {
                check(fired1.contains(key15), "key15 must be recorded as fired");
            } else {
                check(!fired1.contains(key15), "blocked notification must not consume key15");
            }
            check(findSlotPendingIntent(c, receiverCls, seqId, code15) == null, "fired slot 15 alarm must be cleared");
            check(findSlotPendingIntent(c, receiverCls, seqId, code10) != null, "slot 10 must remain scheduled");
            check(findSlotPendingIntent(c, receiverCls, seqId, code0) != null, "slot 0 must remain scheduled");

            // Duplicate delivery of #1 must remain idempotent and keep #2/#3 scheduled.
            fireMethod.invoke(sched, c, seqId, key15);
            check(findSlotPendingIntent(c, receiverCls, seqId, code10) != null, "slot 10 lost after dup fire");

            // Fire #2 (lead=10)
            fireMethod.invoke(sched, c, seqId, key10);
            Set<String> fired2 = (Set<String>) loadFiredMethod.invoke(store, c);
            if (notifEnabled) {
                check(fired2.contains(key10), "key10 must be recorded as fired");
            } else {
                check(!fired2.contains(key10), "blocked notification must not consume key10");
            }
            check(findSlotPendingIntent(c, receiverCls, seqId, code10) == null, "fired slot 10 alarm must be cleared");
            check(findSlotPendingIntent(c, receiverCls, seqId, code0) != null, "slot 0 must remain scheduled");

            // Fire #3 (lead=0)
            fireMethod.invoke(sched, c, seqId, key0);
            Set<String> fired3 = (Set<String>) loadFiredMethod.invoke(store, c);
            if (notifEnabled) {
                check(fired3.contains(key0), "key0 must be recorded as fired");
                check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, seqId) == 0,
                    "all seqTask alarms should be cleared after final fire");
            } else {
                check(!fired3.contains(key0), "blocked notification must not consume key0");
                check(findSlotPendingIntent(c, receiverCls, seqId, code0) == null, "slot 0 alarm must be cleared");
            }

            // 3. Edits, stale trigger rejection, done cancellation, bulk restore, and reboot restore.
            long editAt = runId + 45L * 60_000L;
            String editId = "multi93-edit-" + runId;
            createdIds.add(editId);
            JSONObject editTask = new JSONObject()
                .put("id", editId)
                .put("name", "模拟编辑 · 实验提交")
                .put("tag", "作业提交")
                .put("created", runId)
                .put("at", editAt)
                .put("active", true)
                .put("done", false)
                .put("timed", true)
                .put("timeKind", "deadline")
                .put("remindLeads", new JSONArray(Arrays.asList(30, 10, 0)));
            saveMethod.invoke(store, c, editTask);
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, editId) == 3,
                "editTask initial 3 slots");

            String staleKey30 = (String) plannerCls.getMethod("triggerKey", String.class, long.class)
                .invoke(planner, editId, editAt - 30L * 60_000L);
            String editKey10 = (String) plannerCls.getMethod("triggerKey", String.class, long.class)
                .invoke(planner, editId, editAt - 10L * 60_000L);

            // Shrink remindLeads to [10]: old slots 30 and 0 must be cancelled and stale key30 rejected.
            editTask.put("remindLeads", new JSONArray(Collections.singletonList(10)));
            saveMethod.invoke(store, c, editTask);
            int editCode10 = ((Integer) stableCodeSlot.invoke(planner, editId, slot10)).intValue();
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, editId) == 1,
                "editTask shrunk should leave 1 slot");
            check(findSlotPendingIntent(c, receiverCls, editId, editCode10) != null, "editTask slot 10 missing");
            check(findByKey.invoke(
                planner, editId, "模拟编辑 · 实验提交", "", "deadline",
                editAt, true, true, false, null, Collections.singletonList(10),
                legacyCfg, staleKey30, ZoneId.systemDefault()
            ) == null, "stale triggerKey 30 must not match after edit");
            fireMethod.invoke(sched, c, editId, staleKey30);
            check(!((Set<String>) loadFiredMethod.invoke(store, c)).contains(staleKey30),
                "stale triggerKey 30 must not fire after edit");

            // Mark done -> cancels all alarms and rejects firing.
            editTask.put("done", true);
            saveMethod.invoke(store, c, editTask);
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, editId) == 0,
                "done task must cancel all alarms");
            fireMethod.invoke(sched, c, editId, editKey10);
            check(!((Set<String>) loadFiredMethod.invoke(store, c)).contains(editKey10),
                "done task must not fire");

            // Restore via Store.bulk -> reschedules slot 10.
            bulkMethod.invoke(store, c, new JSONObject()
                .put("op", "restore")
                .put("ids", new JSONArray(Collections.singletonList(editId))));
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, editId) == 1
                && findSlotPendingIntent(c, receiverCls, editId, editCode10) != null,
                "bulk restore must reschedule slot 10");

            // Simulate reboot (OS drops all AlarmManager intents) -> syncAll(c, true) restores unfired only.
            clearAllSlotsDirectly(c, receiverCls, planner, stableCodeSlot, maxSlots, editId);
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, editId) == 0,
                "simulated reboot clear failed");
            syncAllMethod.invoke(sched, c, true);
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, editId) == 1
                && findSlotPendingIntent(c, receiverCls, editId, editCode10) != null,
                "reboot restore must reschedule unfired slot 10");
            if (notifEnabled) {
                check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, seqId) == 0,
                    "reboot restore must not reschedule already-fired seqTask");
            }

            // 4. All-day collapse & legacy compatibility through Store.save.
            String allDayId = "multi93-allday-" + runId;
            createdIds.add(allDayId);
            JSONObject allDayTask = new JSONObject()
                .put("id", allDayId)
                .put("name", "模拟全天 · 表格提交")
                .put("tag", "事务通知")
                .put("created", runId)
                .put("at", runId + 3L * 86_400_000L)
                .put("active", true)
                .put("done", false)
                .put("timed", false)
                .put("timeKind", "deadline")
                .put("remindLeads", new JSONArray(Arrays.asList(1440, 120, 60, 30, 15, 10, 0)));
            saveMethod.invoke(store, c, allDayTask);
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, allDayId) == 2,
                "all-day 7 leads should schedule exactly 2 collapsed slots");

            String offId = "multi93-off-" + runId;
            createdIds.add(offId);
            JSONObject offTask = new JSONObject()
                .put("id", offId)
                .put("name", "模拟关闭提醒")
                .put("tag", "事务通知")
                .put("created", runId)
                .put("at", runId + 30L * 60_000L)
                .put("active", true)
                .put("done", false)
                .put("timed", true)
                .put("timeKind", "event")
                .put("remindLeads", new JSONArray())
                .put("remindMinutes", -1);
            saveMethod.invoke(store, c, offTask);
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, offId) == 0,
                "empty remindLeads + remindMinutes=-1 must schedule 0 slots");

            String legacyId = "multi93-legacy-" + runId;
            createdIds.add(legacyId);
            JSONObject legacyTask = new JSONObject()
                .put("id", legacyId)
                .put("name", "模拟旧版单提醒")
                .put("tag", "事务通知")
                .put("created", runId)
                .put("at", runId + 45L * 60_000L)
                .put("active", true)
                .put("done", false)
                .put("timed", true)
                .put("timeKind", "event")
                .put("remindMinutes", 30);
            saveMethod.invoke(store, c, legacyTask);
            int legacySlot0Code = ((Integer) stableCode.invoke(planner, legacyId)).intValue();
            check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, legacyId) == 1
                && findSlotPendingIntent(c, receiverCls, legacyId, legacySlot0Code) != null,
                "legacy remindMinutes must schedule single slot-0 PendingIntent");

            // 5. Delete cleanup verification.
            for (String id : createdIds) {
                deleteMethod.invoke(store, c, id);
                check(countPendingSlots(c, receiverCls, planner, stableCodeSlot, maxSlots, id) == 0,
                    "delete must cancel all reminder slots for " + id);
            }
            createdIds.clear();

            out.putString("status", "PASS v0.9.3 multi-reminders (notifEnabled=" + notifEnabled + ")");
            resultCode = Activity.RESULT_OK;
        } catch (Throwable t) {
            out.putString("error", t.toString());
            resultCode = Activity.RESULT_CANCELED;
        } finally {
            if (store != null && deleteMethod != null) {
                for (String id : createdIds) {
                    try {
                        deleteMethod.invoke(store, c, id);
                    } catch (Throwable ignored) {
                    }
                }
            }
            SharedPreferences.Editor restoreEdit = prefs.edit();
            if (hasPrevEnabled) restoreEdit.putBoolean("remindEnabled", prevEnabled); else restoreEdit.remove("remindEnabled");
            if (hasPrevMinutes) restoreEdit.putInt("remindMinutes", prevMinutes); else restoreEdit.remove("remindMinutes");
            if (hasPrevHour) restoreEdit.putInt("remindAllDayHour", prevHour); else restoreEdit.remove("remindAllDayHour");
            if (hasPrevMin) restoreEdit.putInt("remindAllDayMinute", prevMin); else restoreEdit.remove("remindAllDayMinute");
            if (prevLeadsRaw instanceof String) {
                restoreEdit.putString("remindLeads", (String) prevLeadsRaw);
            } else if (prevLeadsRaw instanceof Set) {
                @SuppressWarnings("unchecked")
                Set<String> prevSet = (Set<String>) prevLeadsRaw;
                restoreEdit.putStringSet("remindLeads", prevSet);
            } else {
                restoreEdit.remove("remindLeads");
            }
            restoreEdit.commit();
        }
        finish(resultCode, out);
    }
}
