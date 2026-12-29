package com.campus.previewtest;
import android.app.*;
import android.os.*;
import android.view.*;
public class InboxTest extends Instrumentation {
 private long down;
 public void onCreate(Bundle args){super.onCreate(args); start();}
 private void touch(int action,int count,float gap)throws Exception {
   MotionEvent.PointerCoords[] coords=new MotionEvent.PointerCoords[count];
   MotionEvent.PointerProperties[] props=new MotionEvent.PointerProperties[count];
   for(int i=0;i<count;i++){
     coords[i]=new MotionEvent.PointerCoords();
     coords[i].x=270+(i==0?-gap:gap);coords[i].y=276;coords[i].pressure=1;coords[i].size=1;
     props[i]=new MotionEvent.PointerProperties();props[i].id=i;props[i].toolType=MotionEvent.TOOL_TYPE_FINGER;
   }
   MotionEvent m=MotionEvent.obtain(down,SystemClock.uptimeMillis(),action,count,props,coords,0,0,1,1,0,0,InputDevice.SOURCE_TOUCHSCREEN,0);
   if(!getUiAutomation().injectInputEvent(m,true))throw new AssertionError("emulator rejected gesture");
   m.recycle();Thread.sleep(24);
 }
 public void onStart(){
   Bundle out=new Bundle();
   try{
     getUiAutomation();down=SystemClock.uptimeMillis();touch(0,1,45);touch(261,2,45);
     for(int i=1;i<=20;i++)touch(2,2,45+i*4);
     touch(262,2,125);touch(1,1,125);
     out.putString("result","Pinch injected, check crop percentage in preview");finish(-1,out);
   }catch(Throwable e){out.putString("error",e.toString());finish(0,out);}
 }
}