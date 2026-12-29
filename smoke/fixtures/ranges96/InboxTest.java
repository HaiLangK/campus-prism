package com.campus.previewtest;

import android.app.Instrumentation;
import android.os.Bundle;
import java.lang.reflect.Method;
import java.time.*;
import java.util.*;
import org.json.JSONObject;

public final class InboxTest extends Instrumentation {
    public void onCreate(Bundle args) { super.onCreate(args); start(); }

    public void onStart() {
        Bundle result=new Bundle();
        try {
            Class<?> render=getTargetContext().getClassLoader()
                .loadClass("com.campus.campus_prism.PrismRender");
            Object instance=render.getField("INSTANCE").get(null);
            Method prepare=render.getDeclaredMethod("prepareItems",List.class,long.class,LocalDate.class,ZoneId.class);
            prepare.setAccessible(true);
            ZoneId zone=ZoneId.of("Asia/Shanghai");
            long start=LocalDateTime.of(2026,12,31,23,0).atZone(zone).toInstant().toEpochMilli();
            long end=start+7200000;
            JSONObject item=new JSONObject().put("id","range").put("name","跨年合成活动")
                .put("active",true).put("timed",true).put("at",start).put("endAt",end).put("timeKind","event");
            for (String kind:new String[]{"event","deadline"}) {
                item.put("timeKind",kind);
                for(long now:new long[]{start-1000,start,start+3600000,end,end+1000}){
                    Object row=((List<?>)prepare.invoke(instance,Collections.singletonList(item),now,
                        Instant.ofEpochMilli(now).atZone(zone).toLocalDate(),zone)).get(0);
                    Method meta=render.getDeclaredMethod("formatRowMeta",row.getClass());
                    meta.setAccessible(true);
                    String text=(String)meta.invoke(instance,row);
                    boolean event="event".equals(kind);
                    if(text.startsWith("逾期")!=(now>(event?end:start)) ||
                       text.startsWith("进行中")!=(event && now>=start && now<=end))
                        throw new AssertionError(kind+" "+now+" "+text);
                    if(event && now==start+3600000 && !text.contains("01:00"))
                        throw new AssertionError("Missing end "+text);
                }
            }
            result.putString("result","PASS 10 widget boundary checks");
            finish(-1,result);
        } catch(Throwable e) {
            result.putString("error",android.util.Log.getStackTraceString(e));
            finish(0,result);
        }
    }
}
