package com.campus.previewtest;
import android.app.*;
import android.os.*;
import android.content.*;
import android.database.sqlite.*;
public class InboxTest extends Instrumentation {
 public void onCreate(Bundle b){super.onCreate(b);start();}
 public void onStart(){
  Bundle out=new Bundle();
  try{
   Context c=getTargetContext();
   try(SQLiteDatabase db=SQLiteDatabase.openDatabase(c.getDatabasePath("campus.db").getPath(),null,SQLiteDatabase.OPEN_READONLY)){
    String[] queries={"SELECT count(*) FROM pending_queue","SELECT count(*) FROM items WHERE data LIKE '%恢复演练%'","SELECT count(*) FROM items WHERE id LIKE 'sample-%'","SELECT count(*) FROM items WHERE id='broken-test'","SELECT count(*) FROM reminder_fired WHERE task_id='alarm-0'","SELECT count(*) FROM reminder_fired WHERE task_id='alarm-1'"};
    for(int i=0;i<queries.length;i++)out.putLong("q"+i,db.compileStatement(queries[i]).simpleQueryForLong());
   }
   finish(-1,out);
  }catch(Throwable t){out.putString("error",t.toString());finish(0,out);}
 }
}
