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

            Bitmap avatar = Bitmap.createBitmap(128, 128, Bitmap.Config.ARGB_8888);
            avatar.eraseColor(Color.BLUE);
            Bitmap poster = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888);
            poster.eraseColor(Color.rgb(20, 120, 220));

            long t0 = System.currentTimeMillis();
            send(s, "无关群", "不应入库" + marker, poster, avatar, t0);
            send(s, marker, "辅导员：【学院讲座】今天下午3点半", avatar, avatar, t0 + 10);
            // 同一通知重投去重
            send(s, marker, "辅导员：【学院讲座】今天下午3点半", null, avatar, t0 + 10);
            send(s, marker, "辅导员：地点：九龙湖大礼堂", null, avatar, t0 + 20);
            Thread.sleep(7200);

            // 延迟到达的附图（在 60 秒窗口内合并到已提交通知）
            send(s, marker, "辅导员：[图片]", poster, avatar, System.currentTimeMillis());
            Thread.sleep(7200);

            // 模拟闲聊通知：即使开启 auto=true 也仅安静保留，不能自动加入或计入待确认
            send(s, marker, "同学A：收到", null, avatar, System.currentTimeMillis());
            Thread.sleep(7200);

            String savedImagePath = null;
            int activeCount = 0;
            int quietChitchatCount = 0;
            try (SQLiteDatabase db = SQLiteDatabase.openDatabase(
                    c.getDatabasePath("campus.db").getPath(), null, SQLiteDatabase.OPEN_READONLY)) {
                // 验证 v0.4.0 持久化队列与去重表存在
                try (android.database.Cursor tc = db.rawQuery(
                        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('items','pending_queue','dedup_log','reminder_fired')",
                        null)) {
                    if (tc.getCount() != 4) throw new AssertionError("missing v0.4.0 tables: " + tc.getCount());
                }
                try (android.database.Cursor r = db.rawQuery(
                        "SELECT data FROM items WHERE data LIKE ?", new String[]{"%" + marker + "%"})) {
                    while (r.moveToNext()) {
                        JSONObject j = new JSONObject(r.getString(0));
                        if (j.optBoolean("active", false)) {
                            activeCount++;
                            if (!j.getBoolean("inbox") ||
                                !j.getString("tag").equals("学院讲座") ||
                                !j.getString("place").contains("大礼堂") ||
                                !j.getString("sender").equals("辅导员")) {
                                throw new AssertionError("fields");
                            }
                            JSONArray imgs = j.optJSONArray("images");
                            if (imgs == null || imgs.length() != 1)
                                throw new AssertionError("expected 1 filtered & delayed-merged image");
                            savedImagePath = imgs.getString(0);
                        } else if (j.optBoolean("isChitchat", false) && !j.optBoolean("needsConfirm", true) && j.optBoolean("quiet",false) && "闲聊".equals(j.optString("category"))) {
                            quietChitchatCount++;
                        }
                    }
                }
            }
            if (activeCount != 1 || quietChitchatCount != 1)
                throw new AssertionError("active=" + activeCount + " chitchat=" + quietChitchatCount);
            if (savedImagePath == null || !new File(savedImagePath).exists())
                throw new AssertionError("saved image file missing");

            avatar.recycle();
            poster.recycle();

            result.putString("status", "PASS v0.7.0 filter, avatar-skip, dedup, chitchat-gate, queue-tables, delayed-merge");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", e.toString());
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
