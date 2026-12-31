package com.campus.campus_prism

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentCallbacks
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import org.json.JSONObject
import java.security.MessageDigest
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

object PrismWidgets {
    const val KIND_SMALL = "small"
    const val KIND_WIDE = "wide"
    const val KIND_LARGE = "large"

    const val EXTRA_OPEN_TASK_ID = "openTaskId"
    const val EXTRA_WIDGET_ACTION = "widgetAction"
    const val ACTION_ADD = "add"
    const val ACTION_HOME = "home"
    const val ACTION_SETTINGS = "settings"

    internal const val ACTION_WIDGET_LAUNCH = "com.campus.campus_prism.ACTION_WIDGET_LAUNCH"
    internal const val ACTION_COMPLETE_TASK = "com.campus.campus_prism.ACTION_WIDGET_COMPLETE_TASK"
    internal const val ACTION_MIDNIGHT_REFRESH = "com.campus.campus_prism.ACTION_WIDGET_MIDNIGHT_REFRESH"

    internal const val EXTRA_WIDGET_ID = "prism_widget_id"
    internal const val EXTRA_TASK_ID = "prism_widget_task_id"
    internal const val EXTRA_SNAPSHOT = "prism_widget_snapshot"

    private const val DEBOUNCE_MS = 120L
    private const val MIDNIGHT_BUFFER_MS = 5_000L
    private const val MIDNIGHT_WINDOW_MS = 5L * 60L * 1000L

    private const val REQ_LAUNCH_BASE = 0x30000000
    private const val REQ_COMPLETE_BASE = 0x50000000
    private const val REQ_MIDNIGHT_ALARM = 0x60000001

    private val VALID_WIDGET_ACTIONS = setOf(ACTION_ADD, ACTION_HOME, ACTION_SETTINGS, "study")

    private val PROVIDERS: List<Pair<String, Class<out AppWidgetProvider>>> = listOf(
        "study" to PrismStudy::class.java,
        KIND_SMALL to PrismSmall::class.java,
        KIND_WIDE to PrismWide::class.java,
        KIND_LARGE to PrismLarge::class.java
    )

    private val scheduleLock = Any()
    private var pendingRefresh: ScheduledFuture<*>? = null

    private val configLock = Any()
    private var configCallback: ComponentCallbacks? = null
    private var configHost: Context? = null
    private var lastConfigSig: String = ""

