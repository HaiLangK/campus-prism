package com.campus.campus_prism

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import com.campus.noticetodo.service.ReminderPlan

/**
 * Called only from Store.worker. Persist the desired times independently from
 * the bounded set actually handed to AlarmManager. No task content is stored.
 * A bare time is a blocked/missed alarm, eligible for recovery but never
 * automatically re-armed in the past.
 */
internal object ReminderQueue {
    private const val LIMIT = 128
    private const val BACKUP_ID = 941002
    private const val BACKUP_LAG = 60_000L
    private fun entries(c: Context) = c.getSharedPreferences("armed94", 0)
    private fun registered(c: Context) = c.getSharedPreferences("scheduled94", 0)
    private fun decodeTime(s: String) = s.substringBefore(':').toLongOrNull()

    fun times(c: Context, id: String): Set<Long> =
        entries(c).getStringSet(id, emptySet()).orEmpty().mapNotNullTo(mutableSetOf(), ::decodeTime)

    class Update(private val c: Context, replaceAll: Boolean = false) {
        private val ledger = entries(c)
        private val edit = ledger.edit()
        private val obsolete = if (replaceAll) ledger.all.keys.toMutableSet() else null

        fun put(id: String, future: List<ReminderPlan>, missed: Long? = null) {
            obsolete?.remove(id)
            val times = future.mapTo(mutableSetOf()) { "${it.triggerAtMillis}:${it.requestCode}" }
            if (missed != null) times.add(missed.toString())
            if (ledger.getStringSet(id, emptySet()) == times) return
            if (times.isEmpty()) edit.remove(id) else edit.putStringSet(id, times)
        }

        // Commit the whole batch on Store.worker before handing any alarms
        // to the OS. A killed process must not lose the receiver's ledger.
        fun persist(): Boolean {
            obsolete?.forEach { edit.remove(it) }
            return edit.commit().also { if (!it) ReminderHealth.failed(c) }
        }
    }

    fun consume(c: Context, plan: ReminderPlan, blocked: Boolean) {
        val p = entries(c)
        val times = p.getStringSet(plan.taskId, emptySet()).orEmpty()
        val keep = times.filterTo(mutableSetOf()) { (decodeTime(it) ?: 0) > plan.triggerAtMillis }
        if (blocked) keep.add(plan.triggerAtMillis.toString())
        val edit = p.edit()
        if (keep.isEmpty()) edit.remove(plan.taskId) else edit.putStringSet(plan.taskId, keep)
        if (!edit.commit()) ReminderHealth.failed(c)
        reconcile(c)
    }

    private data class Slot(val id: String, val code: Int, val due: Long) {
        val key get() = "$code/$id"
    }

    // A full reconciliation forcibly restores registrations lost on reboot,
    // package replacement or permission change. Edits only touch changed slots.
    fun reconcile(c: Context, force: Boolean = false): Int {
        val slots = mutableListOf<Slot>()
        for ((id, raw) in entries(c).all) {
            if (raw !is Set<*>) continue
            for (s in raw) {
                if (s !is String) continue
                val code = s.substringAfter(':', "").toIntOrNull() ?: continue
                slots.add(Slot(id, code, decodeTime(s) ?: continue))
            }
        }
        slots.sortWith(compareBy<Slot> { it.due }.thenBy { it.id }.thenBy { it.code })
        val wanted = slots.take(LIMIT).associateBy { it.key }
        val p = registered(c)
        val previous = p.all
        val edit = p.edit()
        for (key in previous.keys - wanted.keys) {
            val code = key.substringBefore('/').toIntOrNull()
            if (code != null) ReminderScheduler.cancelAlarmSlot(c, key.substringAfter('/'), code)
            edit.remove(key)
        }
        var failures = 0
        for ((key, slot) in wanted) {
            if (!force && previous[key] == slot.due) continue
            if (ReminderScheduler.schedulePlan(c, slot.id, slot.code, slot.due)) {
                if (previous[key] != slot.due) edit.putLong(key, slot.due)
            } else {
                ReminderScheduler.cancelAlarmSlot(c, slot.id, slot.code)
                edit.remove(key)
                failures++
            }
        }
        if (!edit.commit()) failures++
        if (failures > 0) ReminderHealth.failed(c)
        if (!updateBackup(c, force)) failures++
        return failures
    }

    fun next(c: Context): Long? = listOfNotNull(
        registered(c).all.values.filterIsInstance<Long>().minOrNull(),
        ReminderActions.nextDue(c)
    ).minOrNull()

    // Revoking exact access can remove all exact alarms while the app is
    // stopped. Use one ordinary, one-shot recovery alarm. In the normal path
    // it is moved/cancelled as soon as the earlier exact alarm is delivered.
    fun updateBackup(c: Context, force: Boolean = false): Boolean {
        if (Build.VERSION.SDK_INT < 31) return true
        val state = c.getSharedPreferences("reminder_health", 0)
        val previous = state.getLong("backup", 0)
        val next = if (ReminderScheduler.canScheduleExactAlarms(c)) next(c) else null
        val due = next?.let { it + BACKUP_LAG } ?: 0L
        if (previous == due && (!force || due == 0L)) return true
        val am = c.getSystemService(AlarmManager::class.java)
        val pi = PendingIntent.getBroadcast(c, BACKUP_ID, Intent(c, ReminderRecoveryReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return try {
            if (due == 0L) am.cancel(pi)
            else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, pi)
            state.edit().putLong("backup", due).commit()
        } catch (_: RuntimeException) {
            state.edit().remove("backup").apply()
            ReminderHealth.failed(c)
            false
        }
    }
}

class ReminderRecoveryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val app = context.applicationContext
        Store.worker.execute {
            try {
                ReminderScheduler.syncAll(app, restoreOnly = true)
                Store.signal()
            } finally {
                pending.finish()
            }
        }
    }
}
