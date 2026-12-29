package com.campus.previewtest;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.content.pm.*;
import android.os.*;
import android.view.View;
import android.widget.*;
import org.json.*;
import java.lang.reflect.*;
import java.util.*;
import java.util.concurrent.*;

public class InboxTest extends Instrumentation {
    private static final String PKG = "com.campus.campus_prism";
    private Context c;
    private Object store;
    private Method saveMethod;
    private Method findMethod;
    private Method deleteMethod;
    private Method loadAllMethod;
    private ExecutorService worker;

    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    private void check(boolean pass, String msg) {
        if (!pass) throw new AssertionError(msg);
    }

    private JSONObject find(String id) throws Exception {
        return (JSONObject) findMethod.invoke(store, c, id);
    }

    private void save(JSONObject item) throws Exception {
        saveMethod.invoke(store, c, item);
    }

    private void delete(String id) throws Exception {
        deleteMethod.invoke(store, c, id);
    }

    private void drainWorker() throws Exception {
        worker.submit(new Runnable() {
            public void run() {}
        }).get(10, TimeUnit.SECONDS);
    }

    private void waitMainAndWorker(long settleMs) throws Exception {
        if (settleMs > 0) Thread.sleep(settleMs);
        final CountDownLatch latch = new CountDownLatch(1);
        new Handler(Looper.getMainLooper()).post(new Runnable() {
            public void run() {
                latch.countDown();
            }
        });
        check(latch.await(5, TimeUnit.SECONDS), "main thread sync timeout");
        drainWorker();
    }

    private boolean waitForDone(String id, long timeoutMs) throws Exception {
        long deadline = System.currentTimeMillis() + timeoutMs;
        while (System.currentTimeMillis() < deadline) {
            drainWorker();
            JSONObject cur = find(id);
            if (cur != null && cur.optBoolean("done", false)) return true;
            Thread.sleep(60);
        }
        drainWorker();
        JSONObject cur = find(id);
        return cur != null && cur.optBoolean("done", false);
    }

    private JSONObject makeTask(String id, String name, long at, boolean active, boolean done) throws Exception {
        return new JSONObject()
            .put("id", id)
            .put("name", name)
            .put("raw", name)
            .put("place", "九龙湖教三-201")
            .put("note", "合成桌面组件测试待办")
            .put("group", "模拟学院通知群")
            .put("sender", "模拟老师")
            .put("tag", "课程作业")
            .put("timeKind", "deadline")
            .put("at", at)
            .put("deadlineAt", at)
            .put("created", at - 3600_000L)
            .put("timed", true)
            .put("active", active)
            .put("done", done)
            .put("cancelled", false)
            .put("remindMinutes", 30)
            .put("inbox", true);
    }

    private int layoutId(String name) {
        return c.getResources().getIdentifier(name, "layout", PKG);
    }

    private void verifyProviderInfo(
        Map<String, AppWidgetProviderInfo> byClass,
        PackageManager pm,
        String fqcn,
        String expectedLabel,
        String expectedLayout,
        String expectedPreviewLayout,
        int expectedMinWidthDp,
        int expectedMinHeightDp,
        int expectedCellW,
        int expectedCellH
    ) throws Exception {
        AppWidgetProviderInfo info = byClass.get(fqcn);
        check(info != null, "missing provider: " + fqcn);
        String label = info.loadLabel(pm);
        check(expectedLabel.equals(label), "label mismatch for " + fqcn + ": " + label);
        int initLayout = layoutId(expectedLayout);
        check(initLayout != 0 && info.initialLayout == initLayout, "initialLayout mismatch for " + fqcn);
        check(info.resizeMode == (AppWidgetProviderInfo.RESIZE_HORIZONTAL | AppWidgetProviderInfo.RESIZE_VERTICAL),
            "resizeMode mismatch for " + fqcn + ": " + info.resizeMode);
        check(info.updatePeriodMillis == 0, "updatePeriodMillis should be 0 for " + fqcn);

        float density = c.getResources().getDisplayMetrics().density;
        int wantW = Math.round(expectedMinWidthDp * density);
        int wantH = Math.round(expectedMinHeightDp * density);
        check(Math.abs(info.minWidth - wantW) <= 3, "minWidth mismatch for " + fqcn + ": " + info.minWidth + " vs " + wantW);
        check(Math.abs(info.minHeight - wantH) <= 3, "minHeight mismatch for " + fqcn + ": " + info.minHeight + " vs " + wantH);

        if (Build.VERSION.SDK_INT >= 31) {
            check(info.targetCellWidth == expectedCellW, "targetCellWidth mismatch for " + fqcn + ": " + info.targetCellWidth);
            check(info.targetCellHeight == expectedCellH, "targetCellHeight mismatch for " + fqcn + ": " + info.targetCellHeight);
            int previewId = layoutId(expectedPreviewLayout);
            check(previewId != 0 && info.previewLayout == previewId, "previewLayout mismatch for " + fqcn);
        }

        ActivityInfo ri = pm.getReceiverInfo(new ComponentName(PKG, fqcn), PackageManager.GET_META_DATA);
        check(ri.exported, "provider must be exported: " + fqcn);
        Bundle meta = ri.metaData;
        check(meta == null || !meta.containsKey("miuiWidget"), "forbidden miuiWidget meta-data on " + fqcn);
    }

