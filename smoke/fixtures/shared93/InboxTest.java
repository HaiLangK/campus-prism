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
      if(c.getPackageManager().getPackageInfo(c.getPackageName(),0).versionCode==14){
        if(((String)token.invoke(obj,c)).isEmpty())throw new AssertionError("default");
        p.edit().putString("endpoint","https://example.org").putString("model","synthetic-model")
          .putString("protectedKey",(String)cls.getMethod("seal",String.class).invoke(obj,"synthetic")).commit();
        out.putString("result","PASS seed 092");
      }else{
        for(int i=0;i<2;i++){
          if(!((String)token.invoke(obj,c)).isEmpty()||!"synthetic".equals(cls.getMethod("read",Context.class).invoke(obj,c))
              ||!"https://example.org".equals(p.getString("endpoint",""))||!"synthetic-model".equals(p.getString("model","")))throw new AssertionError("custom");
          cls.getMethod("useShared",Context.class).invoke(obj,c);
          if(((String)token.invoke(obj,c)).isEmpty()||p.contains("protectedKey")||!p.contains("savedCustomProtectedKey"))throw new AssertionError("shared");
          if(i==1)p.edit().putString("protectedKey","").commit();
          cls.getMethod("restoreCustom",Context.class).invoke(obj,c);
        }
        if(!"synthetic".equals(cls.getMethod("read",Context.class).invoke(obj,c))||p.contains("savedCustomProtectedKey"))throw new AssertionError("restore");
        out.putString("result","PASS upgrade, switch, disable, restore");
      }
      finish(-1,out);
    }catch(Throwable t){out.putString("failure",t.getClass().getName());finish(0,out);}
  }
}
