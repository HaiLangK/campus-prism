package com.campus.previewtest;
import android.app.*;
import android.os.*;
import android.content.*;
import android.graphics.*;
import android.net.Uri;
import org.json.*;
import java.lang.reflect.*;
import java.io.*;
public class InboxTest extends Instrumentation {
 Context c;
 Object store,plan;
 Method parse,save,find,apply;
 String group="模拟实践通知群";
 public void onCreate(Bundle b){super.onCreate(b);start();}
 void check(boolean condition,String label){if(!condition)throw new AssertionError(label);}
 JSONObject put(String text)throws Exception{
  JSONObject j=(JSONObject)parse.invoke(store,text);
  j.put("inbox",true).put("group",group).put("active",false);
  save.invoke(store,c,j);
  return j;
 }
 JSONObject load(String id)throws Exception{return (JSONObject)find.invoke(store,c,id);}
 JSONObject req(JSONObject j,String op)throws Exception{
   return new JSONObject().put("op",op).put("id",j.getString("id")).put("rev",j.optString("threadRev"));
 }
 JSONObject change(String id,String text,String type)throws Exception{
   JSONObject j=put(text),t=load(id);
   check(j.getJSONObject("proposal").getString("type").equals(type),"change "+type);
   JSONObject request=req(j,"apply").put("target",id).put("oldAt",t.getLong("at")).put("oldPlace",t.optString("place"));
   apply.invoke(plan,c,request);
   try{apply.invoke(plan,c,request);throw new AssertionError("replay");}catch(InvocationTargetException ok){check(ok.getCause() instanceof IllegalArgumentException,"stale");}
   return load(id);
 }
 public void onStart(){
  Bundle out=new Bundle();
  try{
    c=getTargetContext();
    Class<?> st=c.getClassLoader().loadClass("com.campus.campus_prism.Store");
    store=st.getField("INSTANCE").get(null);
    parse=st.getMethod("parse",String.class);
    save=st.getMethod("save",Context.class,JSONObject.class);
    find=st.getMethod("findItem",Context.class,String.class);
    Class<?> pl=c.getClassLoader().loadClass("com.campus.campus_prism.NoticePlan");
    plan=pl.getField("INSTANCE").get(null);
    apply=pl.getMethod("apply",Context.class,JSONObject.class);
    JSONObject state=(JSONObject)st.getMethod("stateJson",Context.class,boolean.class).invoke(store,c,true);
    check(state.optString("wall").equals("custom") && Math.abs(state.optDouble("wallZoom")-2.78)<0.04,"saved crop after upgrade");
    check(state.optBoolean("preset") && state.optString("model").equals("glm-4.7-flash") &&
       state.optString("endpoint").equals("https://open.bigmodel.cn/api/paas/v4"),"preset");
    Class<?> pc=c.getClassLoader().loadClass("com.campus.campus_prism.Personal");
    Object personal=pc.getField("INSTANCE").get(null);
    try{pc.getMethod("activate",Context.class,String.class).invoke(personal,c,"invalid");throw new AssertionError("wrong code");}
    catch(InvocationTargetException ok){check(ok.getCause() instanceof IllegalArgumentException,"bad code");}
    SharedPreferences prefs=c.getSharedPreferences("campus",0);
    prefs.edit().putString("apiKey","synthetic-test").commit();
    check(pc.getMethod("read",Context.class).invoke(personal,c).equals("synthetic-test") &&
       pc.getMethod("read",Context.class).invoke(personal,c).equals("synthetic-test") && !prefs.contains("apiKey"),"keystore");
    prefs.edit().remove("protectedKey").commit();
    Bitmap bmp=Bitmap.createBitmap(2600,1200,Bitmap.Config.ARGB_8888);
    for(int x=0;x<2600;x+=10)for(int y=0;y<1200;y+=10){
      Paint paint=new Paint();paint.setColor(Color.rgb(140+x/30,220-y/12,245));new Canvas(bmp).drawRect(x,y,x+10,y+10,paint);
    }
    File f=new File(c.getCacheDir(),"synthetic.png");
    try(FileOutputStream stream=new FileOutputStream(f)){bmp.compress(Bitmap.CompressFormat.PNG,90,stream);}
    Method stage=pc.getMethod("stageBackground",Context.class,Uri.class);
    String path=(String)stage.invoke(personal,c,Uri.fromFile(f));
    pc.getMethod("applyWall",Context.class,String.class,double.class,double.class,double.class).invoke(personal,c,path,.3,.8,2.0);
    String staged=(String)stage.invoke(personal,c,Uri.fromFile(f));
    pc.getMethod("discard",Context.class,String.class).invoke(personal,c,staged);
    check(!new File(staged).exists()&&prefs.getString("wallPath","").equals(path)&&prefs.getFloat("wallZoom",0f)==2f,"cancel preserves crop");
    check(BitmapFactory.decodeFile(prefs.getString("wallPath","")).getWidth()==1300,"downsample");
    prefs.edit().putString("wall","none").commit();
    out.putString("personal","PASS crop after upgrade, apply and discard, GLM defaults, invalid code rejected, mock key migration, image 2600 to 1300");
    check(put("自愿报名参加明天的讲座").getString("category").equals("自愿报名"),"optional");
    check(put("答辩结果已出").optBoolean("quiet"),"result");
    String sample="请于12月28日前完成报名，12月30日前提交实践策划书，1月3日下午参加线下答辩。";
    JSONObject j=put(sample);
    JSONArray steps=j.getJSONArray("steps");
    check(steps.length()==3 && steps.getJSONObject(2).getLong("at")>steps.getJSONObject(1).getLong("at"),"year crossover");
    String first=steps.getJSONObject(0).getString("id"),second=steps.getJSONObject(1).getString("id"),third=steps.getJSONObject(2).getString("id");
    JSONObject add=req(j,"add").put("ids",new JSONArray().put(first));
    apply.invoke(plan,c,add);
    check(load(first).optBoolean("active") && load(second)==null,"partial");
    JSONObject retry=req(load(j.getString("id")),"add").put("ids",new JSONArray().put(second).put(first));
    try{apply.invoke(plan,c,retry);throw new AssertionError("duplicate");}catch(InvocationTargetException ok){check(load(second)==null,"atomic rollback");}
    apply.invoke(plan,c,req(load(j.getString("id")),"add").put("ids",new JSONArray().put(second).put(third)));
    JSONObject one=load(first);save.invoke(store,c,one.put("done",true));
    check(!load(second).optBoolean("done") && !load(third).optBoolean("done"),"independent");
    out.putString("multi","PASS 3 tasks, cross year, partial and all, duplicate transaction rollback, independent completion");
    long original=load(second).getLong("at");
    check(change(second,"原定12月30日的材料提交截止时间延期至1月2日","时间").getLong("at")>original,"postpone");
    check(change(second,"提交材料提前至12月31日","时间").getLong("at")>original,"earlier");
    check(change(second,"材料提交地点改为九龙湖报告厅","地点").getString("place").equals("九龙湖报告厅"),"place");
    check(change(second,"材料要求变更为提交电子版","材料").getString("note").contains("电子版"),"material");
    JSONObject cancelled=change(second,"取消原定提交安排","取消");
    check(cancelled.getBoolean("done") && cancelled.getJSONArray("changes").length()==5,"cancel and history");
    out.putString("changes","PASS postpone, earlier, place, materials, cancel, history, replay blocked");
    put("【实践答辩】活动地点改为大礼堂");
    put("【学院公示】立项答辩结果已出");
    put("请于12月28日前完成报名，12月30日前提交展示材料，1月3日下午参加学院答辩。");
    finish(-1,out);
  }catch(Throwable e){out.putString("error",android.util.Log.getStackTraceString(e));finish(0,out);}
 }
}
