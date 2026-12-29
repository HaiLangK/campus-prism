package com.campus.campus_prism

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import com.campus.noticetodo.service.ReminderConfig
import com.campus.noticetodo.service.ReminderPlanner
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest
import java.time.Instant
import java.time.ZoneId
import java.util.Locale
import java.util.UUID

object ReminderActions {
    internal const val ACTION_COMPLETE = "com.campus.campus_prism.ACTION_REMINDER_COMPLETE"
    internal const val ACTION_SNOOZE = "com.campus.campus_prism.ACTION_REMINDER_SNOOZE"
    internal const val ACTION_SNOOZE_FIRE = "com.campus.campus_prism.ACTION_REMINDER_SNOOZE_FIRE"
    private const val ACTION_OPEN_TASK = "com.campus.campus_prism.ACTION_REMINDER_OPEN_TASK"

    private const val EXTRA_TASK_ID = "task_id"
    private const val EXTRA_NOTIF_CODE = "notif_code"
    private const val EXTRA_SNAPSHOT = "task_snapshot"
    private const val EXTRA_ACTION_KEY = "action_key"
    private const val EXTRA_SNOOZE_TOKEN = "snooze_token"

    private const val PREFS_NAME = "campus_reminder_snooze"
    private const val SNOOZE_PREFIX = "s:"
    private const val HANDLED_PREFIX = "h:"

    private const val SNOOZE_DELAY_MS = 10L * 60L * 1000L
    private const val MERGE_MS = 60_000L
    private const val MAX_OVERDUE_MS = 15L * 60L * 1000L
    private const val HANDLED_RETENTION_MS = 7L * 24L * 60L * 60L * 1000L
    private const val MAX_HANDLED_ENTRIES = 200

    private const val REQ_COMPLETE_BASE = 0x21000000
    private const val REQ_SNOOZE_BASE = 0x22000000
    private const val REQ_SNOOZE_ALARM_BASE = 0x23000000
    private const val REQ_SNOOZE_NOTIF_BASE = 0x24000000
    private const val REQ_SNOOZE_CONTENT_BASE = 0x25000000

    private data class SnoozeEntry(
        val dueAt: Long,
        val snapshot: String,
        val configSig: String,
        val token: String
    )

    fun attach(c: Context, b: Notification.Builder, item: JSONObject, triggerKey: String, code: Int) {
        val taskId = item.optString("id").trim()
        val key = triggerKey.trim()
        if (taskId.isEmpty() || key.isEmpty() || !isEligibleTask(item)) return

        val app = appContext(c)
        val snapshot = taskSnapshot(item)
        val actionKey = shortHash("$taskId|$key|$code|$snapshot")

        b.addExtras(android.os.Bundle().apply {
            putString(EXTRA_ACTION_KEY, actionKey)
            putString(EXTRA_SNAPSHOT, snapshot)
        })
        val completePi = buildActionPendingIntent(
            app = app,
            action = ACTION_COMPLETE,
            kind = "complete",
            reqBase = REQ_COMPLETE_BASE,
            taskId = taskId,
            code = code,
            snapshot = snapshot,
            actionKey = actionKey
        )
        val snoozePi = buildActionPendingIntent(
            app = app,
            action = ACTION_SNOOZE,
            kind = "snooze",
            reqBase = REQ_SNOOZE_BASE,
            taskId = taskId,
            code = code,
            snapshot = snapshot,
            actionKey = actionKey
        )

        b.addAction(buildNotificationAction("完成", completePi))
        b.addAction(buildNotificationAction("10 分钟后提醒", snoozePi))
    }

    fun nextDue(c: Context): Long? =
        prefs(c).all.asSequence().filter { it.key.startsWith(SNOOZE_PREFIX) }
            .mapNotNull { decodeSnooze(it.value as? String)?.dueAt }
            .filter { it > System.currentTimeMillis() }.minOrNull()

    fun hasSnooze(c: Context, id: String) = prefs(c).contains(snoozePrefKey(id))

