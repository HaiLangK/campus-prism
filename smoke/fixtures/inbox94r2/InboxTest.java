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

            String marker = "合成验收" + System.currentTimeMillis();
            c.getSharedPreferences("campus", 0).edit()
                .putString("target", marker)
                .putLong("targetSetAt", System.currentTimeMillis() - 1000L)
                .putBoolean("auto", true)
                .commit();

            long now = System.currentTimeMillis();
            String group = marker + "_meeting";
            String[] fragments = {"明天晚上开班会","七点半开始","地点在教三301","记得带学生证"};
            for(int i=0;i<fragments.length;i++)
                commitOne(c,store,commitBatch,batchCtor,partCtor,group,"班长",fragments[i],now+i*23000);
            List<JSONObject> rows=loadGroup(c,group);
            check(rows.size()==1,"fragment count "+rows.size());
            JSONObject item=rows.get(0);
            check(item.getJSONArray("timeline").length()==4,"missing original messages");
            Calendar when=Calendar.getInstance();
            when.setTimeInMillis(item.getLong("at"));
            check(item.optBoolean("timed") && when.get(Calendar.HOUR_OF_DAY)==19 && when.get(Calendar.MINUTE)==30,"expected 19:30, got "+when.getTime()+" active="+item.optBoolean("active")+" raw="+item.optString("raw")+" direct="+stCls.getMethod("parse",String.class).invoke(store,item.optString("raw")));
            check("教三301".equals(item.optString("place")),"place "+item.optString("place"));
            commitOne(c,store,commitBatch,batchCtor,partCtor,group,"班长","周五前提交高数作业",now+96000);
            check(loadGroup(c,group).size()==2,"unrelated homework swallowed");
            Method parse=stCls.getMethod("parse",String.class);
            JSONObject multi=(JSONObject)parse.invoke(store,"周三前交高数作业，周五晚上八点前提交物理实验报告，下周一英语听写。");
            JSONArray steps=multi.getJSONArray("steps");
            check(steps.length()==3,"expected 3 tasks "+steps);
            int[] days={Calendar.WEDNESDAY,Calendar.FRIDAY,Calendar.MONDAY};
            for(int i=0;i<3;i++){
                when.setTimeInMillis(steps.getJSONObject(i).getLong("at"));
                check(when.get(Calendar.DAY_OF_WEEK)==days[i],"wrong day "+steps);
                if(i==1) check(when.get(Calendar.HOUR_OF_DAY)==20,"wrong deadline "+steps);
            }
            for(String msg:new String[]{"明天晚上七点开班会，地点在教三301，请带学生证","原定明天的班会推迟到周五晚上，地点不变"})
                check(((JSONObject)parse.invoke(store,msg)).optJSONArray("steps")==null,"false split "+msg);
            multi.put("group",marker+"_work").put("inbox",true).put("active",false);
            save.invoke(store,c,multi);
            JSONObject saved=(JSONObject)find.invoke(store,c,multi.getString("id"));
            String second=steps.getJSONObject(1).getString("id");
            check(saved.getJSONArray("steps").getJSONObject(1).getString("id").equals(second),"unstable task ID");
            JSONObject add=new JSONObject().put("op","add").put("id",saved.getString("id"))
                .put("rev",saved.optString("threadRev")).put("ids",new JSONArray().put(second));
            apply.invoke(plan,c,add);
            JSONObject child=(JSONObject)find.invoke(store,c,second);
            check(child.optBoolean("active") && child.getString("raw").contains("物理") &&
                find.invoke(store,c,steps.getJSONObject(0).getString("id"))==null,"partial add or evidence lost");
            try { apply.invoke(plan,c,add); throw new AssertionError("replayed selections"); }
            catch(InvocationTargetException expected){check(expected.getCause() instanceof IllegalArgumentException,"wrong replay guard");}
            for(String msg:new String[]{"收到，明天交作业","@小明明天交作业","记得带计算器","七点半开始"}) check(!((JSONObject)parse.invoke(store,msg)).optBoolean("isChitchat"),"task filtered "+msg);
            for(String msg:new String[]{"收到！！","谢谢老师～","👌"})
                check(((JSONObject)parse.invoke(store,msg)).optBoolean("quiet"),"not quiet "+msg);
            for(String msg:new String[]{"明天班会不取消","请问明天班会取消了吗？","明天班会照常进行"})
                check(!((JSONObject)parse.invoke(store,msg)).has("proposal"),"false cancellation "+msg);
            JSONObject cancellation=(JSONObject)parse.invoke(store,"明天班会取消");
            check("取消".equals(cancellation.getJSONObject("proposal").getString("type")) &&
                cancellation.optBoolean("reviewOnly"),"missing cancellation review");
            Method batchSave=stCls.getMethod("savePreview",Context.class,JSONObject.class);
            JSONObject a=new JSONObject().put("name","作业一").put("id",marker+"_a").put("active",true).put("at",now+86400000);
            JSONObject b=new JSONObject(a.toString()).put("name","作业二").put("id",marker+"_b");
            JSONObject req=new JSONObject().put("items",new JSONArray().put(a).put(a));
            try{ batchSave.invoke(store,c,req); throw new AssertionError("duplicate accepted"); }
            catch(InvocationTargetException expected){check(expected.getCause() instanceof IllegalArgumentException,"bad exception");}
            check(find.invoke(store,c,a.getString("id"))==null,"partial save after failure");
            req.put("items",new JSONArray().put(a).put(b));
            batchSave.invoke(store,c,req);
            check(find.invoke(store,c,a.getString("id"))!=null && find.invoke(store,c,b.getString("id"))!=null,"batch missing");
            result.putString("status","PASS 4 fragments, location, 19:30, topic isolation, 3 deadlines, selective add, replay, chitchat, change guards, batch rollback and commit");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("error", android.util.Log.getStackTraceString(e));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}

