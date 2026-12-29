package com.campus.previewtest;

import android.app.*;
import android.content.*;
import android.database.sqlite.SQLiteDatabase;
import android.os.Bundle;
import java.io.*;
import java.lang.reflect.*;
import org.json.*;

// Only for an isolated offline emulator. Never read or write production data.
public class InboxTest extends Instrumentation {
    Context c;
    String stage;
    final String id="prism-safety-synthetic-94";
    final String secret="synthetic-credential-must-not-appear";
    public void onCreate(Bundle args){ super.onCreate(args); stage=args.getString("stage"); start(); }
    void check(boolean ok,String why){ if(!ok) throw new AssertionError(why); }
    Object call(String owner,String method,Object... args)throws Exception{
        Class<?> cl=c.getClassLoader().loadClass("com.campus.campus_prism."+owner);
        Class<?>[] types=new Class<?>[args.length+1];
        types[0]=Context.class;
        Object[] values=new Object[types.length];
        values[0]=c;
        for(int i=0;i<args.length;i++){ types[i+1]=args[i].getClass(); values[i+1]=args[i]; }
        return cl.getMethod(method,types).invoke(cl.getField("INSTANCE").get(null),values);
    }
    JSONObject get(String key)throws Exception{return (JSONObject)call("Store","findItem",key);}
    void save(JSONObject j)throws Exception{call("Store","save",j);}
    void del(String key)throws Exception{call("Store","delete",key);}
    JSONArray trash()throws Exception{return (JSONArray)call("TrashStore","list");}
    int alarms(){return c.getSharedPreferences("armed94",0).getStringSet(id,java.util.Collections.<String>emptySet()).size();}
    File image(){return new File(c.getFilesDir(),"notice_images/img_safety94.jpg");}
    void seed()throws Exception{
        image().getParentFile().mkdirs();
        try(FileOutputStream f=new FileOutputStream(image())){ f.write(42); }
        long now=System.currentTimeMillis();
        JSONObject j=new JSONObject().put("id",id).put("name","实验报告").put("at",now+86400000L)
            .put("created",now).put("active",true).put("timed",true).put("timeKind","deadline")
            .put("tag","实验").put("tagColor",4280923890L).put("repeat","weekly").put("apiKey",secret)
            .put("remindLeads",new JSONArray().put(0).put(30))
            .put("subtasks",new JSONArray().put(new JSONObject().put("title","记录").put("done",true).put("token",secret)))
            .put("images",new JSONArray().put(image().getAbsolutePath()));
        save(j);
        check(get(id)!=null && alarms()==2,"seed alarms "+alarms());
    }
    void limits()throws Exception{
        String raw=(String)call("PrismBackup","exportJson");
        JSONArray items=new JSONObject(raw).getJSONArray("items");
        boolean linked=false;
        for(int i=0;i<items.length();i++){
            JSONObject j=items.getJSONObject(i);
            if("p94".equals(j.getString("id")))linked="c94".equals(j.getJSONArray("steps").getJSONObject(0).getString("id"));
        }
        check(linked,"steps lost");
        for(String broken:new String[]{raw+"garbage",new JSONObject(raw).put("version",999).toString()}){
            try{ call("Store","previewLegacyImport",broken);throw new AssertionError("bad envelope accepted"); }
            catch(InvocationTargetException e){check(e.getCause() instanceof IllegalArgumentException,"error type");}
        }
        JSONObject j=get(id);
        save(j.put("note",new String(new char[8100]).replace((char)0,'x')));
        try{call("PrismBackup","exportJson");throw new AssertionError("silent truncation");}
        catch(InvocationTargetException e){check(e.getCause() instanceof IllegalArgumentException,"oversize type");}
        save(j.put("note","正常长度"));
        call("PrismBackup","exportJson");
    }
    void expiry()throws Exception{
        SQLiteDatabase db=(SQLiteDatabase)call("Store","db");
        try(FileOutputStream f=new FileOutputStream(image())){ f.write(42); }
        long now=System.currentTimeMillis();
        for(String key:new String[]{"old","recent"}){
            save(new JSONObject().put("id",key).put("name",key).put("at",now+86400000L).put("active",true)
                .put("images",new JSONArray().put(image().getAbsolutePath())));
            del(key);
        }
        db.execSQL("UPDATE trash SET deleted_at=? WHERE id='old'",new Object[]{now-30L*86400000L});
        db.execSQL("UPDATE trash SET deleted_at=? WHERE id='recent'",new Object[]{now-29L*86400000L});
        JSONArray remaining=trash();
        check(remaining.length()==1 && remaining.getJSONObject(0).getString("id").equals("recent"),"expiry cutoff");
        check(image().exists(),"shared image lost");
        call("TrashStore","clear");
        check(!image().exists(),"unreferenced image left");
    }
    void rollback()throws Exception{
        SQLiteDatabase db=(SQLiteDatabase)call("Store","db");
        JSONArray pair=new JSONArray();
        for(int i=1;i<=2;i++){
            JSONObject row=new JSONObject().put("id","rollback94"+i).put("name","回滚样本"+i)
                .put("at",System.currentTimeMillis()+86400000L).put("active",true);
            save(row);
            pair.put(row);
        }
        String raw=(String)call("PrismBackup","exportJson");
        for(int i=1;i<=2;i++){ del("rollback94"+i);call("TrashStore","purge","rollback94"+i); }
        // Abort whichever of the two inserts comes second so the test is independent of ordering.
        db.execSQL("CREATE TRIGGER abort_second94 BEFORE INSERT ON items WHEN NEW.id LIKE 'rollback94%' AND EXISTS(SELECT 1 FROM items WHERE id LIKE 'rollback94%') BEGIN SELECT RAISE(ABORT,'synthetic rollback'); END");
        try {
            try{call("Store","commitLegacyImport",raw);throw new AssertionError("missing write error");}
            catch(InvocationTargetException expected){}
            check(get("rollback941")==null && get("rollback942")==null,"non-atomic restore");
        } finally {db.execSQL("DROP TRIGGER abort_second94");}
        call("Store","commitLegacyImport",raw);
        check(get("rollback941")!=null && get("rollback942")!=null,"restore retry failed");
        String legacy=new JSONObject().put("todos",new JSONArray().put(new JSONObject().put("title","旧版线代练习").put("at",1893456000000L))).toString();
        check(((JSONObject)call("Store","previewLegacyImport",legacy)).getInt("imported")==1,"legacy preview");
        call("Store","commitLegacyImport",legacy);
        check(((JSONObject)call("Store","previewLegacyImport",legacy)).getInt("imported")==0,"legacy duplicate");
    }
    void linked()throws Exception{
        JSONObject parent=new JSONObject().put("id","p94").put("name","通知").put("inbox",true)
            .put("linked",true).put("at",System.currentTimeMillis()).put("category","通知")
            .put("steps",new JSONArray().put(new JSONObject().put("id","c94").put("name","关联子项").put("at",System.currentTimeMillis()+86400000L).put("parent","p94")));
        save(parent);
        JSONObject child=new JSONObject().put("id","c94").put("name","关联子项").put("parent","p94")
            .put("at",System.currentTimeMillis()+86400000L).put("active",true).put("repeat","daily");
        save(child);
        del("c94");
        check(!get("p94").optBoolean("linked"),"stale parent");
        call("TrashStore","restore","c94");
        check(get("p94").optBoolean("linked") && !get("p94").optBoolean("partial"),"parent not relinked");
        save(get("c94").put("done",true));
        String next=get("c94").getString("nextOccurrence");
        del(next);
        try {save(get("c94").put("done",false));} catch(InvocationTargetException expected){}
        check(get("c94").getBoolean("done"),"recurrence undo bypass");
        call("TrashStore","restore",next);
        save(get("c94").put("done",false));
        check(get(next)==null && !get("c94").getBoolean("done"),"undo after restore");
    }
    void verify()throws Exception{
        check(get(id)!=null && alarms()==2 && image().exists(),"upgrade lost task, alarms or image");
        String raw=(String)call("PrismBackup","exportJson");
        check(!raw.contains(secret) && !raw.contains("img_safety94") && !raw.contains("apiKey"),"secret or image path exported");
        check(new JSONObject(raw).getJSONArray("items").length()==1,"wrong count");
        del(id);
        check(get(id)==null && trash().length()==1 && alarms()==0 && image().exists(),"soft delete");
        check(!((String)call("PrismBackup","exportJson")).contains(id),"trash exported");
        check(((JSONObject)call("Store","previewLegacyImport",raw)).getInt("imported")==0,"trash ID collision");
        call("Store","commitLegacyImport",raw);
        check(get(id)==null,"backup revived trash");
        call("TrashStore","restore",id);
        check(trash().length()==0 && alarms()==2 && get(id).getJSONArray("images").length()==1,"restore");
        del(id);
        call("TrashStore","purge",id);
        check(!image().exists() && trash().length()==0,"purge image");
        JSONObject plan=(JSONObject)call("Store","previewLegacyImport",raw);
        check(plan.getInt("imported")==1 && get(id)==null,"preview mutated data");
        JSONObject broken=new JSONObject(raw);
        broken.getJSONArray("items").put(new JSONObject().put("id","bad").put("name","bad").put("at","oops"));
        try {call("Store","commitLegacyImport",broken.toString());} catch(InvocationTargetException expected){}
        check(get(id)==null && get("bad")==null,"partial invalid import");
        call("Store","commitLegacyImport",raw);
        JSONObject j=get(id);
        check(j.getString("repeat").equals("weekly") && j.getLong("tagColor")==4280923890L &&
            j.getJSONArray("subtasks").getJSONObject(0).getBoolean("done") && alarms()==2,"lossy round trip");
        save(j.put("name","用户已修改"));
        call("Store","commitLegacyImport",raw);
        check(get(id).getString("name").equals("用户已修改"),"overwrote local edits");
        del(id);
        save(new JSONObject(j.toString()).put("name","新同名记录"));
        try { call("TrashStore","restore",id); } catch(InvocationTargetException expected){}
        check(get(id).getString("name").equals("新同名记录") && trash().length()==1,"restore overwrote current");
        call("TrashStore","clear");
        check(trash().length()==0 && get(id)!=null && alarms()==2,"clear damaged active item");
    }
    public void onStart(){
        Bundle out=new Bundle();
        try{
            c=getTargetContext();
            if(stage.equals("seed"))seed(); else if(stage.equals("verify"))verify(); else if(stage.equals("linked"))linked(); else if(stage.equals("rollback"))rollback(); else if(stage.equals("expiry"))expiry(); else if(stage.equals("limits"))limits(); else throw new AssertionError(stage);
            out.putString("status","PASS "+stage);
            finish(Activity.RESULT_OK,out);
        }catch(Throwable e){
            out.putString("error",android.util.Log.getStackTraceString(e));
            finish(Activity.RESULT_CANCELED,out);
        }
    }
}
