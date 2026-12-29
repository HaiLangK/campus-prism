package com.campus.previewtest;
import android.app.Instrumentation;
import android.os.Bundle;
import android.content.*;
public class InboxTest extends Instrumentation {
  public void onCreate(Bundle b){super.onCreate(b); start();}
  public void onStart(){
    Bundle out=new Bundle();
    Context c=getTargetContext();
    SharedPreferences p=c.getSharedPreferences("campus",0);
    try{
      Class<?> cls=Class.forName("com.campus.campus_prism.Personal",true,c.getClassLoader());
      Object obj=cls.getField("INSTANCE").get(null);
      java.lang.reflect.Method token=cls.getMethod("sharedToken",Context.class);
      Class<?> usage=Class.forName("com.campus.campus_prism.ManualUsage",true,c.getClassLoader());
      Object meter=usage.getField("INSTANCE").get(null);
      java.lang.reflect.Method reserve=usage.getMethod("reserve",Context.class);
      p.edit().putString("manualDay","2000-01-01").putInt("manualCount",100).putInt("manualLimit",2).commit();
      for(int i=1;i<=3;i++) {
        org.json.JSONObject r=(org.json.JSONObject)reserve.invoke(meter,c);
        if (r.getBoolean("allowed")!=(i<=2) || r.getInt("count")!=Math.min(i,2)) throw new AssertionError("limit");
      }
      p.edit().remove("manualLimit").remove("manualCount").remove("manualDay").commit();
      out.putString("result","PASS previous day reset, 2 reservations, third rejected");
      finish(-1,out);
    }catch(Throwable t){out.putString("failure",t.getClass().getName());finish(0,out);}
  }
}
