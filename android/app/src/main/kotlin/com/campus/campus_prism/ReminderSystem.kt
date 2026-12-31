package com.campus.campus_prism

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.notification.NotificationListenerService
import com.campus.noticetodo.service.ReminderConfig
import com.campus.noticetodo.service.ReminderPlan
import com.campus.noticetodo.service.ReminderPlanner
import org.json.JSONArray
import org.json.JSONObject

internal object ReminderScheduler {
    const val CHANNEL_ID = "campus_todo_reminders"
    const val ACTION_FIRE_REMINDER = "com.campus.campus_prism.ACTION_FIRE_REMINDER"
    const val EXTRA_TASK_ID = "task_id"
    const val EXTRA_TRIGGER_KEY = "trigger_key"

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val existing = nm.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "待办提醒",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "校园待办截止时间与活动开始前的本地提醒"
            enableVibration(true)
        }
        nm.createNotificationChannel(channel)
    }

    private fun extractInt(value: Any?): Int? = when (value) {
        is Int -> value
        is Long -> if (value in Int.MIN_VALUE..Int.MAX_VALUE) value.toInt() else null
        is Short -> value.toInt()
        is Byte -> value.toInt()
        is Number -> {
            val d = value.toDouble()
            if (d.isFinite() && d == d.toInt().toDouble()) d.toInt() else null
        }
        else -> null
    }

    private fun parseLeadsArray(arr: JSONArray?): List<Int> {
        if (arr == null || arr.length() == 0) return emptyList()
        val parsed = ArrayList<Int>(arr.length())
        for (i in 0 until arr.length()) {
            extractInt(arr.opt(i))?.let(parsed::add)
        }
        return ReminderPlanner.normalizeLeadMinutes(parsed)
    }

    private fun parseLeadsString(raw: String?): List<Int> {
        val trimmed = raw?.trim().orEmpty()
        if (!trimmed.startsWith("[")) return emptyList()
        val arr = runCatching { JSONArray(trimmed) }.getOrNull() ?: return emptyList()
        return parseLeadsArray(arr)
    }

    internal fun readTaskRemindMinutes(item: JSONObject): Int? {
        if (!item.has("remindMinutes") || item.isNull("remindMinutes")) return null
        return extractInt(item.opt("remindMinutes"))
    }

    internal fun readTaskRemindLeads(item: JSONObject): List<Int>? {
        if (!item.has("remindLeads") || item.isNull("remindLeads")) return null
        return when (val raw = item.opt("remindLeads")) {
            is JSONArray -> parseLeadsArray(raw)
            is String -> parseLeadsString(raw)
            else -> null
        }
    }

    private fun isItemDoneOrCancelled(item: JSONObject): Boolean =
        item.optBoolean("done", false) || item.optBoolean("cancelled", false)

    fun currentConfig(context: Context): ReminderConfig {
        val prefs = Store.prefs(context)
        val rawDefaultLeads = prefs.all["remindLeads"]
        val defaultLeads = when (rawDefaultLeads) {
            is String -> parseLeadsString(rawDefaultLeads)
            is Set<*> -> ReminderPlanner.normalizeLeadMinutes(
                rawDefaultLeads.mapNotNull { (it as? String)?.trim()?.toIntOrNull() }
            )
            else -> emptyList()
        }
        return ReminderConfig(
            enabled = prefs.getBoolean("remindEnabled", true),
            defaultLeadMinutes = prefs.getInt("remindMinutes", 30),
            allDayHour = prefs.getInt("remindAllDayHour", 8),
            allDayMinute = prefs.getInt("remindAllDayMinute", 30),
            defaultLeadMinutesList = defaultLeads
        )
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return if (Build.VERSION.SDK_INT >= 31) am.canScheduleExactAlarms() else true
    }

    private const val GRACE = 15 * 60_000L
    private const val EXTRA_DUE = "scheduled_at"

    private fun eligible(item: JSONObject, config: ReminderConfig): Boolean =
        config.enabled && item.optBoolean("active") && !isItemDoneOrCancelled(item) &&
            ReminderPlanner.resolveEffectiveLeads(readTaskRemindMinutes(item), readTaskRemindLeads(item), config).isNotEmpty()

    @JvmOverloads
    fun syncAll(context: Context, restoreOnly: Boolean = false): List<JSONObject> {
        val app = context.applicationContext
        ensureChannel(app)
        CourseSchedule.sync(app)
        val config = currentConfig(app)
        val items = Store.loadAllItems(app)
        val fired = Store.loadFiredReminderKeys(app)
        val now = System.currentTimeMillis()
        val deliverable = ReminderHealth.allowed(app)
        val prefs = Store.prefs(app)
        val legacy = !prefs.getBoolean("alarmIdentity93", false)
        val migrate = !prefs.getBoolean("queue94", false)
        val update = ReminderQueue.Update(app, replaceAll = true)
        val inactive = mutableSetOf<String>()
        var postFailures = 0
        var recovered = 0
        for (item in items) {
            val id = item.optString("id")
            if (id.isBlank()) continue
            if (migrate && item.optBoolean("active")) {
                if (legacy) cancelAlarmSlot(app, id, ReminderPlanner.stableRequestCode(id), legacy = true)
                for (slot in 0 until ReminderPlanner.MAX_REMINDER_SLOTS) {
                    cancelAlarmSlot(app, id, ReminderPlanner.stableRequestCode(id, slot))
                }
            }
            if (!eligible(item, config)) {
                if (!restoreOnly) inactive.add(id)
                continue
            }
            // Only formerly planned times can be recovered. Creating a task
            // after its lead passed must never post a historical reminder.
            val previous = ReminderQueue.times(app, id)
            val candidates = buildPlans(item, config, now - GRACE - 1, fired)
            val missed = candidates.lastOrNull { it.triggerAtMillis <= now && it.triggerAtMillis in previous }
            var keep = missed?.triggerAtMillis
            if (missed != null && deliverable) {
                if (post(app, item, missed)) {
                    keep = null
                    recovered++
                } else postFailures++
            }
            update.put(id, candidates.filter { it.triggerAtMillis > now }, keep)
        }
        if (!update.persist()) postFailures++
        if (inactive.isNotEmpty()) dismissNotifications(app, inactive)
        val failures = ReminderQueue.reconcile(app, force = true)
        if (migrate) prefs.edit().putBoolean("alarmIdentity93", true).putBoolean("queue94", true).commit()
        ReminderHealth.refreshed(app, failures + postFailures, recovered)
        ReminderActions.restore(app)
        ReminderQueue.updateBackup(app)
        return items
    }

    fun syncTask(context: Context, item: JSONObject) = syncChanged(context, listOf(item))

    fun syncChanged(context: Context, items: List<JSONObject>) {
        if (items.isEmpty()) return
        val app = context.applicationContext
        ensureChannel(app)
        val config = currentConfig(app)
        val now = System.currentTimeMillis()
        val fired = Store.loadFiredReminderKeys(app)
        if (ReminderHealth.exactModeChanged(app)) {
            syncAll(app)
            return
        }
        val update = ReminderQueue.Update(app)
        val inactive = mutableSetOf<String>()
        val edited = mutableMapOf<String, JSONObject>()
        for (item in items) {
            val id = item.optString("id")
            if (id.isBlank()) continue
            if (eligible(item, config)) {
                ReminderActions.invalidateEdited(app, item)
                edited[id] = item
                update.put(id, buildPlans(item, config, now, fired))
            } else {
                update.put(id, emptyList())
                if (ReminderActions.hasSnooze(app, id)) ReminderActions.cancel(app, id)
                inactive.add(id)
            }
        }
        update.persist()
        if (inactive.isNotEmpty() || (edited.isNotEmpty() && fired.isNotEmpty())) {
            dismissNotifications(app, inactive, edited)
        }
        ReminderQueue.reconcile(app)
    }

    private fun dismissNotifications(app: Context, ids: Set<String>, edited: Map<String, JSONObject> = emptyMap()) {
        val nm = app.getSystemService(NotificationManager::class.java)
        val legacy = ids.mapTo(mutableSetOf()) { ReminderPlanner.stableRequestCode(it) }
        runCatching {
            for (n in nm.activeNotifications) {
                val stale = edited[n.tag]?.let { ReminderActions.staleNotification(n.notification, it) } == true
                if (stale || n.tag in ids || (n.tag == null && n.id in legacy)) nm.cancel(n.tag, n.id)
            }
        }
    }

    // PendingIntent identity ignores extras. Keep different tasks distinct even
    // when their integer request codes happen to collide.
    private fun alarmUri(id: String) = android.net.Uri.Builder()
        .scheme("campus").authority("reminder").appendPath(id).build()

    fun cancelAlarmSlot(app: Context, taskId: String, requestCode: Int, legacy: Boolean = false) {
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val intent = Intent(app, CampusReminderReceiver::class.java).apply {
            action = ACTION_FIRE_REMINDER
            if (!legacy) data = alarmUri(taskId)
            putExtra(EXTRA_TASK_ID, taskId)
        }
        val pi = PendingIntent.getBroadcast(
            app,
            requestCode,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pi != null) {
            am?.cancel(pi)
            pi.cancel()
        }
    }

    fun cancelTask(context: Context, taskId: String) {
        if (taskId.isBlank()) return
        val app = context.applicationContext
        ReminderQueue.Update(app).also { it.put(taskId, emptyList()); it.persist() }
        ReminderActions.cancel(app, taskId)
        dismissNotifications(app, setOf(taskId))
        if (ReminderHealth.exactModeChanged(app)) syncAll(app, restoreOnly = true)
        else ReminderQueue.reconcile(app)
    }

    private fun buildPlans(
        item: JSONObject,
        config: ReminderConfig,
        nowMillis: Long,
        firedKeys: Set<String>
    ): List<ReminderPlan> {
        val taskId = item.optString("id")
        return ReminderPlanner.plansForTask(
            taskId = taskId,
            title = item.optString("name"),
            place = item.optString("place"),
            timeKind = item.optString("timeKind", "unknown"),
            atMillis = item.optLong("at", 0L),
            timed = item.optBoolean("timed", false),
            active = item.optBoolean("active", false),
            done = isItemDoneOrCancelled(item),
            taskRemindMinutes = readTaskRemindMinutes(item),
            taskRemindLeads = readTaskRemindLeads(item),
            config = config,
            nowMillis = nowMillis,
            firedTriggerKeys = firedKeys
        )
    }

    fun schedulePlan(context: Context, id: String, code: Int, due: Long): Boolean {
        val intent = Intent(context, CampusReminderReceiver::class.java).apply {
            action = ACTION_FIRE_REMINDER
            data = alarmUri(id)
            putExtra(EXTRA_TASK_ID, id)
            putExtra(EXTRA_TRIGGER_KEY, ReminderPlanner.triggerKey(id, due))
            putExtra(EXTRA_DUE, due)
        }
        val pi = PendingIntent.getBroadcast(context, code, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return ReminderHealth.arm(context, due, pi) != "failed"
    }

    fun onAlarm(app: Context, intent: Intent, id: String, key: String) {
        val due = intent.getLongExtra(EXTRA_DUE, 0)
        val times = ReminderQueue.times(app, id)
        val now = System.currentTimeMillis()
        // A queued broadcast can race an edit, clock rollback or recovery.
        if (due == 0L) { syncAll(app, restoreOnly = true); return }
        if (due !in times || key != ReminderPlanner.triggerKey(id, due)) return
        if (due > now) { ReminderQueue.reconcile(app, force = true); return }
        if (times.any { it > due && it <= now }) {
            syncAll(app, restoreOnly = true)
            Store.signal()
            return
        }
        fireIfStillValid(app, id, key)
        Store.signal()
    }

    fun fireIfStillValid(context: Context, taskId: String, triggerKey: String) {
        val app = context.applicationContext
        if (taskId.isBlank() || triggerKey.isBlank()) return
        val config = currentConfig(app)
        if (!config.enabled) {
            cancelTask(app, taskId)
            return
        }
        val item = Store.findItem(app, taskId) ?: run {
            cancelTask(app, taskId)
            return
        }
        val active = item.optBoolean("active", false)
        val stopped = isItemDoneOrCancelled(item)
        if (!active || stopped) {
            cancelTask(app, taskId)
            return
        }

        // A queued broadcast may race an edit or a change of lead times.
        val matchedPlan = ReminderPlanner.findPlanByTriggerKey(
            taskId = taskId,
            title = item.optString("name"),
            place = item.optString("place"),
            timeKind = item.optString("timeKind", "unknown"),
            atMillis = item.optLong("at", 0L),
            timed = item.optBoolean("timed", false),
            active = active,
            done = stopped,
            taskRemindMinutes = readTaskRemindMinutes(item),
            taskRemindLeads = readTaskRemindLeads(item),
            config = config,
            targetTriggerKey = triggerKey
        )
        if (matchedPlan == null) return
        ensureChannel(app)
        val fired = triggerKey in Store.loadFiredReminderKeys(app)
        val blocked = !fired && !ReminderHealth.allowed(app)
        if (blocked) ReminderHealth.blocked(app)
        val failed = !fired && !blocked && !post(app, item, matchedPlan)
        if (failed) ReminderHealth.failed(app)
        ReminderQueue.consume(app, matchedPlan, blocked || failed)
    }

    private fun deliveryText(item: JSONObject, plan: ReminderPlan, now: Long): String {
        if (now - plan.triggerAtMillis < 60_000L) return plan.body
        val zone = java.time.ZoneId.systemDefault()
        fun local(ms: Long) = java.time.Instant.ofEpochMilli(ms).atZone(zone)
        val clock = java.time.format.DateTimeFormatter.ofPattern("HH:mm")
        val original = local(plan.triggerAtMillis).format(clock)
        val at = local(item.optLong("at"))
        val date = if (at.toLocalDate() != local(now).toLocalDate()) "${at.monthValue}月${at.dayOfMonth}日 " else ""
        val time = if (!item.optBoolean("timed")) "全天" else at.format(clock) + when (item.optString("timeKind")) {
            "deadline" -> " 截止"
            "event" -> " 开始"
            else -> ""
        }
        return listOf("补发提醒", "原定 $original", date + time, item.optString("place").trim())
            .filter { it.isNotBlank() && it != "未指定地点" }.joinToString(" · ")
    }

    private fun post(app: Context, item: JSONObject, matchedPlan: ReminderPlan): Boolean {
        val nm = app.getSystemService(NotificationManager::class.java)
        val taskId = matchedPlan.taskId
        val triggerKey = matchedPlan.triggerKey
        val title = item.optString("name").ifBlank { "校园待办提醒" }
        val note = item.optString("note").trim().take(60).takeIf { it.isNotBlank() }
        val now = System.currentTimeMillis()
        val body = listOfNotNull(deliveryText(item, matchedPlan, now), note).joinToString(" · ")

        val launchIntent = Intent(app, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            data = alarmUri(taskId)
            putExtra("openTaskId", taskId)
        }
        val notifCode = matchedPlan.requestCode
        val contentPi = PendingIntent.getActivity(
            app,
            notifCode,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = Notification.Builder(app, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_campus_reminder)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .apply { ReminderActions.attach(app, this, item, triggerKey, notifCode) }
            .setAutoCancel(true)
            .setContentIntent(contentPi)
            .setWhen(now)
            .build()

        // The worker is serial. Only consume a key when the notification
        // actually made it through the NotificationManager call.
        return runCatching {
            nm.notify(taskId, notifCode, notification)
            Store.markReminderFired(app, triggerKey, taskId)
        }.isSuccess
    }
}

class CampusReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != ReminderScheduler.ACTION_FIRE_REMINDER) return
        val taskId = intent.getStringExtra(ReminderScheduler.EXTRA_TASK_ID).orEmpty()
        val triggerKey = intent.getStringExtra(ReminderScheduler.EXTRA_TRIGGER_KEY).orEmpty()
        if (taskId.isBlank() || triggerKey.isBlank()) return
        val pending = goAsync()
        val app = context.applicationContext
        Store.worker.execute {
            try {
                ReminderScheduler.onAlarm(app, intent, taskId, triggerKey)
            } finally {
                pending.finish()
            }
        }
    }
}

class CampusBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val grant = action == AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED
        if (grant && !ReminderScheduler.canScheduleExactAlarms(context)) return
        if (!grant && action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED &&
            action != Intent.ACTION_TIME_CHANGED &&
            action != Intent.ACTION_TIMEZONE_CHANGED
        ) return
        val pending = goAsync()
        val app = context.applicationContext
        Store.worker.execute {
            try {
                if (grant) {
                    ReminderScheduler.syncAll(app,restoreOnly=true)
                    Store.signal()
                    return@execute
                }
                Store.flushPendingQueue(app, forceAll = true)
                ReminderScheduler.syncAll(app, restoreOnly = action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_MY_PACKAGE_REPLACED)
                if (Store.isListenerPermissionGranted(app) && Store.prefs(app).getString("target", "").orEmpty().isNotBlank()) {
                    runCatching {
                        NotificationListenerService.requestRebind(ComponentName(app, CampusListener::class.java))
                    }
                }
            } finally {
                pending.finish()
            }
        }
    }
}
