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
   Context c=getTargetContext();
   long now=System.currentTimeMillis();
   String group="回收恢复"+now;
   c.getSharedPreferences("campus",0).edit().putString("target",group).putBoolean("auto",true).commit();
   try(SQLiteDatabase db=SQLiteDatabase.openDatabase(c.getDatabasePath("campus.db").getPath(),null,0)){
    JSONObject item=new JSONObject().put("groupName",group).put("senderName","教务老师").put("textSnippets",new JSONArray().put("【恢复演练】今天上午10点提交报告")).put("firstTimestamp",now-12000).put("lastTimestamp",now-12000);
    db.execSQL("INSERT INTO pending_queue VALUES(?,?,?,?,?,?,?)",new Object[]{group,group,"教务老师",item.toString(),now-12000,now-12000,now-5000});
    db.execSQL("INSERT OR REPLACE INTO items VALUES('broken-test','{')");
   }
   out.putString("result",group);finish(-1,out);
  }catch(Throwable t){out.putString("error",t.toString());finish(0,out);}
 }
}