    @JvmOverloads
    fun launch(c: Context, id: Int, action: String, taskId: String = ""): PendingIntent {
        val app = appContext(c)
        val cleanAction = action.trim().lowercase()
        val cleanTaskId = taskId.trim()
        val effectiveAction = when {
            cleanAction in VALID_WIDGET_ACTIONS -> cleanAction
            cleanTaskId.isEmpty() -> ACTION_HOME
            else -> ""
        }
        val key = "$id|$effectiveAction|$cleanTaskId"
        val digest = shortHash("launch|$key")
        val intent = Intent(app, MainActivity::class.java).apply {
            this.action = ACTION_WIDGET_LAUNCH
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            addCategory("com.campus.campus_prism.widget.launch.$digest")
            if (Build.VERSION.SDK_INT >= 29) {
                identifier = "launch:$key"
            }
            if (effectiveAction.isNotEmpty()) {
                putExtra(EXTRA_WIDGET_ACTION, effectiveAction)
            }
            if (cleanTaskId.isNotEmpty()) {
                putExtra(EXTRA_OPEN_TASK_ID, cleanTaskId)
            }
        }
        return PendingIntent.getActivity(
            app,
            stableCode("launch", key, REQ_LAUNCH_BASE),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun complete(c: Context, id: Int, item: JSONObject): PendingIntent {
        val app = appContext(c)
        val taskId = item.optString("id").trim()
        val snapshot = if (taskId.isNotEmpty()) taskSnapshotToken(item) else ""
        val key = "$id|$taskId|$snapshot"
        val digest = shortHash("complete|$key")
        val intent = Intent(app, PrismWidgetActionReceiver::class.java).apply {
            action = ACTION_COMPLETE_TASK
            data = Uri.Builder()
                .scheme("prism-widget")
                .authority("complete")
                .appendPath(id.toString())
                .appendPath(digest)
                .build()
            if (Build.VERSION.SDK_INT >= 29) {
                identifier = "complete:$key"
            }
            putExtra(EXTRA_WIDGET_ID, id)
            putExtra(EXTRA_TASK_ID, taskId)
            putExtra(EXTRA_SNAPSHOT, snapshot)
        }
        return PendingIntent.getBroadcast(
            app,
            stableCode("complete", key, REQ_COMPLETE_BASE),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun refresh(c: Context) {
        val app = appContext(c)
        synchronized(scheduleLock) {
            val current = pendingRefresh
            if (current != null && !current.isDone) return
            pendingRefresh = Store.worker.schedule(
                {
                    synchronized(scheduleLock) {
                        pendingRefresh = null
                    }
                    runCatching { refreshAllOnWorker(app) }
                },
                DEBOUNCE_MS,
                TimeUnit.MILLISECONDS
            )
        }
    }

    fun pin(c: Context, kind: String): Boolean {
        val cls = providerClassForKind(kind) ?: return false
        val app = appContext(c)
        val mgr = runCatching { AppWidgetManager.getInstance(c) }.getOrNull() ?: return false
        if (!runCatching { mgr.isRequestPinAppWidgetSupported }.getOrDefault(false)) return false
        val provider = ComponentName(app, cls)
        return runCatching { mgr.requestPinAppWidget(provider, null, null) }.getOrDefault(false)
    }

    internal fun providerClassForKind(kind: String): Class<out AppWidgetProvider>? =
        when (kind.trim().lowercase()) {
            "study" -> PrismStudy::class.java
            KIND_SMALL -> PrismSmall::class.java
            KIND_WIDE -> PrismWide::class.java
            KIND_LARGE -> PrismLarge::class.java
            else -> null
        }

    internal fun hasAnyWidgets(c: Context): Boolean {
        val app = appContext(c)
        val mgr = runCatching { AppWidgetManager.getInstance(app) }.getOrNull() ?: return false
        for ((_, cls) in PROVIDERS) {
            val ids = runCatching { mgr.getAppWidgetIds(ComponentName(app, cls)) }.getOrNull()
            if (ids != null && ids.isNotEmpty()) return true
        }
        return false
    }

    internal fun refreshAllOnWorker(app: Context) {
        synchronized(scheduleLock) {
            pendingRefresh?.cancel(false)
            pendingRefresh = null
        }
        val mgr = runCatching { AppWidgetManager.getInstance(app) }.getOrNull()
        if (mgr == null) {
            updateLifecycle(app, hasWidgets = false)
            return
        }
        val targets = mutableListOf<Pair<String, IntArray>>()
        var total = 0
        for ((kind, cls) in PROVIDERS) {
            val ids = runCatching { mgr.getAppWidgetIds(ComponentName(app, cls)) }.getOrNull()
            if (ids != null && ids.isNotEmpty()) {
                targets.add(kind to ids)
                total += ids.size
            }
        }
        if (total == 0) {
            updateLifecycle(app, hasWidgets = false)
            return
        }
        val items = Store.loadAllItems(app)
        for ((kind, ids) in targets) {
            renderIdsWithItems(app, mgr, kind, ids, items, emptyMap())
        }
        updateLifecycle(app, hasWidgets = true, items = items)
    }

    internal fun renderIdsOnWorker(
        app: Context,
        mgr: AppWidgetManager,
        kind: String,
        ids: IntArray,
        overrideOptions: Map<Int, Bundle> = emptyMap()
    ) {
        if (ids.isEmpty()) {
            syncLifecycleOnWorker(app)
            return
        }
        val items = Store.loadAllItems(app)
        renderIdsWithItems(app, mgr, kind, ids, items, overrideOptions)
        updateLifecycle(app, hasAnyWidgets(app), items)
    }

    private fun renderIdsWithItems(
        app: Context,
        mgr: AppWidgetManager,
        kind: String,
        ids: IntArray,
        items: List<JSONObject>,
        overrideOptions: Map<Int, Bundle>
    ) {
        for (id in ids) {
            if (id == AppWidgetManager.INVALID_APPWIDGET_ID) continue
            runCatching {
                val opts = overrideOptions[id]
                    ?: runCatching { mgr.getAppWidgetOptions(id) }.getOrNull()
                    ?: Bundle()
                val rv = PrismRender.render(app, id, kind, opts, items)
                mgr.updateAppWidget(id, rv)
            }
        }
    }

    internal fun completeTaskOnWorker(app: Context, taskId: String, expectedSnapshot: String): Boolean {
        val cleanId = taskId.trim()
        val cleanSnap = expectedSnapshot.trim()
        if (cleanId.isEmpty() || cleanSnap.isEmpty()) return false

        val database = Store.db(app)
        var completedItem: JSONObject? = null
        val affected = mutableListOf<JSONObject>()
        database.beginTransaction()
        try {
            val current = Store.findItem(app, cleanId)
            if (current != null &&
                current.optBoolean("active", false) &&
                !current.optBoolean("done", false) &&
                !current.optBoolean("cancelled", false) &&
                taskSnapshotToken(current) == cleanSnap
            ) {
                current.put("done", true)
                Recurrence.transition(app, current, false, affected)
                database.execSQL(
                    "UPDATE items SET data=? WHERE id=?",
                    arrayOf(current.toString(), cleanId)
                )
                completedItem = current
            }
            database.setTransactionSuccessful()
        } finally {
            database.endTransaction()
        }

        val updated = completedItem
        if (updated != null) {
            runCatching { ReminderScheduler.syncChanged(app, affected + updated) }
            Store.signal()
            refreshAllOnWorker(app)
            return true
        }

        // Stale or already-handled click: sync widgets so home screen reflects latest state.
        refreshAllOnWorker(app)
        return false
    }

    internal fun syncLifecycleOnWorker(app: Context) {
        updateLifecycle(app, hasAnyWidgets(app))
    }

    internal fun cancelMidnightAlarm(app: Context) {
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val pi = midnightPendingIntent(app, PendingIntent.FLAG_NO_CREATE)
        if (pi != null) {
            runCatching { am?.cancel(pi) }
            runCatching { pi.cancel() }
        }
    }

    private fun updateLifecycle(app: Context, hasWidgets: Boolean, items: List<JSONObject>? = null) {
        if (hasWidgets) {
            scheduleNextRefresh(app, items ?: Store.loadAllItems(app))
            ensureConfigCallback(app)
        } else {
            cancelMidnightAlarm(app)
            removeConfigCallback()
        }
    }

    internal fun dueAt(item: JSONObject): Long {
        val start = item.optLong("at")
        val end = item.optLong("endAt")
        return if (item.optBoolean("timed") && start > 0L && end > start &&
            end < 253402214400000L && item.optString("timeKind") != "deadline") end else start
    }

    private fun scheduleNextRefresh(app: Context, items: List<JSONObject>) {
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pi = midnightPendingIntent(app, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        // Only request a non-wakeup update when an overdue indicator or the date can change.
        val now = System.currentTimeMillis()
        var triggerAt = nextMidnightTriggerAt(now)
        CourseSchedule.selected(app)?.let { term ->
            for (lesson in CourseSchedule.lessons(term,java.time.LocalDate.now())) {
                for (time in listOf(lesson.start,lesson.end))
                    if (time > now) triggerAt = minOf(triggerAt,time+1000L)
            }
        }
        for (item in items) {
            if (!item.optBoolean("active") || item.optBoolean("done") ||
                item.optBoolean("cancelled") || !item.optBoolean("timed")) continue
            val at = item.optLong("at")
            val due = dueAt(item)
            if (due in now until triggerAt) triggerAt = minOf(triggerAt, due + 1000L)
            if (due > at && at > now && at < triggerAt) triggerAt = minOf(triggerAt, at + 1000L)
        }
        runCatching {
            am.setWindow(AlarmManager.RTC, triggerAt, MIDNIGHT_WINDOW_MS, pi)
        }.onFailure {
            runCatching { am.set(AlarmManager.RTC, triggerAt, pi) }
        }
    }

    private fun midnightPendingIntent(app: Context, flags: Int): PendingIntent? {
        val intent = Intent(app, PrismWidgetActionReceiver::class.java).apply {
            action = ACTION_MIDNIGHT_REFRESH
        }
        return PendingIntent.getBroadcast(
            app,
            REQ_MIDNIGHT_ALARM,
            intent,
            flags or PendingIntent.FLAG_IMMUTABLE
        )
    }

    internal fun nextMidnightTriggerAt(
        nowMillis: Long = System.currentTimeMillis(),
        zone: ZoneId = ZoneId.systemDefault()
    ): Long {
        val nextDayStart = Instant.ofEpochMilli(nowMillis)
            .atZone(zone)
            .toLocalDate()
            .plusDays(1)
            .atStartOfDay(zone)
            .toInstant()
            .toEpochMilli()
        return nextDayStart + MIDNIGHT_BUFFER_MS
    }

    private fun ensureConfigCallback(app: Context) {
        synchronized(configLock) {
            if (configCallback != null) return
            lastConfigSig = configSignature(app.resources.configuration)
            val cb = object : ComponentCallbacks {
                override fun onConfigurationChanged(newConfig: Configuration) {
                    val sig = configSignature(newConfig)
                    val changed = synchronized(configLock) {
                        if (sig == lastConfigSig) {
                            false
                        } else {
                            lastConfigSig = sig
                            true
                        }
                    }
                    if (changed) {
                        refresh(app)
                    }
                }

                override fun onLowMemory() = Unit
            }
            if (runCatching { app.registerComponentCallbacks(cb) }.isSuccess) {
                configCallback = cb
                configHost = app
            }
        }
    }

    private fun removeConfigCallback() {
        synchronized(configLock) {
            val cb = configCallback ?: return
            val host = configHost
            configCallback = null
            configHost = null
            lastConfigSig = ""
            if (host != null) {
                runCatching { host.unregisterComponentCallbacks(cb) }
            }
        }
    }

    private fun configSignature(cfg: Configuration): String {
        val night = cfg.uiMode and Configuration.UI_MODE_NIGHT_MASK
        val locale = if (!cfg.locales.isEmpty) cfg.locales[0]?.toLanguageTag().orEmpty() else ""
        return "$night|$locale|${cfg.fontScale}|${cfg.densityDpi}"
    }

    internal fun taskSnapshotToken(item: JSONObject): String {
        val payload = buildString {
            append(item.optString("id")).append('|')
            append(item.optString("name")).append('|')
            append(item.optLong("at", 0L)).append('|')
            append(item.optLong("endAt", 0L)).append('|')
            append(item.optBoolean("timed", false)).append('|')
            append(item.optLong("deadlineAt", 0L)).append('|')
            append(item.optLong("eventAt", 0L)).append('|')
            append(item.optString("repeat")).append('|')
            append(item.optString("repeatDays")).append('|')
            append(item.optString("timeKind")).append('|')
            append(item.optString("place")).append('|')
            append(item.optLong("updated", 0L)).append('|')
            append(item.optString("threadRev")).append('|')
            append(item.optBoolean("active", false)).append('|')
            append(item.optBoolean("done", false)).append('|')
            append(item.optBoolean("cancelled", false)).append('|')
            append(item.optJSONArray("changes")?.length() ?: 0)
        }
        return shortHash(payload)
    }

    private fun appContext(c: Context): Context = c.applicationContext ?: c

    private fun sha256Bytes(text: String): ByteArray =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8))

    private fun shortHash(text: String): String {
        val bytes = sha256Bytes(text)
        val sb = StringBuilder(32)
        for (i in 0 until 16) {
            val v = bytes[i].toInt() and 0xFF
            sb.append(HEX[v ushr 4]).append(HEX[v and 0x0F])
        }
        return sb.toString()
    }

    private fun stableCode(kind: String, key: String, base: Int): Int {
        val bytes = sha256Bytes("$kind|$key")
        val raw = ((bytes[0].toInt() and 0xFF) shl 24) or
            ((bytes[1].toInt() and 0xFF) shl 16) or
            ((bytes[2].toInt() and 0xFF) shl 8) or
            (bytes[3].toInt() and 0xFF)
        return base or (raw and 0x0FFFFFFF)
    }

    private val HEX = charArrayOf(
        '0', '1', '2', '3', '4', '5', '6', '7',
        '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'
    )
}

abstract class PrismWidgetProvider(internal val kind: String) : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        if (appWidgetIds.isEmpty()) return
        val ids = appWidgetIds.copyOf()
        val app = context.applicationContext ?: context
        dispatchAsync {
            PrismWidgets.renderIdsOnWorker(app, appWidgetManager, kind, ids)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) return
        val opts = Bundle(newOptions)
        val app = context.applicationContext ?: context
        dispatchAsync {
            PrismWidgets.renderIdsOnWorker(
                app,
                appWidgetManager,
                kind,
                intArrayOf(appWidgetId),
                mapOf(appWidgetId to opts)
            )
        }
    }

    override fun onEnabled(context: Context) {
        val app = context.applicationContext ?: context
        dispatchAsync {
            PrismWidgets.syncLifecycleOnWorker(app)
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val app = context.applicationContext ?: context
        dispatchAsync {
            PrismWidgets.syncLifecycleOnWorker(app)
        }
    }

    override fun onDisabled(context: Context) {
        val app = context.applicationContext ?: context
        dispatchAsync {
            PrismWidgets.syncLifecycleOnWorker(app)
        }
    }

    override fun onRestored(context: Context, oldWidgetIds: IntArray?, newWidgetIds: IntArray?) {
        val ids = newWidgetIds?.copyOf() ?: IntArray(0)
        val app = context.applicationContext ?: context
        dispatchAsync {
            val mgr = runCatching { AppWidgetManager.getInstance(app) }.getOrNull()
            if (mgr != null && ids.isNotEmpty()) {
                PrismWidgets.renderIdsOnWorker(app, mgr, kind, ids)
            } else {
                PrismWidgets.syncLifecycleOnWorker(app)
            }
        }
    }

    private fun dispatchAsync(block: () -> Unit) {
        val pending = goAsync()
        try {
            Store.worker.execute {
                try {
                    block()
                } finally {
                    pending?.finish()
                }
            }
        } catch (_: Throwable) {
            pending?.finish()
        }
    }
}

class PrismStudy : PrismWidgetProvider("study")

class PrismSmall : PrismWidgetProvider(PrismWidgets.KIND_SMALL)

class PrismWide : PrismWidgetProvider(PrismWidgets.KIND_WIDE)

class PrismLarge : PrismWidgetProvider(PrismWidgets.KIND_LARGE)

class PrismWidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val app = context.applicationContext ?: context
        when (action) {
            PrismWidgets.ACTION_COMPLETE_TASK -> {
                val taskId = intent.getStringExtra(PrismWidgets.EXTRA_TASK_ID).orEmpty()
                val snapshot = intent.getStringExtra(PrismWidgets.EXTRA_SNAPSHOT).orEmpty()
                if (taskId.isBlank() || snapshot.isBlank()) return
                val pending = goAsync()
                try {
                    Store.worker.execute {
                        try {
                            PrismWidgets.completeTaskOnWorker(app, taskId, snapshot)
                        } finally {
                            pending?.finish()
                        }
                    }
                } catch (_: Throwable) {
                    pending?.finish()
                }
            }

            PrismWidgets.ACTION_MIDNIGHT_REFRESH -> {
                if (!PrismWidgets.hasAnyWidgets(app)) {
                    PrismWidgets.cancelMidnightAlarm(app)
                    return
                }
                val pending = goAsync()
                try {
                    Store.worker.execute {
                        try {
                            PrismWidgets.refreshAllOnWorker(app)
                        } finally {
                            pending?.finish()
                        }
                    }
                } catch (_: Throwable) {
                    pending?.finish()
                }
            }
        }
    }
}

class PrismWidgetSystemReceiver : BroadcastReceiver() {
    companion object {
        private val SYSTEM_ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_LOCALE_CHANGED
        )
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action !in SYSTEM_ACTIONS) return
        val app = context.applicationContext ?: context
        if (!PrismWidgets.hasAnyWidgets(app)) {
            PrismWidgets.cancelMidnightAlarm(app)
            return
        }
        val pending = goAsync()
        try {
            Store.worker.execute {
                try {
                    PrismWidgets.refreshAllOnWorker(app)
                } finally {
                    pending?.finish()
                }
            }
        } catch (_: Throwable) {
            pending?.finish()
        }
    }
}
