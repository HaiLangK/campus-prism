package com.campus.previewtest;

import android.app.Activity;
import android.app.Instrumentation;
import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Bundle;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Function;
import org.json.JSONArray;
import org.json.JSONObject;

public class InboxTest extends Instrumentation {
    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    private static JSONObject chatResponse(JSONObject payload) throws Exception {
        JSONObject msg = new JSONObject().put("content", payload.toString());
        JSONObject choice = new JSONObject().put("message", msg);
        JSONObject root = new JSONObject().put("choices", new JSONArray().put(choice));
        return new JSONObject().put("status", 200).put("body", root.toString());
    }

    private static JSONObject makeNotice(
        Object storeObj,
        Method storeParse,
        Method storeSave,
        Context c,
        String group,
        String raw,
        long ts
    ) throws Exception {
        JSONObject item = (JSONObject) storeParse.invoke(storeObj, raw);
        item.put("id", "auto90-" + UUID.randomUUID().toString());
        item.put("group", group);
        item.put("sender", "辅导员");
        item.put("inbox", true);
        item.put("active", false);
        item.put("created", ts);
        item.put("updated", ts);
        item.put("threadRev", UUID.randomUUID().toString());
        storeSave.invoke(storeObj, c, item);
        return item;
    }

    public void onStart() {
        Bundle out = new Bundle();
        final Context c = getTargetContext();
        SharedPreferences prefs = c.getSharedPreferences("campus", 0);
        List<String> createdIds = new ArrayList<String>();
        Class<?> autoCls = null;
        Object autoObj = null;
        Object storeObj = null;
        Method storeDelete = null;
        try {
            final String runTag = "R" + (System.currentTimeMillis() % 1000000L);
            ClassLoader cl = c.getClassLoader();
            autoCls = Class.forName("com.campus.campus_prism.AutoExtract", true, cl);
            autoObj = autoCls.getField("INSTANCE").get(null);
            Class<?> storeCls = Class.forName("com.campus.campus_prism.Store", true, cl);
            storeObj = storeCls.getField("INSTANCE").get(null);
            Class<?> personalCls = Class.forName("com.campus.campus_prism.Personal", true, cl);
            Object personalObj = personalCls.getField("INSTANCE").get(null);

            Method stateFn = autoCls.getMethod("state", Context.class);
            Method configureFn = autoCls.getMethod("configure", Context.class, JSONObject.class);
            Method enqueueFn = autoCls.getMethod("enqueue", Context.class, JSONObject.class);
            Method resumeFn = autoCls.getMethod("resume", Context.class);
            Method processFn = autoCls.getMethod("processPendingNow", Context.class, int.class);
            Method setMockFn = autoCls.getMethod("setMockTransport", Function.class);
            Method setDelaysFn = autoCls.getMethod("setRetryDelaysForTest", long[].class);
            Method setSchedDelayFn = autoCls.getMethod("setScheduleDelayForTest", long.class);
            Method validateEpFn = autoCls.getMethod("validateEndpoint", String.class);
            Method buildReqFn = autoCls.getMethod("buildRequestBody", String.class, long.class, String.class, String.class);

            Method storeParse = storeCls.getMethod("parse", String.class);
            final Method storeSave = storeCls.getMethod("save", Context.class, JSONObject.class);
            final Method storeFind = storeCls.getMethod("findItem", Context.class, String.class);
            storeDelete = storeCls.getMethod("delete", Context.class, String.class);
            Method sealFn = personalCls.getMethod("seal", String.class);

            setDelaysFn.invoke(autoObj, new long[]{0L, 0L});
            setSchedDelayFn.invoke(autoObj, 20_000L);

            // 1. Validate HTTPS-only endpoint and GLM thinking disabled / custom isolation
            boolean rejectedHttp = false;
            try {
                validateEpFn.invoke(autoObj, "http://insecure.example/v1");
            } catch (InvocationTargetException e) {
                rejectedHttp = e.getCause() instanceof IllegalArgumentException;
            }
            if (!rejectedHttp) throw new AssertionError("http endpoint must be rejected");

            JSONObject glmBody = (JSONObject) buildReqFn.invoke(
                autoObj,
                "测试通知正文",
                System.currentTimeMillis(),
                "https://open.bigmodel.cn/api/paas/v4",
                "glm-4.7-flash"
            );
            if (!"disabled".equals(glmBody.getJSONObject("thinking").getString("type"))) {
                throw new AssertionError("glm thinking must be disabled");
            }
            JSONObject customBody = (JSONObject) buildReqFn.invoke(
                autoObj,
                "测试通知正文",
                System.currentTimeMillis(),
                "https://example.org/v1",
                "synthetic-model"
            );
            if (customBody.has("thinking")) {
                throw new AssertionError("custom endpoint must not set thinking");
            }

            // Configure synthetic custom provider (no real network, no secrets)
            String sealedKey = (String) sealFn.invoke(personalObj, "sk-synthetic-auto90");
            prefs.edit()
                .putString("endpoint", "https://example.org/v1")
                .putString("model", "synthetic-model")
                .putString("protectedKey", sealedKey)
                .remove("apiKey")
                .putString("target", "自动化测试群")
                .putInt("autoAi_usedToday", 0)
                .putInt("autoAi_cacheHitsToday", 0)
                .putInt("autoAi_failedToday", 0)
                .commit();

            // Reset mode to off first and verify default off
            configureFn.invoke(autoObj, c, new JSONObject().put("mode", "off").put("consent", false));
            JSONObject initState = (JSONObject) stateFn.invoke(autoObj, c);
            if (!"off".equals(initState.getString("mode")) || initState.getBoolean("consent")) {
                throw new AssertionError("expected off state");
            }

            // 2. Opt-in enforcement: enabling without consent=true must fail
            boolean rejectedNoConsent = false;
            try {
                configureFn.invoke(autoObj, c, new JSONObject().put("mode", "assist"));
            } catch (InvocationTargetException e) {
                rejectedNoConsent = e.getCause() instanceof IllegalArgumentException;
            }
            if (!rejectedNoConsent) throw new AssertionError("consent must be required");

            // Seed old history notice BEFORE consent -> must never backfill
            long oldTs = System.currentTimeMillis() - 600_000L;
            JSONObject oldNotice = makeNotice(
                storeObj, storeParse, storeSave, c,
                "自动化测试群", "历史通知" + runTag + "：本周需要整理材料，时间待定", oldTs
            );
            createdIds.add(oldNotice.getString("id"));

            // Explicitly opt in to assist mode with daily limit = 4
            configureFn.invoke(autoObj, c, new JSONObject()
                .put("mode", "assist")
                .put("consent", true)
                .put("dailyLimit", 4));
            oldNotice.put("updated", System.currentTimeMillis()+5000L);
            enqueueFn.invoke(autoObj, c, oldNotice);
            JSONObject afterOld = (JSONObject) stateFn.invoke(autoObj, c);
            if (afterOld.getInt("pendingCount") != 0) {
                throw new AssertionError("old history notice must not backfill");
            }

            // 3. Picture-only & high-confidence clear notice skipped in assist mode
            long now = System.currentTimeMillis() + 10000L;
            JSONObject picOnly = makeNotice(storeObj, storeParse, storeSave, c, "自动化测试群", "[图片]", now);
            picOnly.put("images", new JSONArray().put("/data/user/0/com.campus.campus_prism/files/fake.jpg"));
            storeSave.invoke(storeObj, c, picOnly);
            createdIds.add(picOnly.getString("id"));
            enqueueFn.invoke(autoObj, c, picOnly);

            JSONObject clearNotice = makeNotice(
                storeObj, storeParse, storeSave, c,
                "自动化测试群", "【学院讲座】2027年1月15日下午3点半在九龙湖大礼堂举办学术报告 " + runTag, now + 10
            );
            createdIds.add(clearNotice.getString("id"));
            enqueueFn.invoke(autoObj, c, clearNotice);
            if (((JSONObject) stateFn.invoke(autoObj, c)).getInt("pendingCount") != 0) {
                throw new AssertionError("assist mode must skip picture-only and clear notices");
            }

            // 4. Uncertain notice -> queued (JobScheduler scheduled), text-only payload, multi-task steps compatible with NoticePlan
            final AtomicInteger netCalls = new AtomicInteger(0);
            final AtomicReference<String> midFlightEditId = new AtomicReference<String>(null);
            final Object storeRef = storeObj;
            setMockFn.invoke(autoObj, new Function<JSONObject, JSONObject>() {
                @Override
                public JSONObject apply(JSONObject req) {
                    netCalls.incrementAndGet();
                    try {
                        String userText = req.getJSONObject("body")
                            .getJSONArray("messages").getJSONObject(1).getString("content");
                        if (userText.contains("fake.jpg") || req.getJSONObject("body").toString().contains("images")) {
                            throw new RuntimeException("images leaked to AI request");
                        }
                        if (req.getBoolean("shared") || req.getBoolean("tokenMatchesShared")) {
                            throw new RuntimeException("shared token leaked to custom endpoint");
                        }
                        String editId = midFlightEditId.getAndSet(null);
                        if (editId != null) {
                            JSONObject editing = (JSONObject) storeFind.invoke(storeRef, c, editId);
                            editing.put("name", "用户并发编辑标题");
                            storeSave.invoke(storeRef, c, editing);
                        }
                        if (userText.contains("双节点立项")) {
                            JSONArray steps = new JSONArray()
                                .put(new JSONObject()
                                    .put("name", "提交立项书")
                                    .put("date", "2027-01-05")
                                    .put("time", "18:00")
                                    .put("timeKind", "deadline")
                                    .put("place", "教务系统")
                                    .put("confidence", 92)
                                    .put("evidence", "1月5日18:00前提交立项书"))
                                .put(new JSONObject()
                                    .put("name", "现场答辩")
                                    .put("date", "2027-01-12")
                                    .put("time", "14:00")
                                    .put("timeKind", "event")
                                    .put("place", "教一201")
                                    .put("confidence", 90)
                                    .put("evidence", "1月12日14:00在教一201现场答辩"));
                            return chatResponse(new JSONObject()
                                .put("name", "立项申报与答辩")
                                .put("note", "含立项书提交与现场答辩两项任务")
                                .put("tag", "活动竞赛")
                                .put("relevance", "high")
                                .put("priority", "high")
                                .put("confidence", 91)
                                .put("needsConfirm", true)
                                .put("confirmReason", "包含多项任务")
                                .put("steps", steps));
                        }
                        if (userText.contains("重定向测试")) {
                            return new JSONObject().put("status", 302).put("body", "redirect");
                        }
                        if (userText.contains("限流测试")) {
                            return new JSONObject().put("status", 429).put("body", "busy").put("retryAfterSec", 0);
                        }
                        return chatResponse(new JSONObject()
                            .put("name", "AI覆盖标题")
                            .put("note", "自动提炼摘要")
                            .put("place", "九龙湖")
                            .put("date", "2027-01-20")
                            .put("time", "10:00")
                            .put("timeKind", "event")
                            .put("tag", "事务通知")
                            .put("relevance", "high")
                            .put("priority", "normal")
                            .put("confidence", 88)
                            .put("needsConfirm", false));
                    } catch (Exception e) {
                        throw new RuntimeException(e);
                    }
                }
            });

            String multiRaw = "双节点立项安排" + runTag + "：请于1月5日18:00前提交立项书，并参加1月12日14:00在教一201现场答辩。";
            JSONObject multiNotice = makeNotice(storeObj, storeParse, storeSave, c, "自动化测试群", multiRaw, now + 20);
            multiNotice.put("images", new JSONArray().put("/data/user/0/com.campus.campus_prism/files/fake.jpg"));
            storeSave.invoke(storeObj, c, multiNotice);
            createdIds.add(multiNotice.getString("id"));
            enqueueFn.invoke(autoObj, c, multiNotice);

            // Verify JobScheduler job was scheduled
            JobScheduler js = (JobScheduler) c.getSystemService(Context.JOB_SCHEDULER_SERVICE);
            int jobId = autoCls.getField("JOB_ID").getInt(null);
            JobInfo pendingJob = js != null ? js.getPendingJob(jobId) : null;
            if (pendingJob == null || !pendingJob.getService().getClassName().endsWith("AutoExtractJobService")) {
                throw new AssertionError("expected AutoExtractJobService JobInfo to be scheduled");
            }

            // Dedicated emulator only. Force Android to deliver JobParameters, with the synthetic transport installed.
            try (java.io.InputStream in = new android.os.ParcelFileDescriptor.AutoCloseInputStream(
                    getUiAutomation().executeShellCommand("cmd jobscheduler run -f com.campus.campus_prism " + jobId))) {
                while (in.read() != -1) {}
            }
            for(int n=0;n<120;n++){
                JSONObject saved=(JSONObject)storeFind.invoke(storeObj,c,multiNotice.getString("id"));
                if("自动 AI".equals(saved.optString("source")))break;
                Thread.sleep(100);
            }
            JSONObject updatedMulti = (JSONObject) storeFind.invoke(storeObj, c, multiNotice.getString("id"));
            if (!"立项申报与答辩".equals(updatedMulti.optString("name")) ||
                !"自动 AI".equals(updatedMulti.optString("source")) ||
                updatedMulti.optJSONArray("steps") == null ||
                updatedMulti.optJSONArray("steps").length() != 2 ||
                !updatedMulti.optBoolean("reviewOnly") ||
                !"high".equals(updatedMulti.getJSONObject("autoAi").optString("priority")) ||
                !"high".equals(updatedMulti.getJSONObject("autoAi").optString("relevance"))) {
                throw new AssertionError("multi-task auto AI result mismatch: " + updatedMulti.toString());
            }
            if (netCalls.get() != 1) throw new AssertionError("expected 1 network call, got " + netCalls.get());

            // 5. Loop prevention: re-enqueueing same processed notice must NOT trigger another call
            enqueueFn.invoke(autoObj, c, updatedMulti);
            processFn.invoke(autoObj, c, 10);
            if (netCalls.get() != 1) throw new AssertionError("loop detected on re-enqueue");

            // 6. Cache hit: new notice with identical text uses cache (0 extra network calls, 0 extra quota)
            JSONObject dupMulti = makeNotice(storeObj, storeParse, storeSave, c, "自动化测试群", multiRaw, now + 30);
            createdIds.add(dupMulti.getString("id"));
            enqueueFn.invoke(autoObj, c, dupMulti);
            JSONObject cachedItem = (JSONObject) storeFind.invoke(storeObj, c, dupMulti.getString("id"));
            if (!cachedItem.getJSONObject("autoAi").optBoolean("cached", false) ||
                netCalls.get() != 1) {
                throw new AssertionError("expected cache hit without network call");
            }
            JSONObject stCache = (JSONObject) stateFn.invoke(autoObj, c);
            if (stCache.getInt("usedToday") != 1 || stCache.getInt("cacheHitsToday") < 1) {
                throw new AssertionError("cache hit must not spend quota");
            }

            // 7. Auto mode + mid-flight stale overwrite guard (quota 2/4, netCalls=2)
            configureFn.invoke(autoObj, c, new JSONObject().put("mode", "auto").put("consent", true));
            JSONObject staleNotice = makeNotice(
                storeObj, storeParse, storeSave, c,
                "自动化测试群", "常规会议" + runTag + "：2027年1月20日上午10点在九龙湖开会讨论方案", now + 40
            );
            createdIds.add(staleNotice.getString("id"));
            enqueueFn.invoke(autoObj, c, staleNotice);
            midFlightEditId.set(staleNotice.getString("id"));
            processFn.invoke(autoObj, c, 10);
            JSONObject afterStale = (JSONObject) storeFind.invoke(storeObj, c, staleNotice.getString("id"));
            if (!"用户并发编辑标题".equals(afterStale.optString("name"))) {
                throw new AssertionError("mid-flight stale AI result overwrote user edit");
            }
            if (netCalls.get() != 2) throw new AssertionError("expected netCalls=2, got " + netCalls.get());

            // 8. Redirect 302 -> non-retryable immediate fallback (quota 3/4, netCalls=3)
            JSONObject redirNotice = makeNotice(
                storeObj, storeParse, storeSave, c,
                "自动化测试群", "重定向测试" + runTag + "：请核对本周提交安排", now + 50
            );
            createdIds.add(redirNotice.getString("id"));
            enqueueFn.invoke(autoObj, c, redirNotice);
            processFn.invoke(autoObj, c, 10);
            JSONObject afterRedir = (JSONObject) storeFind.invoke(storeObj, c, redirNotice.getString("id"));
            if (!"fallback".equals(afterRedir.getJSONObject("autoAi").optString("status"))) {
                throw new AssertionError("302 must fallback immediately");
            }
            if (netCalls.get() != 3) throw new AssertionError("302 must not retry, netCalls=" + netCalls.get());

            // 9. Bounded retry on 429 -> 3 attempts max then fallback (quota 4/4, netCalls=6)
            JSONObject rateNotice = makeNotice(
                storeObj, storeParse, storeSave, c,
                "自动化测试群", "限流测试" + runTag + "：请尽快确认实践名单", now + 60
            );
            createdIds.add(rateNotice.getString("id"));
            enqueueFn.invoke(autoObj, c, rateNotice);
            processFn.invoke(autoObj, c, 10);
            JSONObject afterRate = (JSONObject) storeFind.invoke(storeObj, c, rateNotice.getString("id"));
            if (!"fallback".equals(afterRate.getJSONObject("autoAi").optString("status"))) {
                throw new AssertionError("429 exhaustion must fallback");
            }
            if (netCalls.get() != 6) { // 3 prior + 3 bounded attempts
                throw new AssertionError("expected 3 bounded attempts on 429, total calls=" + netCalls.get());
            }

            // 10. Quota limit reached (4/4) -> next notice falls back immediately without network
            JSONObject overQuota = makeNotice(
                storeObj, storeParse, storeSave, c,
                "自动化测试群", "超额测试" + runTag + "：请同学们准备下周实验报告", now + 70
            );
            createdIds.add(overQuota.getString("id"));
            enqueueFn.invoke(autoObj, c, overQuota);
            processFn.invoke(autoObj, c, 10);
            JSONObject afterQuota = (JSONObject) storeFind.invoke(storeObj, c, overQuota.getString("id"));
            if (!"quota".equals(afterQuota.getJSONObject("autoAi").optString("status")) ||
                netCalls.get() != 6) {
                throw new AssertionError("quota exceeded must skip network");
            }

            // 11. Config change revokes consent automatically & resume is safe
            prefs.edit().putString("model", "other-model").commit();
            JSONObject revokedState = (JSONObject) stateFn.invoke(autoObj, c);
            if (!"off".equals(revokedState.getString("mode")) ||
                revokedState.getBoolean("consent") ||
                !revokedState.getBoolean("revoked")) {
                throw new AssertionError("config change must revoke auto AI consent");
            }
            resumeFn.invoke(autoObj, c);

            out.putString("status", "PASS v0.9.0 Android forced job + auto-ai offline queue, consent, assist/auto, cache, quota, retry, stale-guard, multi-task, revoke");
            finish(Activity.RESULT_OK, out);
        } catch (Throwable e) {
            out.putString("error", e.toString());
            finish(Activity.RESULT_CANCELED, out);
        } finally {
            try {
                if (autoCls != null && autoObj != null) {
                    autoCls.getMethod("setMockTransport", Function.class).invoke(autoObj, new Object[]{null});
                    autoCls.getMethod("setScheduleDelayForTest", long.class).invoke(autoObj, 0L);
                    autoCls.getMethod("setRetryDelaysForTest", long[].class).invoke(autoObj, new long[]{15_000L, 45_000L});
                    autoCls.getMethod("configure", Context.class, JSONObject.class)
                        .invoke(autoObj, c, new JSONObject().put("mode", "off").put("consent", false));
                }
                if (storeObj != null && storeDelete != null) {
                    for (String id : createdIds) {
                        storeDelete.invoke(storeObj, c, id);
                    }
                }
            } catch (Throwable ignored) {}
        }
    }
}
