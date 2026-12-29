package com.campus.campus_prism

import android.content.Context
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID
import org.json.JSONObject

/** One pending instance per series. Completion and next occurrence share one transaction. */
internal object Recurrence {
    private val rules = setOf("daily", "weekly", "monthly", "custom")
    fun enabled(item: JSONObject) = item.optString("repeat") in rules

    fun nextMillis(item: JSONObject, now: Long): Long {
        val zone = ZoneId.systemDefault()
        val current = Instant.ofEpochMilli(item.getLong("at")).atZone(zone)
        val base = current.toLocalDate()
        val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        // Skip missed periods, but keep today's occurrence if it can still be completed.
        var floor = maxOf(base.plusDays(1), today)
        if (floor == today && item.optBoolean("timed") &&
            today.atTime(current.toLocalTime()).atZone(zone).toInstant().toEpochMilli() <= now
        ) floor = floor.plusDays(1)
        val day = when (item.optString("repeat")) {
            "daily" -> floor
            "weekly" -> base.plusWeeks((ChronoUnit.DAYS.between(base, floor) + 6) / 7)
            "monthly" -> {
                val anchor = item.optInt("repeatAnchor", base.dayOfMonth).coerceIn(1, 31)
                fun slot(d: LocalDate) = d.withDayOfMonth(minOf(anchor, d.lengthOfMonth()))
                var candidate = slot(maxOf(base.withDayOfMonth(1).plusMonths(1), floor))
                if (candidate < floor) candidate = slot(candidate.plusMonths(1))
                candidate
            }
            "custom" -> {
                val days = requireNotNull(item.optJSONArray("repeatDays")) { "请选择重复日" }
                val selected = (0 until days.length()).map { days.optInt(it) }.toSet()
                (0L..6L).map(floor::plusDays).firstOrNull { it.dayOfWeek.value in selected }
                    ?: throw IllegalArgumentException("请至少选择一个重复日")
            }
            else -> throw IllegalArgumentException("未知重复周期")
        }
        require(day.year <= 9999) { "已超出可重复的日期范围" }
        return day.atTime(current.toLocalTime()).atZone(zone).toInstant().toEpochMilli()
    }

    // Invoked only inside an existing database transaction, before writing the current row.
    fun transition(c: Context, item: JSONObject, wasDone: Boolean, affected: MutableList<JSONObject>) {
        item.remove("spawnedBy")
        if (wasDone == item.optBoolean("done")) return
        val id = item.getString("id")
        val db = Store.db(c)
        if (wasDone) {
            val childId = item.optString("nextOccurrence")
            if (childId.isNotEmpty()) {
                require(childId !in TrashStore.ids(c)) { "下一期已在回收站，请先恢复或彻底删除该期" }
                Store.findItem(c, childId)?.let { child ->
                    require(child.optString("spawnedBy") == id && !child.optBoolean("done") &&
                        !child.has("changes")) { "下一期已经修改或完成，无法安全撤销" }
                    db.delete("items", "id=?", arrayOf(childId))
                    db.delete("reminder_fired","task_id=?",arrayOf(childId))
                    affected.add(child.put("active", false))
                }
                item.remove("nextOccurrence")
            }
            return
        }
        if (!enabled(item) || !item.optBoolean("active") || item.optBoolean("cancelled")) return
        val now = System.currentTimeMillis()
        val at = item.getLong("at")
        val next = nextMillis(item, now)
        val newId = UUID.randomUUID().toString()
        val child = JSONObject().put("id",newId).put("spawnedBy",id)
            .put("created",now).put("at",next).put("active",true).put("done",false)
            .put("inbox",false).put("source","重复待办").put("userConfirmed",true)
        for (key in listOf("name","place","note","registration","timed","timeKind","period",
                "tag","tagColor","tagIcon","repeat","repeatDays","remindMinutes","remindLeads",
                "group","sender","images")) if (item.has(key)) child.put(key,item.get(key))
        if (item.optString("repeat") == "monthly") {
            child.put("repeatAnchor",item.optInt("repeatAnchor",
                Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).dayOfMonth))
        }
        for (key in listOf("eventAt","deadlineAt","endAt")) {
            val old = item.optLong(key)
            if (old > 0) child.put(key, next + (old - at))
        }
        item.optJSONArray("subtasks")?.let {
            val reset = org.json.JSONArray(it.toString())
            for (i in 0 until reset.length()) reset.optJSONObject(i)?.put("done",false)
            child.put("subtasks",reset)
        }
        db.execSQL("INSERT INTO items VALUES(?,?)", arrayOf(newId,child.toString()))
        item.put("nextOccurrence",newId)
        affected.add(child)
    }
}
