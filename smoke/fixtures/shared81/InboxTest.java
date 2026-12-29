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
      if(((String)token.invoke(obj,c)).isEmpty())throw new AssertionError("default");
      p.edit().putString("endpoint","https://example.org").commit();
      if(!((String)token.invoke(obj,c)).isEmpty())throw new AssertionError("endpoint");
      p.edit().remove("endpoint").putString("model","other").commit();
      if(!((String)token.invoke(obj,c)).isEmpty())throw new AssertionError("model");
      p.edit().remove("model").putString("protectedKey","").commit();
      if(!((String)token.invoke(obj,c)).isEmpty())throw new AssertionError("disabled");
      p.edit().putString("protectedKey",(String)cls.getMethod("seal",String.class).invoke(obj,"synthetic")).commit();
      if(!((String)token.invoke(obj,c)).isEmpty()||!"synthetic".equals(cls.getMethod("read",Context.class).invoke(obj,c)))throw new AssertionError("custom");
      cls.getMethod("useShared",Context.class).invoke(obj,c);
      if(((String)token.invoke(obj,c)).isEmpty())throw new AssertionError("restore");
      out.putString("result","PASS default, endpoint, model, disabled, custom, restore");
      finish(-1,out);
    }catch(Throwable t){out.putString("failure",t.getClass().getName());finish(0,out);}
  }
}
