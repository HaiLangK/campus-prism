package com.campus.previewtest;

import android.app.*;
import android.content.*;
import android.os.*;
import android.service.notification.StatusBarNotification;
import java.lang.reflect.Method;
import java.util.*;
import org.json.*;

public class InboxTest extends Instrumentation {
    String stage;
    Context c;
    Object store, scheduler;
    Method save, find, sync, fire;
    public void onCreate(Bundle args){super.onCreate(args);stage=args.getString("stage","seed");start();}
    void check(boolean ok,String name){if(!ok)throw new AssertionError(name);}
    Object instance(String name)throws Exception{
        return c.getClassLoader().loadClass("com.campus.campus_prism."+name).getField("INSTANCE").get(null);
    }
    JSONObject task(String id,long at)throws Exception{
        JSONObject item=new JSONObject().put("id",id).put("name","合成测试 "+id).put("at",at)
          .put("timed",true).put("active",true).put("remindMinutes",0).put("created",System.currentTimeMillis());
        save.invoke(store,c,item);
        return item;
    }
    JSONObject get(String id)throws Exception{return (JSONObject)find.invoke(store,c,id);}
    String key(JSONObject j)throws Exception{return j.getString("id")+"@"+(j.getLong("at")/60000);}
    void post(JSONObject j)throws Exception{fire.invoke(scheduler,c,j.getString("id"),key(j));}
    Notification note(String id)throws Exception {
        for(StatusBarNotification n:c.getSystemService(NotificationManager.class).getActiveNotifications())
            if(id.equals(n.getTag()))return n.getNotification();
        return null;
    }
    PendingIntent action(String id,String text)throws Exception{
        Notification n=note(id);
        check(n!=null,"notification missing "+id);
        for(Notification.Action a:n.actions)if(a.title.toString().contains(text))return a.actionIntent;
        throw new AssertionError("no action "+text);
    }
    void waitForWorker()throws Exception{SystemClock.sleep(950);}
    public void onStart(){
        Bundle out=new Bundle();
        try {
            c=getTargetContext();
            store=instance("Store"); scheduler=instance("ReminderScheduler");
            find=store.getClass().getMethod("findItem",Context.class,String.class);
            save=store.getClass().getMethod("save",Context.class,JSONObject.class);
            fire=scheduler.getClass().getMethod("fireIfStillValid",Context.class,String.class,String.class);
            sync=scheduler.getClass().getMethod("syncAll",Context.class,boolean.class);
            long now=System.currentTimeMillis();
            if(stage.equals("seed")){
                task("before94",now+3600000);
            }else if(stage.equals("upgrade")){
                check(get("before94").getString("name").endsWith("before94"),"lost old task");
                sync.invoke(scheduler,c,true);
            }else if(stage.equals("recover")){
                JSONObject recent=task("miss94",now-15000);
                JSONObject old=task("expired94",now-1000000);
                task("never94",now-30000);
                SharedPreferences ledger=c.getSharedPreferences("armed94",0);
                for(JSONObject j:new JSONObject[]{recent,old})
                    ledger.edit().putStringSet(j.getString("id"),Collections.singleton(j.getString("at"))).commit();
                sync.invoke(scheduler,c,true);waitForWorker();
                check(note("miss94")!=null && note("expired94")==null && note("never94")==null,"catch-up bounds");
                c.getSystemService(NotificationManager.class).cancelAll();
                sync.invoke(scheduler,c,true);waitForWorker();
                check(note("miss94")==null,"replay");
            }else if(stage.equals("lastOnly")){
                long at=now+480000;
                JSONObject j=task("lastOnly94",at).put("remindLeads",new JSONArray().put(0).put(10).put(15));
                save.invoke(store,c,j);
                Set<String> times=new HashSet<>(Arrays.asList(""+(at-600000),""+(at-900000)));
                c.getSharedPreferences("armed94",0).edit().putStringSet("lastOnly94",times).commit();
                sync.invoke(scheduler,c,true);waitForWorker();
                Notification n=note("lastOnly94");
                check(n!=null && n.extras.getCharSequence(Notification.EXTRA_TEXT).toString().contains("补发提醒"),"late label");
                Set<?> fired=(Set<?>)store.getClass().getMethod("loadFiredReminderKeys",Context.class).invoke(store,c);
                check(fired.contains("lastOnly94@"+((at-600000)/60000)) &&
                    !fired.contains("lastOnly94@"+((at-900000)/60000)),"superseded lead");
                check(c.getSharedPreferences("scheduled94",0).getAll().containsValue(at),"lost future lead");
                save.invoke(store,c,j.put("done",true));waitForWorker();
                check(note("lastOnly94")==null,"not cancelled");
            }else if(stage.equals("actions")){
                JSONObject done=task("done94",now-2000);
                post(done);waitForWorker();
                PendingIntent complete=action("done94","完成");
                complete.send();waitForWorker();
                check(get("done94").optBoolean("done") && note("done94")==null,"completion");
                JSONObject changed=task("changed94",now-2000);
                post(changed);waitForWorker();
                PendingIntent prior=action("changed94","完成");
                changed.put("at",now+3600000);save.invoke(store,c,changed);
                waitForWorker();
                check(note("changed94")==null,"stale notification still visible");
                try{prior.send();}catch(PendingIntent.CanceledException ignored){}
                waitForWorker();
                check(!get("changed94").optBoolean("done"),"stale completion");
                JSONObject snooze=task("later94",now-3000);
                post(snooze);waitForWorker();
                action("later94","10").send();waitForWorker();
                check(get("later94").getLong("at")==now-3000 && !get("later94").optBoolean("done") && note("later94")==null,"snooze changed due");
                sync.invoke(scheduler,c,true);
            }else if(stage.equals("cancel")){
                save.invoke(store,c,get("later94").put("done",true));
            }else if(stage.equals("many")){
                android.database.sqlite.SQLiteDatabase db=(android.database.sqlite.SQLiteDatabase)
                    store.getClass().getMethod("db",Context.class).invoke(store,c);
                long first=now+90000;
                db.beginTransaction();
                try{
                    for(int i=599;i>=0;i--){
                        String id="window94/"+i;
                        JSONObject j=new JSONObject().put("id",id).put("name","窗口测试 "+i)
                            .put("active",true).put("timed",true).put("remindMinutes",0).put("at",first+i*1000L);
                        db.execSQL("INSERT OR REPLACE INTO items VALUES(?,?)",new Object[]{id,j.toString()});
                    }
                    db.setTransactionSuccessful();
                }finally{db.endTransaction();}
                long start=SystemClock.elapsedRealtime();
                sync.invoke(scheduler,c,true);
                out.putLong("syncMs",SystemClock.elapsedRealtime()-start);
                SharedPreferences active=c.getSharedPreferences("scheduled94",0);
                check(active.getAll().size()==128,"active slots "+active.getAll().size());
                check(active.getAll().containsValue(first) && active.getAll().containsValue(first+127000)
                    && !active.getAll().containsValue(first+128000),"chronology");
                save.invoke(store,c,get("window94/0").put("done",true));
                check(active.getAll().size()==128 && !active.getAll().containsValue(first)
                    && active.getAll().containsValue(first+128000),"refill on done");
                task("urgent94",first-60000L);
                check(active.getAll().size()==128 && active.getAll().containsValue(first-60000L)
                    && !active.getAll().containsValue(first+128000),"urgent admission");
                out.putLong("urgentDue",first-60000L);
            }else if(stage.equals("races")){
                JSONObject a=task("Aa",now+120000);
                JSONObject b=task("BB",now+120000);
                SharedPreferences registered=c.getSharedPreferences("scheduled94",0);
                String firstKey=null,secondKey=null;
                for(String s: registered.getAll().keySet()){
                    if(s.endsWith("/Aa"))firstKey=s.split("/")[0];
                    if(s.endsWith("/BB"))secondKey=s.split("/")[0];
                }
                check(firstKey!=null && firstKey.equals(secondKey),"fixture hash collision");
                save.invoke(store,c,a.put("done",true));
                check(registered.contains(secondKey+"/BB") && !registered.contains(firstKey+"/Aa"),"collision lost");
                long due=b.getLong("at");
                Method onAlarm=scheduler.getClass().getMethod("onAlarm",Context.class,Intent.class,String.class,String.class);
                Intent alarm=new Intent().putExtra("scheduled_at",due);
                String oldKey=key(b);
                onAlarm.invoke(scheduler,c,alarm,"BB",oldKey);
                check(note("BB")==null && registered.contains(secondKey+"/BB"),"early delivery");
                save.invoke(store,c,b.put("at",due+120000));
                onAlarm.invoke(scheduler,c,alarm,"BB",oldKey);
                check(note("BB")==null && registered.getLong(secondKey+"/BB",0)==due+120000,"stale alarm");
                store.getClass().getMethod("delete",Context.class,String.class).invoke(store,c,"BB");
                check(!registered.contains(secondKey+"/BB"),"deleted alarm");
            }else if(stage.equals("repeat")){
                JSONObject repeat=task("repeat94",now-2500).put("repeat","daily");
                save.invoke(store,c,repeat);post(repeat);waitForWorker();
                PendingIntent done=action("repeat94","完成");
                done.send();waitForWorker();
                String child=get("repeat94").getString("nextOccurrence");
                check(!get(child).getBoolean("done") && get(child).getLong("at")>now,"next occurrence");
                try{done.send();}catch(PendingIntent.CanceledException ignored){}
                waitForWorker();
                check(child.equals(get("repeat94").getString("nextOccurrence")),"duplicate child");
                boolean scheduled=false;
                for(String k:c.getSharedPreferences("scheduled94",0).getAll().keySet())
                    if(k.endsWith("/"+child))scheduled=true;
                check(scheduled,"child not scheduled");
            }else if(stage.equals("coalesce")){
                long at=now+599000;
                JSONObject j=task("merge94",at).put("remindLeads",new JSONArray().put(0).put(10));
                save.invoke(store,c,j);
                fire.invoke(scheduler,c,"merge94","merge94@"+((at-600000)/60000));waitForWorker();
                action("merge94","10").send();waitForWorker();
                check(!c.getSharedPreferences("campus_reminder_snooze",0).contains("s:merge94"),"double schedule");
                check(c.getSharedPreferences("scheduled94",0).getAll().containsValue(at),"on-time removed");
                check(note("merge94")==null,"old notification");
                save.invoke(store,c,j.put("done",true));
            }else if(stage.equals("changedSnooze")){
                JSONObject j=task("changedSnooze94",now-1500);
                post(j);waitForWorker();
                PendingIntent later=action("changedSnooze94","10");
                later.send();waitForWorker();
                SharedPreferences p=c.getSharedPreferences("campus_reminder_snooze",0);
                String s=p.getString("s:changedSnooze94",null);
                check(s!=null,"no snooze");
                later.send();waitForWorker();
                check(s.equals(p.getString("s:changedSnooze94",null)),"repeated snooze");
                save.invoke(store,c,j.put("at",now+3600000));
                check(!p.contains("s:changedSnooze94"),"snooze survived reschedule");
            }else if(stage.equals("blocked")){
                JSONObject j=get("actual94");
                check(!c.getSystemService(NotificationManager.class).areNotificationsEnabled(),"permission still enabled");
                check(note("actual94")==null,"delivered despite blocked notifications");
                Set<?> fired=(Set<?>)store.getClass().getMethod("loadFiredReminderKeys",Context.class).invoke(store,c);
                check(!fired.contains(key(j)),"blocked consumed key");
                check(c.getSharedPreferences("armed94",0).getStringSet("actual94",Collections.emptySet())
                    .contains(j.getString("at")),"no fallback ledger");
            }else if(stage.equals("reallowed")){
                JSONObject j=get("actual94");
                check(c.getSystemService(NotificationManager.class).areNotificationsEnabled(),"still blocked");
                Object health=instance("ReminderHealth");
                check((Boolean)health.getClass().getMethod("needsRefresh",Context.class).invoke(health,c),"stale diagnostics");
                sync.invoke(scheduler,c,true);waitForWorker();
                check(note("actual94")!=null,"recovery after grant");
                c.getSystemService(NotificationManager.class).cancelAll();
                sync.invoke(scheduler,c,true);waitForWorker();
                check(note("actual94")==null,"duplicate after grant");
            }else if(stage.equals("checkWindow")){
                SharedPreferences active=c.getSharedPreferences("scheduled94",0);
                out.putString("urgentLedger",String.valueOf(c.getSharedPreferences("armed94",0).getAll().get("urgent94")));
                out.putBoolean("registered",active.getAll().containsValue(get("urgent94").getLong("at")));
                out.putBoolean("registered129",active.getAll().containsValue(get("window94/128").getLong("at")));
                out.putBoolean("enabled",c.getSystemService(NotificationManager.class).areNotificationsEnabled());
                out.putInt("count",active.getAll().size());
                android.database.sqlite.SQLiteDatabase db=(android.database.sqlite.SQLiteDatabase)
                    store.getClass().getMethod("db",Context.class).invoke(store,c);
                db.delete("items","id LIKE 'window94/%'",null);
                sync.invoke(scheduler,c,true);waitForWorker();
                out.putBoolean("posted",note("urgent94")!=null);
            }else if(stage.equals("refill")){
                SharedPreferences active=c.getSharedPreferences("scheduled94",0);
                check(note("urgent94")!=null,"urgent did not fire");
                check(active.getAll().size()==128 && active.getAll().containsValue(get("window94/128").getLong("at")),"automatic refill");
                out.putLong("delay",note("urgent94").when-get("urgent94").getLong("at"));
                android.database.sqlite.SQLiteDatabase db=(android.database.sqlite.SQLiteDatabase)
                    store.getClass().getMethod("db",Context.class).invoke(store,c);
                db.delete("items","id LIKE 'window94/%'",null);
                sync.invoke(scheduler,c,true);
                for(String key:active.getAll().keySet())check(!key.contains("/window94/"),"stale slot");
            }else if(stage.equals("natural")){
                task("actual94",now+15000);
                JSONObject no=task("no94",now+15000);
                save.invoke(store,c,no.put("done",true));
                out.putLong("due",now+15000);
            }else if(stage.equals("two")){
                long at=now+940000L;
                for(String id:new String[]{"multi94","cancel94"}){
                    JSONObject j=task(id,at).put("remindLeads",new JSONArray().put(10).put(15));
                    save.invoke(store,c,j);
                    if(id.startsWith("cancel"))save.invoke(store,c,j.put("done",true));
                }
                out.putLong("due15",at-900000L);
                out.putLong("due10",at-600000L);
            }else if(stage.equals("both") || stage.equals("first")){
                long at=get("multi94").getLong("at");
                try(android.database.sqlite.SQLiteDatabase db=android.database.sqlite.SQLiteDatabase.openDatabase(
                        c.getDatabasePath("campus.db").getPath(),null,android.database.sqlite.SQLiteDatabase.OPEN_READONLY);
                    android.database.Cursor rows=db.rawQuery("SELECT task_id,fired_at FROM reminder_fired WHERE task_id IN ('multi94','cancel94') ORDER BY fired_at",null)){
                    int count=stage.equals("first")?1:2;
                    check(rows.getCount()==count,"count "+rows.getCount());
                    for(int i=0;i<count;i++){
                        check(rows.moveToNext() && rows.getString(0).equals("multi94"),"cancel delivered");
                        int lead=i==0?15:10;
                        long delay=rows.getLong(1)-(at-lead*60000L);
                        check(delay>=0,"early "+lead);
                        out.putLong("delayMs"+lead,delay);
                    }
                }
            }else if(stage.equals("snoozed")){
                check(!c.getSharedPreferences("campus_reminder_snooze",0).contains("s:actual94"),"snooze not consumed");
                Notification n=note("actual94");
                check(n!=null && n.extras.getCharSequence(Notification.EXTRA_TEXT).toString().contains("延后提醒"),"missing snooze");
                out.putLong("snoozeWhen",n.when);
                out.putLong("dueUnchanged",get("actual94").getLong("at"));
                check(!get("actual94").optBoolean("done"),"should not complete");
                check(n.actions.length==2,"snooze actions");
            }else if(stage.equals("result")){
                check(note("actual94")!=null && note("no94")==null,"alarm/cancel");
                check(note("actual94").when>=get("actual94").getLong("at"),"alarm fired early");
                out.putLong("delay",note("actual94").when-get("actual94").getLong("at"));
            }else throw new AssertionError(stage);
            out.putString("result","PASS "+stage);
            finish(-1,out);
        }catch(Throwable e){out.putString("error",android.util.Log.getStackTraceString(e));finish(0,out);}
    }
}
