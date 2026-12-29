package com.campus.campus_prism

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject

internal object ReminderHealth {
    private const val DUE = "probeDue"
    private const val RESULT = "probeResult"
    private const val PROBE_MODE = "probeMode"
    private const val ID = 941001
    private fun prefs(c: Context) = c.getSharedPreferences("reminder_health", 0)
    private fun manager(c: Context) = c.getSystemService(NotificationManager::class.java)
    private fun channel(c: Context) = manager(c).getNotificationChannel(ReminderScheduler.CHANNEL_ID)
    private fun channelOpen(c: Context) = channel(c)?.importance != NotificationManager.IMPORTANCE_NONE

    fun allowed(c: Context) = manager(c).areNotificationsEnabled() && channelOpen(c)

    private fun mode(c: Context) =
        (if (ReminderScheduler.canScheduleExactAlarms(c)) 2 else 0) + (if (allowed(c)) 1 else 0)

    fun exactModeChanged(c: Context): Boolean {
        val previous = prefs(c).getInt("mode", -1)
        return previous >= 0 && ((previous and 2) != 0) != ReminderScheduler.canScheduleExactAlarms(c)
    }

    fun needsRefresh(c: Context): Boolean {
        val p = prefs(c)
        if (p.getInt("mode", -1) != mode(c)) return true
        val now = System.currentTimeMillis()
        // Avoid a repair loop when state changes repeatedly after an OS failure.
        if (now - p.getLong("checkedAt", 0L) in 0L until 60_000L) return false
        if (p.getInt("failed", 0) > 0) return true
        return ReminderQueue.next(c)?.let { it <= now - 60_000L } ?: false
    }

    fun refreshed(c: Context, failures: Int, recovered: Int) {
        val now = System.currentTimeMillis()
        val edit = prefs(c).edit().putInt("mode", mode(c)).putInt("failed", failures)
            .putLong("checkedAt", now)
        if (recovered > 0) edit.putLong("recoveredAt", now).putInt("recoveredCount", recovered)
        edit.commit()
        restoreProbe(c)
    }

    fun blocked(c: Context) {
        prefs(c).edit().putInt("mode", mode(c)).commit()
    }

    fun failed(c: Context) {
        prefs(c).edit().putInt("failed", 1).commit()
    }

    fun describe(c: Context, diag: JSONObject) {
        val p = prefs(c)
        val ch = channel(c)
        val silent = ch != null && ch.importance != NotificationManager.IMPORTANCE_NONE &&
            (ch.importance < NotificationManager.IMPORTANCE_DEFAULT || (ch.sound == null && !ch.shouldVibrate()))
        diag.put("exactConfigurable", Build.VERSION.SDK_INT >= 31)
            .put("reminderChannel", ch?.importance != NotificationManager.IMPORTANCE_NONE)
            .put("reminderSilent", silent)
            .put("alarmFailures", p.getInt("failed", 0))
            .put("recoveredAt", p.getLong("recoveredAt", 0L))
            .put("recoveredCount", p.getInt("recoveredCount", 0))
            .put("xiaomiDevice", Build.MANUFACTURER.equals("xiaomi", ignoreCase = true))
            .put("nextReminder", ReminderQueue.next(c) ?: 0L)
            .put(DUE, p.getLong(DUE, 0))
            .put(RESULT, p.getLong(RESULT, 0))
            .put(PROBE_MODE, p.getString(PROBE_MODE, ""))
    }

    // Permission may change between the query and the binder call.
    fun arm(c: Context, due: Long, pi: PendingIntent): String {
        val am = c.getSystemService(AlarmManager::class.java)
        if (ReminderScheduler.canScheduleExactAlarms(c)) {
            try {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, pi)
                return "exact"
            } catch (_: SecurityException) {
                // Continue with an ordinary alarm.
            } catch (_: RuntimeException) {
                return "failed"
            }
        }
        return try {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, pi)
            "normal"
        } catch (_: RuntimeException) {
            "failed"
        }
    }

    private const val PROBE_TIMEOUT = 120_000L

    private fun token(c: Context, due: Long) = PendingIntent.getBroadcast(
        c, ID, Intent(c, ReminderProbeReceiver::class.java).putExtra(DUE, due),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    fun test(c: Context) {
        ReminderScheduler.ensureChannel(c)
        require(ReminderScheduler.currentConfig(c).enabled && allowed(c)) { "请先开启待办提醒和系统通知" }
        val due = System.currentTimeMillis() + 10_000L
        val scheduled = arm(c, due, token(c, due))
        require(scheduled != "failed") { "系统未接受测试闹钟，请稍后重试" }
        manager(c).cancel("probe", ID)
        prefs(c).edit().putLong(DUE, due).putString(PROBE_MODE, scheduled).remove(RESULT).commit()
    }

    private fun restoreProbe(c: Context) {
        val p = prefs(c)
        val due = p.getLong(DUE, 0)
        if (due == 0L || p.contains(RESULT)) return
        val now = System.currentTimeMillis()
        if (!ReminderScheduler.currentConfig(c).enabled || !allowed(c) ||
            now - due > PROBE_TIMEOUT || due - now > 15_000L) {
            c.getSystemService(AlarmManager::class.java).cancel(token(c, due))
            p.edit().putLong(RESULT, -1).commit()
        } else {
            val scheduled = arm(c, due, token(c, due))
            if (scheduled == "failed") p.edit().putLong(RESULT, -1).commit()
            else p.edit().putString(PROBE_MODE, scheduled).commit()
        }
    }

    fun receive(c: Context, intent: Intent) {
        val p = prefs(c)
        val due = intent.getLongExtra(DUE, 0)
        if (due == 0L || p.getLong(DUE, 0) != due || p.contains(RESULT)) return
        val now = System.currentTimeMillis()
        if (now < due) {
            restoreProbe(c)
            return
        }
        val ok = now - due <= PROBE_TIMEOUT && ReminderScheduler.currentConfig(c).enabled && allowed(c) &&
            runCatching {
                val note = Notification.Builder(c, ReminderScheduler.CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_campus_reminder)
                    .setContentTitle("提醒测试")
                    .setContentText("测试提醒已触发，未创建待办")
                    .setAutoCancel(true)
                    .setTimeoutAfter(PROBE_TIMEOUT)
                    .build()
                manager(c).notify("probe", ID, note)
            }.isSuccess
        p.edit().putLong(RESULT, if (ok) now else -1L).commit()
        Store.signal()
    }
}

class ReminderProbeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        Store.worker.execute {
            try {
                ReminderHealth.receive(context.applicationContext, intent)
            } finally {
                pending.finish()
            }
        }
    }
}
