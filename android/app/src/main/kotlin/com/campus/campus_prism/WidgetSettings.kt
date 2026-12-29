package com.campus.campus_prism

import android.content.Context
import android.content.SharedPreferences
import java.io.File
import org.json.JSONObject

internal object WidgetSettings {
    private val keys = listOf("widgetStyle", "widgetTheme", "widgetOpacity", "widgetAccent", "widgetPhoto")

    fun read(p: SharedPreferences, state: JSONObject) {
        state.put("widgetStyle",p.getString("widgetStyle","glass"))
            .put("widgetTheme",p.getString("widgetTheme","system"))
            .put("widgetOpacity",p.getInt("widgetOpacity",88))
            .put("widgetAccent",p.getInt("widgetAccent",0xff397bff.toInt()).toLong() and 0xffffffffL)
            .put("widgetPhoto",p.getString("widgetPhoto",""))
    }

    fun patch(p: SharedPreferences, edit: SharedPreferences.Editor, j: JSONObject): Boolean {
        if (keys.none { j.has(it) }) return false
        val photo = p.getString("widgetPhoto","").orEmpty()
        if (j.has("widgetPhoto")) {
            val path = j.getString("widgetPhoto")
            require(path.isEmpty() || path == photo) { "请使用图片选择器" }
            if(path.isEmpty()) edit.remove("widgetPhoto")
        }
        if (j.has("widgetStyle")) {
            val style = j.getString("widgetStyle")
            require(style in listOf("glass","clear","solid","photo"))
            if (style == "photo") require(File(photo).isFile) { "请先选择背景图片" }
            edit.putString("widgetStyle",style)
        }
        if (j.has("widgetTheme")) {
            val theme = j.getString("widgetTheme")
            require(theme in listOf("system","light","dark"))
            edit.putString("widgetTheme",theme)
        }
        if(j.has("widgetOpacity")) edit.putInt("widgetOpacity",j.getInt("widgetOpacity").coerceIn(0,100))
        if(j.has("widgetAccent")) edit.putInt("widgetAccent",j.getLong("widgetAccent").toInt() or 0xff000000.toInt())
        return true
    }

    fun discard(c:Context,path:String) {
        val file=File(path)
        if (file.parentFile == c.filesDir && file.name.startsWith("widget-") && file.name.endsWith(".jpg")) file.delete()
    }
}