    fun invalidateEdited(c: Context, item: JSONObject) {
        val id = item.optString("id")
        val entry = decodeSnooze(prefs(c).getString(snoozePrefKey(id), null)) ?: return
        if (taskSnapshot(item) != entry.snapshot) cancel(c, id)
    }

    fun restore(c: Context) {
        val app = appContext(c)
        val p = prefs(app)
        val now = System.currentTimeMillis()
        val config = ReminderScheduler.currentConfig(app)
        val allEntries = p.all

        for ((prefKey, raw) in allEntries) {
            if (!prefKey.startsWith(SNOOZE_PREFIX)) continue
            val taskId = prefKey.removePrefix(SNOOZE_PREFIX).trim()
            if (taskId.isEmpty()) {
                p.edit().remove(prefKey).commit()
                continue
            }
            val entry = decodeSnooze(raw as? String)
            if (entry == null) {
                cancel(app, taskId)
                continue
            }
            val item = validateForSnooze(app, taskId, entry, config)
            if (item == null) {
                cancel(app, taskId)
                continue
            }
            when {
                entry.dueAt > now -> scheduleSnoozeAlarm(app, taskId, entry.token, entry.dueAt)
                now - entry.dueAt <= MAX_OVERDUE_MS -> deliverSnooze(app, taskId, entry.token, now)
                else -> cancel(app, taskId)
            }
        }
        pruneHandled(p, now)
    }

    fun cancel(c: Context, id: String) {
        val taskId = id.trim()
        if (taskId.isEmpty()) return
        val app = appContext(c)
        val p = prefs(app)
        val key = snoozePrefKey(taskId)
        if (p.contains(key)) {
            p.edit().remove(key).commit()
        }
        cancelSnoozeAlarm(app, taskId)
        dismissNotification(app, taskId, snoozeNotifCode(taskId))
    }

    internal fun handleReceive(app: Context, intent: Intent) {
        when (intent.action) {
            ACTION_COMPLETE, ACTION_SNOOZE -> handleAction(app, intent)
            ACTION_SNOOZE_FIRE -> {
                val taskId = intent.getStringExtra(EXTRA_TASK_ID).orEmpty().trim()
                val token = intent.getStringExtra(EXTRA_SNOOZE_TOKEN).orEmpty().trim()
                if (taskId.isNotEmpty() && token.isNotEmpty()) {
                    deliverSnooze(app, taskId, token, System.currentTimeMillis())
                }
            }
        }
    }

    fun staleNotification(note: Notification, current: JSONObject): Boolean {
        val snapshot = note.extras.getString(EXTRA_SNAPSHOT) ?: return false
        return snapshot != taskSnapshot(current)
    }

