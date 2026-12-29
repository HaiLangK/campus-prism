package com.campus.previewtest;
import android.app.*;
import android.os.*;
import android.content.*;
import org.json.*;
import java.time.*;
import java.lang.reflect.*;
import java.util.UUID;

public class InboxTest extends Instrumentation {
  Context c; Object store;Method save,find,bulk;
  public void onCreate(Bundle b){super.onCreate(b);start();}
  long stamp(int y,int m,int d){return LocalDateTime.of(y,m,d,14,25).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();}
  void check(boolean b,String message){if(!b)throw new AssertionError(message);}
  JSONObject read(String id)throws Exception{return (JSONObject)find.invoke(store,c,id);}
  void write(JSONObject j)throws Exception{save.invoke(store,c,j);}
  void act(String op,String id)throws Exception{bulk.invoke(store,c,new JSONObject().put("op",op).put("ids",new JSONArray().put(id)));}
  Method method(Class<?> cls,String name)throws Exception{
    for(Method m:cls.getDeclaredMethods())if(m.getName().startsWith(name)){m.setAccessible(true);return m;}
    throw new NoSuchMethodException(name);
  }
  public void onStart(){
    Bundle out=new Bundle();
    try {
      c=getTargetContext();
      ClassLoader cl=c.getClassLoader();
      String pkg="com.campus.campus_prism.";
      Class<?> cls=cl.loadClass(pkg+"Store");
      store=cls.getField("INSTANCE").get(null);
      save=cls.getMethod("save", Context.class, JSONObject.class);
      find=cls.getMethod("findItem", Context.class,String.class);
      bulk=cls.getMethod("bulk",Context.class,JSONObject.class);
      Class<?> recur=cl.loadClass(pkg+"Recurrence");
      Object rule=recur.getField("INSTANCE").get(null);
      Method next=recur.getMethod("nextMillis",JSONObject.class,long.class);
      String id=UUID.randomUUID().toString();
      JSONObject base=new JSONObject().put("id",id).put("at",stamp(2032,1,31)).put("timed",true).put("active",true)
        .put("repeat","monthly").put("done",false).put("name","合成月报").put("tag","实践").put("tagColor",12345)
        .put("remindLeads",new JSONArray("[10,60]")).put("timeKind","event").put("eventAt",stamp(2032,1,31))
        .put("endAt",stamp(2032,1,31)+3600000)
        .put("subtasks",new JSONArray().put(new JSONObject().put("title","初稿").put("done",true)));
      write(base);write(base.put("done",true));
      String second=read(id).getString("nextOccurrence");
      JSONObject feb=read(second);
      check(feb.getLong("at")==stamp(2032,2,29),"leap");
      check(feb.getLong("eventAt")==feb.getLong("at") && feb.getLong("endAt")==feb.getLong("at")+3600000,"time fields");
      check(feb.getInt("tagColor")==12345 && feb.getJSONArray("remindLeads").length()==2 &&
        !feb.getJSONArray("subtasks").getJSONObject(0).getBoolean("done"),"carry and reset");
      write(read(id));check(read(id).getString("nextOccurrence").equals(second),"duplicate");
      write(read(id).put("done",false));check(read(second)==null && !read(id).has("nextOccurrence"),"undo");
      act("complete",id);second=read(id).getString("nextOccurrence");act("restore",id);check(read(second)==null,"bulk undo");
      Class<?> wc=cl.loadClass(pkg+"PrismWidgets"); Object widget=wc.getField("INSTANCE").get(null);
      Method token=method(wc,"taskSnapshotToken"), click=method(wc,"completeTaskOnWorker");
      String snap=(String)token.invoke(widget,read(id));
      check((Boolean)click.invoke(widget,c,id,snap),"widget click");
      check(!(Boolean)click.invoke(widget,c,id,snap),"widget replay");
      second=read(id).getString("nextOccurrence");
      act("complete",second);String third=read(second).getString("nextOccurrence");
      check(read(third).getLong("at")==stamp(2032,3,31),"anchor after February");
      write(read(third).put("name","已修改"));
      try {act("restore",second);throw new AssertionError("stale restore");}
      catch(InvocationTargetException e){check(e.getCause() instanceof IllegalArgumentException,"reject undo");}
      check(read(second).getBoolean("done") && "已修改".equals(read(third).getString("name")),"rollback");
      long jan=stamp(2032,1,1);
      base.put("at",jan).put("repeat","weekly");
      check((Long)next.invoke(rule,base,stamp(2032,1,15))==stamp(2032,1,22),"skip elapsed weeks");
      base.put("repeat","daily");
      check((Long)next.invoke(rule,base,stamp(2032,1,7)-60000)==stamp(2032,1,7),"retain future today");
      base.put("repeat","custom").put("repeatDays",new JSONArray("[1,3]"));
      check((Long)next.invoke(rule,base,jan)==stamp(2032,1,5),"custom Monday");
      out.putString("result","PASS daily weekly custom monthly leap, anchor, history, subtask reset, reminder carry, bulk+widget, undo, replay and stale protection");finish(-1,out);
    } catch(Throwable e){out.putString("error",android.util.Log.getStackTraceString(e));finish(0,out);}
  }
}
