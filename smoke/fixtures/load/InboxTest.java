package com.campus.previewtest;
import android.app.*;
import android.os.*;
import android.content.*;
import android.database.sqlite.*;
import org.json.*;
public class InboxTest extends Instrumentation {
 public void onCreate(Bundle b){super.onCreate(b);start();}
 public void onStart(){
  Bundle out=new Bundle();
  try{
   Context c=getTargetContext();long now=System.currentTimeMillis();
   String[] names={"交回实验室安全检查表","参加青年学者交流会","提交小组展示材料","图书馆志愿服务签到","高等数学期末答疑","创新创业竞赛报名"};
   try(SQLiteDatabase db=SQLiteDatabase.openDatabase(c.getDatabasePath("campus.db").getPath(),null,0)){
   db.beginTransaction();
   for(int i=0;i<1000;i++){
    String id="sample-"+i;
    JSONObject j=new JSONObject().put("id",id).put("name",names[i%6]+" · "+(i+1)).put("group","学院通知群").put("place","九龙湖校区 教三 302").put("raw","合成测试消息 "+i).put("tag",i%2==0?"课程考试":"学院讲座").put("created",now-i*5000).put("at",now+3600000+i*60000).put("active",true).put("inbox",true).put("timed",true).put("timeKind","event").put("remindMinutes",-1);
    db.execSQL("INSERT OR REPLACE INTO items VALUES(?,?)",new Object[]{id,j.toString()});
   }
   db.setTransactionSuccessful();db.endTransaction();}
   out.putString("result","1000 synthetic");finish(-1,out);
  }catch(Throwable t){out.putString("error",t.toString());finish(0,out);}
 }
}