    private fun handleAction(app: Context, intent: Intent) {
        val taskId = intent.getStringExtra(EXTRA_TASK_ID).orEmpty().trim()
        val snapshot = intent.getStringExtra(EXTRA_SNAPSHOT).orEmpty()
        val actionKey = intent.getStringExtra(EXTRA_ACTION_KEY).orEmpty()
        if (taskId.isEmpty() || snapshot.isEmpty() || actionKey.isEmpty() || !intent.hasExtra(EXTRA_NOTIF_CODE)) return
        val notifCode = intent.getIntExtra(EXTRA_NOTIF_CODE, 0)
        val p = prefs(app)
        if (isHandled(p, actionKey)) return
        // Reusing a slot after an edit must not let an old tap dismiss or
        // complete the replacement. Some launchers clear the note on tap.
        val visibleKey = runCatching {
            app.getSystemService(NotificationManager::class.java).activeNotifications
                .firstOrNull { it.tag == taskId && it.id == notifCode }
                ?.notification?.extras?.getString(EXTRA_ACTION_KEY)
        }.getOrNull()
        if (visibleKey != null && visibleKey != actionKey) return

        val config = ReminderScheduler.currentConfig(app)
        val item = Store.findItem(app, taskId)
        if (item == null || !isEligibleTask(item) || taskSnapshot(item) != snapshot) {
            dismissNotification(app, taskId, notifCode)
            if (item == null || !isEligibleTask(item)) cancel(app, taskId)
            return
        }
        val leads = effectiveLeadsFor(item, config)
        if (leads.isEmpty()) {
            dismissNotification(app, taskId, notifCode)
            cancel(app, taskId)
            return
        }

        val now = System.currentTimeMillis()
        val dueAt = now + SNOOZE_DELAY_MS
        when {
            intent.action == ACTION_COMPLETE -> {
                item.put("done", true)
                if (runCatching { Store.save(app, item) }.isFailure) return
                markHandled(p, actionKey, now)
            }
            // A 10-minute lead followed by an on-time alert commonly lands
            // a few seconds from the requested snooze. Keep the original.
            ReminderQueue.times(app, taskId).any { kotlin.math.abs(it - dueAt) < MERGE_MS } -> {
                cancel(app, taskId)
                markHandled(p, actionKey, now)
            }
            else -> {
                val token = UUID.randomUUID().toString()
                val entry = SnoozeEntry(dueAt, snapshot, configSignature(item, config, leads), token)
                val saved = p.edit()
                    .putString(snoozePrefKey(taskId), encodeSnooze(entry))
                    .putLong(handledPrefKey(actionKey), now)
                    .commit()
                if (!saved || !scheduleSnoozeAlarm(app, taskId, token, dueAt)) {
                    p.edit().remove(snoozePrefKey(taskId)).remove(handledPrefKey(actionKey)).commit()
                    ReminderHealth.failed(app)
                    return
                }
                pruneHandled(p, now)
            }
        }
        dismissNotification(app, taskId, notifCode)
    }

    private fun deliverSnooze(app: Context, taskId: String, token: String, now: Long) {
        val p = prefs(app)
        val prefKey = snoozePrefKey(taskId)
        val entry = decodeSnooze(p.getString(prefKey, null)) ?: return
        if (entry.token != token) return

        val config = ReminderScheduler.currentConfig(app)
        val item = validateForSnooze(app, taskId, entry, config)
        if (item == null) {
            cancel(app, taskId)
            return
        }

        if (now < entry.dueAt) {
            scheduleSnoozeAlarm(app, taskId, entry.token, entry.dueAt)
            return
        }
        if (now - entry.dueAt > MAX_OVERDUE_MS) {
            cancel(app, taskId)
            return
        }

        if (!ReminderHealth.allowed(app)) {
            ReminderHealth.blocked(app)
            return
        }
        if (!postSnoozedNotification(app, item, taskId, token, now)) {
            ReminderHealth.failed(app)
            return
        }
        p.edit().remove(prefKey).commit()
        cancelSnoozeAlarm(app, taskId)
    }

    private fun validateForSnooze(
        app: Context,
        taskId: String,
        entry: SnoozeEntry,
        config: ReminderConfig
    ): JSONObject? {
        if (!config.enabled) return null
        val item = Store.findItem(app, taskId) ?: return null
        if (!isEligibleTask(item)) return null
        if (taskSnapshot(item) != entry.snapshot) return null
        val effectiveLeads = effectiveLeadsFor(item, config)
        if (effectiveLeads.isEmpty()) return null
        if (configSignature(item, config, effectiveLeads) != entry.configSig) return null
        return item
    }

