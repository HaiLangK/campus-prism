package com.campus.previewtest;

import android.app.Instrumentation;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.os.Bundle;
import java.lang.reflect.Method;
import org.json.JSONArray;
import org.json.JSONObject;

/** Only on an isolated emulator. Run once to seed, then again after both alarms. */
public class InboxTest extends Instrumentation {
    @Override public void onCreate(Bundle args) { super.onCreate(args); start(); }
    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            Context context = getTargetContext();
            Class<?> type = context.getClassLoader().loadClass("com.campus.campus_prism.Store");
            Object store = type.getField("INSTANCE").get(null);
            Method save = type.getMethod("save", Context.class, JSONObject.class);
            long started = System.currentTimeMillis();
            if (context.getDatabasePath("campus.db").exists()) {
                try (SQLiteDatabase db = SQLiteDatabase.openDatabase(
                        context.getDatabasePath("campus.db").getPath(), null, SQLiteDatabase.OPEN_READONLY);
                     Cursor items = db.rawQuery("SELECT id,data FROM items WHERE id IN ('natural93b-0','natural93b-1') ORDER BY id",null)) {
                    if (items.moveToFirst()) {
                        if (items.getCount()!=2) throw new AssertionError("Lost an item");
                        JSONObject item = new JSONObject(items.getString(1));
                        long at = item.getLong("at");
                        if (item.optBoolean("done") || item.getJSONArray("remindLeads").length()!=2 ||
                            !items.moveToNext() || !new JSONObject(items.getString(1)).getBoolean("done"))
                            throw new AssertionError("Changed item data");
                        try (Cursor fired = db.rawQuery("SELECT task_id,fired_at FROM reminder_fired WHERE task_id IN ('natural93b-0','natural93b-1') ORDER BY fired_at",null)) {
                            if (fired.getCount()!=2) throw new AssertionError("Fired count " + fired.getCount());
                            for (int lead : new int[]{15,10}) {
                                if (!fired.moveToNext() || !"natural93b-0".equals(fired.getString(0)))
                                    throw new AssertionError("Cancelled task fired");
                                long delay = fired.getLong(1) - (at - lead*60000L);
                                if (delay<0) throw new AssertionError("Early delivery");
                                result.putLong("delayMs"+lead,delay);
                            }
                        }
                        result.putString("result","PASS both fired, cancelled stayed silent, both tasks persisted");
                        finish(-1,result);
                        return;
                    }
                }
            }
            for (int i=0; i<2; i++) {
                JSONObject item = new JSONObject().put("id","natural93b-"+i)
                    .put("name",i==0?"模拟提醒 · 小组讨论":"已取消提醒")
                    .put("tag","事务通知").put("created",started).put("at",started+925000)
                    .put("active",true).put("timed",true).put("timeKind","event")
                    .put("remindLeads",new JSONArray().put(15).put(10));
                save.invoke(store,context,item);
                if (i==1) save.invoke(store,context,item.put("done",true));
            }
            result.putString("result","scheduled at "+started+"; leads 15/10; expect +25s / +325s");
            finish(-1,result);
        } catch (Throwable error) {
            result.putString("failure",error.toString());
            finish(0,result);
        }
    }
}