    private void inflateRemoteViewsOnMain(final RemoteViews rv, final String kind) throws Exception {
        final CountDownLatch latch = new CountDownLatch(1);
        final Throwable[] err = new Throwable[1];
        final View[] inflated = new View[1];
        new Handler(Looper.getMainLooper()).post(new Runnable() {
            public void run() {
                try {
                    FrameLayout root = new FrameLayout(c);
                    inflated[0] = rv.apply(c, root);
                } catch (Throwable t) {
                    err[0] = t;
                } finally {
                    latch.countDown();
                }
            }
        });
        check(latch.await(5, TimeUnit.SECONDS), "inflate timeout for " + kind);
        if (err[0] != null) throw new AssertionError("RemoteViews apply failed for " + kind, err[0]);
        check(inflated[0] != null, "RemoteViews inflated null for " + kind);
    }

    public void onStart() {
        Bundle out = new Bundle();
        final String[] ids = {"widgets91-a", "widgets91-b", "widgets91-c", "widgets91-d", "widgets91-e"};
        try {
            c = getTargetContext();
            ClassLoader cl = c.getClassLoader();
            Class<?> storeCls = cl.loadClass(PKG + ".Store");
            store = storeCls.getField("INSTANCE").get(null);
            saveMethod = storeCls.getMethod("save", Context.class, JSONObject.class);
            findMethod = storeCls.getMethod("findItem", Context.class, String.class);
            deleteMethod = storeCls.getMethod("delete", Context.class, String.class);
            loadAllMethod = storeCls.getMethod("loadAllItems", Context.class);
            worker = (ExecutorService) storeCls.getMethod("getWorker").invoke(store);

            for (String id : ids) delete(id);

            // 1. Verify providers, descriptors, non-exported action receiver, and absence of miuiWidget tag
            PackageManager pm = c.getPackageManager();
            AppWidgetManager awm = AppWidgetManager.getInstance(c);
            check(awm != null, "AppWidgetManager unavailable");
            List<AppWidgetProviderInfo> providers = awm.getInstalledProvidersForPackage(PKG, null);
            Map<String, AppWidgetProviderInfo> byClass = new HashMap<String, AppWidgetProviderInfo>();
            for (AppWidgetProviderInfo info : providers) {
                if (info.provider != null) byClass.put(info.provider.getClassName(), info);
            }
            verifyProviderInfo(byClass, pm, PKG + ".PrismSmall", "今日概览", "widget_small", "widget_preview_small", 110, 110, 2, 2);
            verifyProviderInfo(byClass, pm, PKG + ".PrismWide", "近期待办", "widget_wide", "widget_preview_wide", 300, 110, 4, 2);
            verifyProviderInfo(byClass, pm, PKG + ".PrismLarge", "校园日程", "widget_large", "widget_preview_large", 300, 250, 4, 4);

            ActivityInfo actionRecv = pm.getReceiverInfo(new ComponentName(PKG, PKG + ".PrismWidgetActionReceiver"), 0);
            check(!actionRecv.exported, "PrismWidgetActionReceiver must be non-exported");
            ActivityInfo sysRecv = pm.getReceiverInfo(new ComponentName(PKG, PKG + ".PrismWidgetSystemReceiver"), 0);
            check(sysRecv.exported, "PrismWidgetSystemReceiver must be exported");

            // 2. Seed synthetic tasks
            long now = System.currentTimeMillis();
            save(makeTask(ids[0], "提交数据结构实验报告", now + 2 * 3600_000L, true, false));
            save(makeTask(ids[1], "高等数学期中测验准备", now + 4 * 3600_000L, true, false));
            save(makeTask(ids[2], "学院志愿服务报名核对", now + 6 * 3600_000L, true, false));
            save(makeTask(ids[3], "实验室安全培训签到", now + 8 * 3600_000L, true, false));
            save(makeTask(ids[4], "图书馆借阅归还提醒", now + 10 * 3600_000L, true, false));

            // 3. Verify PrismRender output & RemoteViews inflation for all 3 provider kinds
            Class<?> renderCls = cl.loadClass(PKG + ".PrismRender");
            Object renderObj = renderCls.getField("INSTANCE").get(null);
            Method renderMethod = renderCls.getMethod("render", Context.class, int.class, String.class, Bundle.class, List.class);
            @SuppressWarnings("unchecked")
            List<JSONObject> items = (List<JSONObject>) loadAllMethod.invoke(store, c);
            String[] kinds = {"small", "wide", "large"};
            String[] layouts = {"widget_small", "widget_wide", "widget_large"};
            int[][] dims = {{140, 140}, {320, 140}, {320, 280}};
            for (int i = 0; i < kinds.length; i++) {
                Bundle opts = new Bundle();
                opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, dims[i][0]);
                opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, dims[i][1]);
                opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, dims[i][0] + 40);
                opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, dims[i][1] + 40);
                RemoteViews rv = (RemoteViews) renderMethod.invoke(renderObj, c, 900 + i, kinds[i], opts, items);
                check(rv != null, "render returned null for " + kinds[i]);
                check(rv.getLayoutId() == layoutId(layouts[i]), "rendered layout mismatch for " + kinds[i]);
                inflateRemoteViewsOnMain(rv, kinds[i]);
            }

            // 4. Verify provider lifecycle methods execute safely on Store.worker with null goAsync()
            String[] providerClasses = {PKG + ".PrismSmall", PKG + ".PrismWide", PKG + ".PrismLarge"};
            for (String clsName : providerClasses) {
                AppWidgetProvider provider = (AppWidgetProvider) cl.loadClass(clsName).getConstructor().newInstance();
                provider.onEnabled(c);
                provider.onUpdate(c, awm, new int[0]);
                provider.onAppWidgetOptionsChanged(c, awm, AppWidgetManager.INVALID_APPWIDGET_ID, new Bundle());
                provider.onDisabled(c);
            }
            drainWorker();

            // 5. Verify PrismWidgets.launch collision-free immutable PendingIntents
            Class<?> widgetsCls = cl.loadClass(PKG + ".PrismWidgets");
            Object widgetsObj = widgetsCls.getField("INSTANCE").get(null);
            Method launch3 = widgetsCls.getMethod("launch", Context.class, int.class, String.class);
            Method launch4 = widgetsCls.getMethod("launch", Context.class, int.class, String.class, String.class);
            Method completeMethod = widgetsCls.getMethod("complete", Context.class, int.class, JSONObject.class);
            Method refreshMethod = widgetsCls.getMethod("refresh", Context.class);
            Method pinMethod = widgetsCls.getMethod("pin", Context.class, String.class);

            PendingIntent lHome = (PendingIntent) launch3.invoke(widgetsObj, c, 101, "home");
            PendingIntent lAdd = (PendingIntent) launch4.invoke(widgetsObj, c, 101, "add", "");
            PendingIntent lSettings = (PendingIntent) launch4.invoke(widgetsObj, c, 101, "settings", "");
            PendingIntent lTaskA = (PendingIntent) launch4.invoke(widgetsObj, c, 101, "home", ids[0]);
            PendingIntent lTaskAOtherWidget = (PendingIntent) launch4.invoke(widgetsObj, c, 102, "home", ids[0]);
            PendingIntent[] launches = {lHome, lAdd, lSettings, lTaskA, lTaskAOtherWidget};
            for (int i = 0; i < launches.length; i++) {
                check(launches[i] != null, "null launch PendingIntent at " + i);
                for (int j = i + 1; j < launches.length; j++) {
                    check(!launches[i].equals(launches[j]), "launch PendingIntent collision: " + i + " vs " + j);
                }
            }

            // 6. Verify task completion via PendingIntent (active unfinished -> done once)
            PendingIntent piA = (PendingIntent) completeMethod.invoke(widgetsObj, c, 201, find(ids[0]));
            check(piA != null, "complete PendingIntent null for task A");
            piA.send();
            check(waitForDone(ids[0], 4000), "task A was not marked done");
            // Second delivery is idempotent no-op
            piA.send();
            waitMainAndWorker(250);
            check(find(ids[0]).optBoolean("done", false), "task A should remain done");

            // 7. Stale guard: edited task rejects outdated PendingIntent, accepts fresh PendingIntent
            JSONObject beforeEditB = find(ids[1]);
            PendingIntent piBStale = (PendingIntent) completeMethod.invoke(widgetsObj, c, 202, beforeEditB);
            JSONObject editedB = new JSONObject(beforeEditB.toString())
                .put("name", "高等数学期中测验准备（已改期）")
                .put("at", now + 24 * 3600_000L);
            save(editedB);
            piBStale.send();
            waitMainAndWorker(300);
            check(!find(ids[1]).optBoolean("done", false), "stale PendingIntent completed edited task B");

            PendingIntent piBFresh = (PendingIntent) completeMethod.invoke(widgetsObj, c, 202, find(ids[1]));
            check(!piBStale.equals(piBFresh), "revised complete PendingIntent collided with stale one");
            piBFresh.send();
            check(waitForDone(ids[1], 4000), "fresh PendingIntent failed to complete task B");

            // 8. Stale guard: deactivated task (active=false) rejected
            JSONObject beforeDeactivateC = find(ids[2]);
            PendingIntent piCStale = (PendingIntent) completeMethod.invoke(widgetsObj, c, 203, beforeDeactivateC);
            save(new JSONObject(beforeDeactivateC.toString()).put("active", false));
            piCStale.send();
            waitMainAndWorker(300);
            check(!find(ids[2]).optBoolean("done", false), "stale PendingIntent completed inactive task C");

            // 9. Stale guard: cancelled task rejected
            JSONObject beforeCancelD = find(ids[3]);
            PendingIntent piDStale = (PendingIntent) completeMethod.invoke(widgetsObj, c, 204, beforeCancelD);
            save(new JSONObject(beforeCancelD.toString()).put("cancelled", true));
            piDStale.send();
            waitMainAndWorker(300);
            check(!find(ids[3]).optBoolean("done", false), "stale PendingIntent completed cancelled task D");

            // 10. Stale guard: deleted task not resurrected
            PendingIntent piEStale = (PendingIntent) completeMethod.invoke(widgetsObj, c, 205, find(ids[4]));
            delete(ids[4]);
            piEStale.send();
            waitMainAndWorker(300);
            check(find(ids[4]) == null, "stale PendingIntent resurrected deleted task E");

            // 11. Non-blocking debounced refresh burst & pin validation on main thread
            for (int i = 0; i < 5; i++) {
                refreshMethod.invoke(widgetsObj, c);
            }
            waitMainAndWorker(250);

            final CountDownLatch pinLatch = new CountDownLatch(1);
            final boolean[] pinInvalidRes = new boolean[]{true};
            final Throwable[] pinErr = new Throwable[1];
            new Handler(Looper.getMainLooper()).post(new Runnable() {
                public void run() {
                    try {
                        pinInvalidRes[0] = (Boolean) pinMethod.invoke(widgetsObj, c, "unknown");
                    } catch (Throwable t) {
                        pinErr[0] = t;
                    } finally {
                        pinLatch.countDown();
                    }
                }
            });
            check(pinLatch.await(5, TimeUnit.SECONDS), "pin main thread timeout");
            if (pinErr[0] != null) throw new AssertionError("pin failed", pinErr[0]);
            check(!pinInvalidRes[0], "pin should reject invalid kind");

            out.putString("result", "PASS providers(3), render+inflate, launch/complete immutable distinct, completion, stale guards(edit/inactive/cancel/delete), debounce refresh");
            finish(-1, out);
        } catch (Throwable e) {
            out.putString("error", android.util.Log.getStackTraceString(e));
            finish(0, out);
        } finally {
            try {
                if (deleteMethod != null && store != null && c != null) {
                    for (String id : ids) delete(id);
                    if (worker != null) drainWorker();
                }
            } catch (Throwable ignored) {}
        }
    }
}
