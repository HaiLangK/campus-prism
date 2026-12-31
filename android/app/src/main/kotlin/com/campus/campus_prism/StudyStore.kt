package com.campus.campus_prism

import android.database.sqlite.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalTime

/** First entry is the selected term. The single row is replaced atomically. */
internal object StudyStore {
    fun read(db: SQLiteDatabase): JSONArray {
        return db.rawQuery("SELECT data FROM study WHERE id=1", null).use {
            if (it.moveToFirst()) JSONArray(it.getString(0)) else JSONArray()
        }
    }

    fun write(db: SQLiteDatabase, terms: JSONArray) {
        val clean = validate(terms)
        db.execSQL("INSERT OR REPLACE INTO study(id,data) VALUES(1,?)", arrayOf(clean.toString()))
    }

    fun validate(terms: JSONArray): JSONArray {
        require(terms.length() <= 32) { "最多保存 32 个学期" }
        val ids = mutableSetOf<String>()
        fun text(j: JSONObject, key: String, optional: Boolean = false): String {
            val v = j.opt(key) as? String ?: error("字段格式错误")
            require(v.length <= 100 && (optional || v.isNotBlank()))
            return v
        }
        fun number(j: JSONObject, key: String, range: IntRange): Int {
            val value = j.opt(key)
            require(value is Int && value in range)
            return value
        }
        fun id(j: JSONObject) = text(j, "id").also { require(ids.add(it)) }
        val clean = JSONArray()
        try {
            for (i in 0 until terms.length()) {
                val t = terms.getJSONObject(i)
                val start = LocalDate.parse(text(t, "start"))
                require(start.year in 1971..9998 && start.dayOfWeek.value == 1)
                val weeks = number(t, "weeks", 1..52)
                val courses = t.getJSONArray("courses")
                require(courses.length() <= 150)
                val rows = JSONArray()
                for (n in 0 until courses.length()) {
                    val c = courses.getJSONObject(n)
                    val first = number(c, "first", 1..weeks)
                    val last = number(c, "last", first..weeks)
                    val parity = number(c, "parity", 0..2)
                    require(first < last || parity == 0 || first % 2 == parity % 2)
                    val from = text(c, "from")
                    val to = text(c, "to")
                    require(from.length == 5 && to.length == 5 && LocalTime.parse(from) < LocalTime.parse(to))
                    rows.put(JSONObject().put("id", id(c)).put("name", text(c,"name"))
                        .put("place", text(c,"place",true)).put("weekday", number(c,"weekday",1..7))
                        .put("first",first).put("last",last).put("parity",parity)
                        .put("from",from).put("to",to))
                }
                clean.put(JSONObject().put("id",id(t)).put("name",text(t,"name"))
                    .put("start",start.toString()).put("weeks",weeks).put("courses",rows))
            }
        } catch (e: Exception) {
            throw IllegalArgumentException("请检查学期与课程的名称、日期、时间和周次", e)
        }
        require(clean.toString().toByteArray().size <= 900_000) { "课表数据过大，请先备份并整理旧学期" }
        return clean
    }

    fun merge(db: SQLiteDatabase, terms: JSONArray, report: JSONObject, commit: Boolean): JSONObject {
        if (terms.length() == 0) return report
        val all = read(db)
        val ids = (0 until all.length()).map { all.getJSONObject(it).getString("id") }.toSet()
        var added = 0
        for (i in 0 until terms.length()) {
            val t = terms.getJSONObject(i)
            if (t.getString("id") !in ids) {
                all.put(t)
                added++
            }
        }
        if (commit) write(db, all) else validate(all)
        return report.put("termsAdded",added).put("total", report.getInt("total")+terms.length())
            .put("imported",report.getInt("imported")+added)
            .put("skipped",report.getInt("skipped")+terms.length()-added)
    }
}