    private fun postSnoozedNotification(
        app: Context,
        item: JSONObject,
        taskId: String,
        token: String,
        now: Long
    ): Boolean {
        val nm = app.getSystemService(NotificationManager::class.java)
        val notifId = snoozeNotifCode(taskId)
        val title = item.optString("name").ifBlank { "校园待办提醒" }
        val body = buildSnoozeBody(item, now)

        val launchIntent = Intent(app, MainActivity::class.java).apply {
            action = ACTION_OPEN_TASK
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            data = openTaskUri(taskId)
            if (Build.VERSION.SDK_INT >= 29) identifier = "snooze-open:$taskId"
            putExtra("openTaskId", taskId)
        }
        val contentPi = PendingIntent.getActivity(
            app,
            snoozeContentCode(taskId),
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(app, ReminderScheduler.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(app)
        }
        builder
            .setSmallIcon(R.drawable.ic_campus_reminder)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(contentPi)
            .setWhen(now)

        attach(app, builder, item, "snooze:$taskId:$token", notifId)
        return runCatching { nm.notify(taskId, notifId, builder.build()) }.isSuccess
    }

    private fun buildSnoozeBody(item: JSONObject, now: Long): String {
        val at = item.optLong("at", 0L)
        val timed = item.optBoolean("timed", false)
        val timeKind = item.optString("timeKind", "unknown")
        val timeLabel = if (at > 0L) {
            val zone = ZoneId.systemDefault()
            val zdt = Instant.ofEpochMilli(at).atZone(zone)
            val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
            val datePrefix = when (zdt.toLocalDate()) {
                today -> ""
                today.plusDays(1) -> "明天 "
                else -> "${zdt.monthValue}月${zdt.dayOfMonth}日 "
            }
            if (timed) {
                val clock = String.format(Locale.US, "%02d:%02d", zdt.hour, zdt.minute)
                val suffix = when (timeKind) {
                    "deadline" -> " 截止"
                    "event" -> " 开始"
                    else -> ""
                }
                "$datePrefix$clock$suffix"
            } else {
                "${datePrefix}全天待办"
            }
        } else {
            null
        }
        val place = item.optString("place").trim().takeIf { it.isNotBlank() && it != "未指定地点" }
        val note = item.optString("note").trim().take(60).takeIf { it.isNotBlank() }
        return listOfNotNull("延后提醒", timeLabel, place, note).joinToString(" · ")
    }

    private fun scheduleSnoozeAlarm(app: Context, taskId: String, token: String, triggerAtMillis: Long): Boolean {
        val intent = Intent(app, ReminderActionReceiver::class.java).apply {
            action = ACTION_SNOOZE_FIRE
            data = snoozeAlarmUri(taskId)
            if (Build.VERSION.SDK_INT >= 29) identifier = "snooze-alarm:$taskId"
            putExtra(EXTRA_TASK_ID, taskId)
            putExtra(EXTRA_SNOOZE_TOKEN, token)
        }
        val pi = PendingIntent.getBroadcast(
            app,
            snoozeAlarmCode(taskId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        if (ReminderHealth.arm(app,triggerAtMillis,pi)=="failed") {
            ReminderHealth.failed(app)
            return false
        }
        return true
    }

    private fun cancelSnoozeAlarm(app: Context, taskId: String) {
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val intent = Intent(app, ReminderActionReceiver::class.java).apply {
            action = ACTION_SNOOZE_FIRE
            data = snoozeAlarmUri(taskId)
            if (Build.VERSION.SDK_INT >= 29) identifier = "snooze-alarm:$taskId"
            putExtra(EXTRA_TASK_ID, taskId)
        }
        val pi = PendingIntent.getBroadcast(
            app,
            snoozeAlarmCode(taskId),
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pi != null) {
            runCatching { am?.cancel(pi) }
            runCatching { pi.cancel() }
        }
    }

    private fun buildActionPendingIntent(
        app: Context,
        action: String,
        kind: String,
        reqBase: Int,
        taskId: String,
        code: Int,
        snapshot: String,
        actionKey: String
    ): PendingIntent {
        val intent = Intent(app, ReminderActionReceiver::class.java).apply {
            this.action = action
            data = Uri.Builder()
                .scheme("campus")
                .authority("reminder-action")
                .appendPath(kind)
                .appendPath(taskId)
                .appendPath(actionKey)
                .build()
            if (Build.VERSION.SDK_INT >= 29) identifier = "$kind:$taskId:$actionKey"
            putExtra(EXTRA_TASK_ID, taskId)
            putExtra(EXTRA_NOTIF_CODE, code)
            putExtra(EXTRA_SNAPSHOT, snapshot)
            putExtra(EXTRA_ACTION_KEY, actionKey)
        }
        return PendingIntent.getBroadcast(
            app,
            stableCode(kind, "$taskId|$actionKey", reqBase),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildNotificationAction(title: String, pi: PendingIntent): Notification.Action =
        Notification.Action.Builder(null as Icon?, title, pi).apply {
            if (Build.VERSION.SDK_INT >= 31) setAuthenticationRequired(true)
        }.build()

    private fun dismissNotification(app: Context, taskId: String, notifCode: Int) {
        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        runCatching { nm.cancel(taskId, notifCode) }
    }

    private fun isEligibleTask(item: JSONObject): Boolean =
        item.optBoolean("active", false) &&
            !item.optBoolean("done", false) &&
            !item.optBoolean("cancelled", false)

    private fun effectiveLeadsFor(item: JSONObject, config: ReminderConfig): List<Int> =
        ReminderPlanner.resolveEffectiveLeads(
            ReminderScheduler.readTaskRemindMinutes(item),
            ReminderScheduler.readTaskRemindLeads(item),
            config
        )

    private fun configSignature(item: JSONObject, config: ReminderConfig, effectiveLeads: List<Int>): String {
        val timed = item.optBoolean("timed", false)
        val raw = buildString {
            append(config.enabled).append('|')
            append(effectiveLeads.joinToString(",")).append('|')
            if (!timed) {
                append(config.allDayHour).append(':').append(config.allDayMinute)
            }
        }
        return shortHash("cfg|$raw")
    }

    private fun taskSnapshot(item: JSONObject): String {
        val sb = StringBuilder(256)
        appendCanonical(sb, item)
        return shortHash("snap|$sb")
    }

    private fun appendCanonical(sb: StringBuilder, value: Any?) {
        when (value) {
            null, JSONObject.NULL -> sb.append("null")
            is JSONObject -> {
                sb.append('{')
                val keys = ArrayList<String>()
                val it = value.keys()
                while (it.hasNext()) keys.add(it.next())
                keys.sort()
                for (i in keys.indices) {
                    if (i > 0) sb.append(',')
                    val k = keys[i]
                    sb.append(JSONObject.quote(k)).append(':')
                    appendCanonical(sb, value.opt(k))
                }
                sb.append('}')
            }
            is JSONArray -> {
                sb.append('[')
                for (i in 0 until value.length()) {
                    if (i > 0) sb.append(',')
                    appendCanonical(sb, value.opt(i))
                }
                sb.append(']')
            }
            is String -> sb.append(JSONObject.quote(value))
            is Double -> {
                if (value.isFinite() && value == value.toLong().toDouble()) {
                    sb.append(value.toLong())
                } else {
                    sb.append(value)
                }
            }
            is Number, is Boolean -> sb.append(value.toString())
            else -> sb.append(JSONObject.quote(value.toString()))
        }
    }

    private fun encodeSnooze(entry: SnoozeEntry): String =
        JSONObject()
            .put("at", entry.dueAt)
            .put("snap", entry.snapshot)
            .put("cfg", entry.configSig)
            .put("tok", entry.token)
            .toString()

    private fun decodeSnooze(raw: String?): SnoozeEntry? {
        if (raw.isNullOrBlank()) return null
        val obj = runCatching { JSONObject(raw) }.getOrNull() ?: return null
        val dueAt = obj.optLong("at", 0L)
        val snap = obj.optString("snap").trim()
        val cfg = obj.optString("cfg").trim()
        val tok = obj.optString("tok").trim()
        if (dueAt <= 0L || snap.isEmpty() || cfg.isEmpty() || tok.isEmpty()) return null
        return SnoozeEntry(dueAt, snap, cfg, tok)
    }

    private fun isHandled(p: SharedPreferences, handledKey: String): Boolean =
        p.contains(handledPrefKey(handledKey))

    private fun markHandled(p: SharedPreferences, handledKey: String, now: Long) {
        p.edit().putLong(handledPrefKey(handledKey), now).commit()
        pruneHandled(p, now)
    }

    private fun pruneHandled(p: SharedPreferences, now: Long) {
        val cutoff = now - HANDLED_RETENTION_MS
        val handled = ArrayList<Pair<String, Long>>()
        for ((k, v) in p.all) {
            if (!k.startsWith(HANDLED_PREFIX)) continue
            val ts = (v as? Long) ?: 0L
            handled.add(k to ts)
        }
        val toRemove = ArrayList<String>()
        val kept = ArrayList<Pair<String, Long>>()
        for (pair in handled) {
            if (pair.second <= 0L || pair.second < cutoff) {
                toRemove.add(pair.first)
            } else {
                kept.add(pair)
            }
        }
        if (kept.size > MAX_HANDLED_ENTRIES) {
            kept.sortBy { it.second }
            val excess = kept.size - MAX_HANDLED_ENTRIES
            for (i in 0 until excess) toRemove.add(kept[i].first)
        }
        if (toRemove.isNotEmpty()) {
            val edit = p.edit()
            for (k in toRemove) edit.remove(k)
            edit.commit()
        }
    }

    private fun prefs(app: Context): SharedPreferences =
        app.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun snoozePrefKey(taskId: String): String = "$SNOOZE_PREFIX$taskId"

    private fun handledPrefKey(handledKey: String): String = "$HANDLED_PREFIX$handledKey"

    private fun snoozeAlarmUri(taskId: String): Uri = Uri.Builder()
        .scheme("campus")
        .authority("reminder-snooze")
        .appendPath(taskId)
        .build()

    private fun openTaskUri(taskId: String): Uri = Uri.Builder()
        .scheme("campus")
        .authority("reminder-snooze-open")
        .appendPath(taskId)
        .build()

    private fun snoozeAlarmCode(taskId: String): Int =
        stableCode("snooze-alarm", taskId, REQ_SNOOZE_ALARM_BASE)

    private fun snoozeNotifCode(taskId: String): Int =
        stableCode("snooze-notif", taskId, REQ_SNOOZE_NOTIF_BASE)

    private fun snoozeContentCode(taskId: String): Int =
        stableCode("snooze-content", taskId, REQ_SNOOZE_CONTENT_BASE)

    private fun appContext(c: Context): Context = c.applicationContext ?: c

    private fun shortHash(text: String): String {
        val bytes = sha256(text)
        val sb = StringBuilder(32)
        for (i in 0 until 16) {
            val v = bytes[i].toInt() and 0xFF
            sb.append(HEX[v ushr 4]).append(HEX[v and 0x0F])
        }
        return sb.toString()
    }

    private fun stableCode(kind: String, key: String, base: Int): Int {
        val bytes = sha256("$kind|$key")
        val raw = ((bytes[0].toInt() and 0xFF) shl 24) or
            ((bytes[1].toInt() and 0xFF) shl 16) or
            ((bytes[2].toInt() and 0xFF) shl 8) or
            (bytes[3].toInt() and 0xFF)
        return base or (raw and 0x00FFFFFF)
    }

    private fun sha256(text: String): ByteArray =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8))

    private val HEX = charArrayOf(
        '0', '1', '2', '3', '4', '5', '6', '7',
        '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'
    )
}

class ReminderActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action != ReminderActions.ACTION_COMPLETE &&
            action != ReminderActions.ACTION_SNOOZE &&
            action != ReminderActions.ACTION_SNOOZE_FIRE
        ) return
        val app = context.applicationContext ?: context
        val copy = Intent(intent)
        val pending = goAsync()
        try {
            Store.worker.execute {
                try {
                    if (ReminderHealth.exactModeChanged(app)) ReminderScheduler.syncAll(app, restoreOnly = true)
                    ReminderActions.handleReceive(app, copy)
                    ReminderQueue.updateBackup(app)
                    Store.signal()
                } finally {
                    pending?.finish()
                }
            }
        } catch (_: Throwable) {
            pending?.finish()
        }
    }
}
