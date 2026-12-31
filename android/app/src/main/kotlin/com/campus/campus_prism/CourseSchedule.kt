package com.campus.campus_prism

import android.app.*
import android.content.*
import org.json.JSONObject
import java.time.*
import java.time.temporal.ChronoUnit

internal object CourseSchedule {
    const val LEAD = "courseLead"
    const val DUE = "courseDue"
    private const val CODE = 111035

    data class Lesson(val name: String, val place: String, val from: String, val to: String,
                      val start: Long, val end: Long)

    fun selected(c: Context) = StudyStore.read(Store.db(c)).optJSONObject(0)

    fun week(term: JSONObject, day: LocalDate) =
        Math.floorDiv(ChronoUnit.DAYS.between(LocalDate.parse(term.getString("start")),day),7L).toInt()+1

    fun lessons(term: JSONObject, day: LocalDate): List<Lesson> {
        val w = week(term,day)
        if (w !in 1..term.getInt("weeks")) return emptyList()
        val rows = term.getJSONArray("courses")
        val zone = ZoneId.systemDefault()
        fun millis(s: String) = day.atTime(LocalTime.parse(s)).atZone(zone).toInstant().toEpochMilli()
        return (0 until rows.length()).mapNotNull { i ->
            val r = rows.getJSONObject(i)
            val parity = r.getInt("parity")
            if (day.dayOfWeek.value != r.getInt("weekday") || w !in r.getInt("first")..r.getInt("last") ||
                (parity != 0 && parity % 2 != w % 2)) return@mapNotNull null
            val from = r.getString("from")
            val to = r.getString("to")
            Lesson(r.getString("name"),r.getString("place"),from,to,millis(from),millis(to))
        }.sortedBy { it.start }
    }

    fun next(term: JSONObject, now: Long, lead: Int): Long {
        val today = Instant.ofEpochMilli(now).atZone(ZoneId.systemDefault()).toLocalDate()
        val start = LocalDate.parse(term.getString("start"))
        val end = start.plusWeeks(term.getLong("weeks"))
        var day = maxOf(start,today)
        while (day < end) {
            for (lesson in lessons(term,day)) {
                val due = lesson.start - lead * 60000L
                if (due > now) return due
            }
            day = day.plusDays(1)
        }
        return 0L
    }

    // One alarm covers simultaneous classes. Always re-check the selected term on delivery.
    fun sync(c: Context, fired: Long = 0) {
        val prefs = Store.prefs(c)
        val old = prefs.getLong(DUE,0)
        if (fired != 0L && old != fired) return
        val lead = prefs.getInt(LEAD,-1)
        if (old == 0L && lead < 0) return
        val term = if (lead >= 0 && prefs.getBoolean("remindEnabled",true)) selected(c) else null
        val now = System.currentTimeMillis()
        if (term != null && fired > 0 && now - fired in 0L..900000L && ReminderHealth.allowed(c)) {
            val instant = fired + lead * 60000L
            val day = Instant.ofEpochMilli(instant).atZone(ZoneId.systemDefault()).toLocalDate()
            val rows = lessons(term,day).filter { it.start == instant && it.end > now }
            if (rows.isNotEmpty()) runCatching {
                val text = rows.joinToString("\n") { "${it.from}–${it.to}  ${it.name}  ${it.place}" }.take(3500)
                val notification = Notification.Builder(c,ReminderScheduler.CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_campus_reminder)
                    .setContentTitle("上课提醒 · ${rows.first().name}")
                    .setContentText(text).setStyle(Notification.BigTextStyle().bigText(text))
                    .setAutoCancel(true).setContentIntent(PrismWidgets.launch(c,CODE,"study")).build()
                c.getSystemService(NotificationManager::class.java).notify("course",CODE,notification)
            }
        }
        val due = if (term == null) 0L else next(term,now,lead)
        val pi = PendingIntent.getBroadcast(c,CODE,Intent(c,CourseReceiver::class.java).putExtra(DUE,due),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val mode = if (due > 0) ReminderHealth.arm(c,due,pi) else {
            c.getSystemService(AlarmManager::class.java).cancel(pi)
            "off"
        }
        prefs.edit().putLong(DUE,if (mode=="failed") 0L else due).putString("courseMode",mode).apply()
    }
}

class CourseReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val due = intent.getLongExtra(CourseSchedule.DUE,0)
        if (due <= 0) return
        val app = context.applicationContext
        val pending = goAsync()
        Store.worker.execute {
            try { CourseSchedule.sync(app,due); PrismWidgets.refresh(app) }
            finally { pending.finish() }
        }
    }
}
