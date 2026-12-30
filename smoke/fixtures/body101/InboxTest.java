package com.campus.previewtest;

import android.app.Instrumentation;
import android.app.Notification;
import android.os.Bundle;
import org.json.JSONObject;

public class InboxTest extends Instrumentation {
    public void onCreate(Bundle b) {
        super.onCreate(b);
        start();
    }

    private Class<?> type(String name) throws Exception {
        return getTargetContext().getClassLoader().loadClass("com.campus.campus_prism." + name);
    }

    private String read(Notification n) throws Exception {
        Class<?> cls = type("NotificationBody");
        return (String) cls.getMethod("read", Notification.class).invoke(cls.getField("INSTANCE").get(null), n);
    }

    private void check(String expected, String actual) {
        if (!expected.equals(actual)) throw new AssertionError("Mismatch at " + actual.length());
    }

    public void onStart() {
        Bundle result = new Bundle();
        try {
            String sender = "老师123：";
            String shortText = "【活动通知】\n参加对象为大一同学，以及 1";
            String full = shortText + "2 名志愿者。明天八点在教一楼集合。";
            Notification n = new Notification();
            n.extras.putCharSequence(Notification.EXTRA_BIG_TEXT, sender + shortText);
            n.extras.putCharSequence(Notification.EXTRA_TEXT, sender + full);
            check(sender + full, read(n));
            n.extras.remove(Notification.EXTRA_TEXT);
            Bundle old = new Bundle(), latest = new Bundle();
            old.putCharSequence("text", full + "历史消息不应被选中");
            latest.putCharSequence("text", full);
            n.extras.putParcelableArray(Notification.EXTRA_MESSAGES, new Bundle[]{old, latest});
            check(sender + full, read(n));
            latest.putCharSequence("text", "另一条通知，另一个人的内容。");
            check(sender + shortText, read(n));
            n.extras.putCharSequenceArray(Notification.EXTRA_TEXT_LINES, new String[]{"其他消息", full});
            check(sender + full, read(n));
            n.extras.clear();
            n.tickerText = full;
            check(full, read(n));
            n.extras.putCharSequence(Notification.EXTRA_TEXT, shortText + "…");
            check(full, read(n));
            String longText = full + new String(new char[12000]).replace('\0', '文') + "末尾截止时间 17:30";
            n.extras.putCharSequence(Notification.EXTRA_BIG_TEXT, longText);
            check(longText, read(n));
            Class<?> ai = type("AutoExtract");
            JSONObject request = (JSONObject) ai.getMethod("buildRequestBody", String.class, long.class,
                String.class, String.class).invoke(ai.getField("INSTANCE").get(null), read(n),
                System.currentTimeMillis(), "https://example.org", "test");
            check(longText, request.getJSONArray("messages").getJSONObject(1).getString("content"));
            result.putString("checks", "PASS 8, chars=" + longText.length());
            finish(-1, result);
        } catch (Throwable t) {
            result.putString("error", android.util.Log.getStackTraceString(t));
            finish(0, result);
        }
    }
}
