package com.campus.previewtest;

import android.app.*;
import android.appwidget.AppWidgetManager;
import android.content.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import android.graphics.*;
import org.json.*;
import java.util.*;
import java.lang.reflect.Method;
import java.io.*;

public class InboxTest extends Instrumentation {
    Context c;
    Method render;
    Object renderer;
    String problem;
    int checked;
    public void onCreate(Bundle args) {super.onCreate(args);start();}
    public void onStart() {
        Bundle out=new Bundle();
        try {
            c=getTargetContext();
            Class<?> cls=c.getClassLoader().loadClass("com.campus.campus_prism.PrismRender");
            renderer=cls.getField("INSTANCE").get(null);
            render=cls.getMethod("render", Context.class,int.class,String.class,Bundle.class,List.class);
            List<JSONObject> data=new ArrayList<>();
            for(int i=0;i<8;i++){
                String[] labels={"提交课程设计初稿","实验小组汇报","图书馆志愿服务签到","完成社会实践问卷","复习概率论","提交模型","校级答辩","已完成"};
                data.add(new JSONObject().put("id","fixture"+i).put("name",labels[i]).put("timed",true)
                    .put("at",System.currentTimeMillis()+(i-1)*1800000L).put("active",true).put("done",i==7));
            }
            SharedPreferences prefs=c.getSharedPreferences("campus",0);
            Map<String,?> prev=prefs.getAll();
            File photo=new File(c.getFilesDir(),"widget-synthetic91.jpg");
            Bitmap bg=Bitmap.createBitmap(500,800,Bitmap.Config.ARGB_8888);
            bg.eraseColor(0xff21556e);
            try(FileOutputStream stream=new FileOutputStream(photo)){bg.compress(Bitmap.CompressFormat.JPEG,90,stream);}
            bg.recycle();
            for(String style:new String[]{"glass","solid","clear","photo","empty"}){
                prefs.edit().putString("widgetTheme",style.equals("solid")?"dark":style.equals("glass")?"light":"system")
                    .putString("widgetStyle",style.equals("empty")?"glass":style)
                    .putString("widgetPhoto",photo.getPath()).commit();
                List<JSONObject> rows=style.equals("empty")?new ArrayList<>():data;
                draw("small",110,110,style,rows);
                draw("wide",300,110,style,rows);
                draw("large",300,250,style,rows);
            }
            SharedPreferences.Editor e=prefs.edit();
            for(String k:new String[]{"widgetTheme","widgetStyle","widgetPhoto"}) e.putString(k,(String)prev.get(k));
            e.commit();photo.delete();
            out.putString("result","PASS "+checked+" RemoteViews layouts, 3 sizes x 5 states");
            finish(-1,out);
        }catch(Throwable t){out.putString("error",android.util.Log.getStackTraceString(t));finish(0,out);}
    }
    void draw(String kind,int w,int h,String style,List<JSONObject> rows)throws Exception{
        Bundle opts=new Bundle();
        opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,w);
        opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,w);
        opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,h);
        opts.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,h);
        RemoteViews original=(RemoteViews)render.invoke(renderer,c,7199,kind,opts,rows);
        Parcel parcel=Parcel.obtain();
        original.writeToParcel(parcel,0);
        if(parcel.dataSize()>950000)throw new AssertionError("Large RemoteViews parcel");
        parcel.setDataPosition(0);
        RemoteViews rv=RemoteViews.CREATOR.createFromParcel(parcel);parcel.recycle();
        runOnMainSync(()->{
            try{
                View view=rv.apply(c,new FrameLayout(c));
                float scale=c.getResources().getDisplayMetrics().density;
                int width=Math.round(w*scale),height=Math.round(h*scale);
                view.measure(View.MeasureSpec.makeMeasureSpec(width,View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(height,View.MeasureSpec.EXACTLY));
                view.layout(0,0,width,height);
                Bitmap img=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
                Canvas canvas=new Canvas(img);canvas.drawColor(0xff526280);view.draw(canvas);
                try(FileOutputStream stream=new FileOutputStream(new File(c.getExternalFilesDir(null),kind+"-"+style+".png"))){
                    img.compress(Bitmap.CompressFormat.PNG,100,stream);
                }
                img.recycle();
                checked++;
            }catch(Throwable t){problem=android.util.Log.getStackTraceString(t);}
        });
        if(problem!=null)throw new AssertionError(problem);
    }
}
