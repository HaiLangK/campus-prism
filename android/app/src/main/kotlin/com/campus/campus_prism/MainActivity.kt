package com.campus.campus_prism

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.content.*
import android.content.pm.PackageManager
import android.database.sqlite.*
import android.net.Uri
import android.os.*
import android.provider.CalendarContract
import android.provider.Settings
import android.service.notification.*
import com.campus.noticetodo.analyzer.RuleBasedAnalyzer
import com.campus.noticetodo.service.*
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.*
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

internal object Store {
    val worker = Executors.newSingleThreadScheduledExecutor()
    val main = Handler(Looper.getMainLooper())
    var screen: MethodChannel? = null
    @Volatile var connected = false
    @Volatile var pendingImagesProvider: (() -> Set<String>)? = null
    @Volatile var pendingOpenTaskId: String? = null
    val pendingWidgetAction = java.util.concurrent.atomic.AtomicReference<String?>()
    private var helper: SQLiteOpenHelper? = null

    fun db(c: Context): SQLiteDatabase {
        if (helper == null) helper = object : SQLiteOpenHelper(c.applicationContext, "campus.db", null, 2) {
            override fun onOpen(db: SQLiteDatabase) {
                super.onOpen(db)
                db.execSQL("CREATE TABLE IF NOT EXISTS study(id INTEGER PRIMARY KEY, data TEXT NOT NULL)")
            }
            override fun onCreate(db: SQLiteDatabase) {
                db.execSQL("CREATE TABLE IF NOT EXISTS items(id TEXT PRIMARY KEY, data TEXT NOT NULL)")
                createReliabilityTables(db)
            }
            override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) {
                db.execSQL("CREATE TABLE IF NOT EXISTS items(id TEXT PRIMARY KEY, data TEXT NOT NULL)")
                createReliabilityTables(db)
            }
            private fun createReliabilityTables(db: SQLiteDatabase) {
                db.execSQL(
                    "CREATE TABLE IF NOT EXISTS pending_queue(" +
                        "id TEXT PRIMARY KEY, group_name TEXT NOT NULL, sender TEXT NOT NULL, " +
                        "payload TEXT NOT NULL, first_ts INTEGER NOT NULL, last_ts INTEGER NOT NULL, due_at INTEGER NOT NULL)"
                )
                db.execSQL(
                    "CREATE TABLE IF NOT EXISTS dedup_log(" +
                        "fp TEXT PRIMARY KEY, item_id TEXT NOT NULL, created_at INTEGER NOT NULL)"
                )
                db.execSQL(
                    "CREATE TABLE IF NOT EXISTS reminder_fired(" +
                        "trigger_key TEXT PRIMARY KEY, task_id TEXT NOT NULL, fired_at INTEGER NOT NULL)"
                )
            }
        }
        return helper!!.writableDatabase
    }

    fun prefs(c: Context) = c.getSharedPreferences("campus", 0)
    private val refresh = Runnable { screen?.invokeMethod("changed", null) }
    fun signal() {
        main.removeCallbacks(refresh)
        main.postDelayed(refresh, 100)
    }
    private fun decodeItem(text: String): JSONObject? = runCatching { JSONObject(text) }.getOrNull()
        ?.takeIf { it.optString("id").isNotBlank() && it.optLong("at",0L) in 0..253402300799999L }


    fun loadAllItems(c: Context): List<JSONObject> {
        val list = mutableListOf<JSONObject>()
        db(c).rawQuery("SELECT data FROM items ORDER BY rowid DESC", null).use {
            while (it.moveToNext()) decodeItem(it.getString(0))?.let(list::add)
        }
        return list
    }

    fun findItem(c: Context, id: String): JSONObject? {
        db(c).rawQuery("SELECT data FROM items WHERE id=?", arrayOf(id)).use {
            return if (it.moveToFirst()) decodeItem(it.getString(0)) else null
        }
    }

    fun imageList(j: JSONObject?): List<String> {
        val arr = j?.optJSONArray("images") ?: return emptyList()
        val out = mutableListOf<String>()
        for (i in 0 until arr.length()) {
            val p = arr.optString(i).trim()
            if (p.isNotEmpty() && p !in out) out.add(p)
        }
        return out
    }

    fun allReferencedImages(c: Context): Set<String> {
        val refs = mutableSetOf<String>()
        for (item in loadAllItems(c)) {
            refs.addAll(imageList(item))
        }
        refs.addAll(TrashStore.referencedImages(c))
        return refs
    }

    fun pendingImages(c: Context) = pendingImagesProvider?.invoke().orEmpty() + pendingQueueImages(c)

    fun pendingQueueImages(c: Context): Set<String> {
        val refs = mutableSetOf<String>()
        db(c).rawQuery("SELECT payload FROM pending_queue", null).use { cursor ->
            while (cursor.moveToNext()) {
                runCatching {
                    val obj = JSONObject(cursor.getString(0))
                    val arr = obj.optJSONArray("imagePaths") ?: return@runCatching
                    for (i in 0 until arr.length()) {
                        val p = arr.optString(i).trim()
                        if (p.isNotEmpty()) refs.add(p)
                    }
                }
            }
        }
        return refs
    }

    fun sanitizeImages(c: Context, j: JSONObject): JSONObject {
        if (!j.has("images")) return j
        val cleaned = JSONArray()
        for (path in imageList(j).take(NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM)) {
            if (NoticeMediaStore.isManagedPath(c, path) && File(path).exists()) {
                cleaned.put(path)
            }
        }
        j.put("images", cleaned)
        return j
    }

    fun save(c: Context, j: JSONObject) {
        val id = j.getString("id")
        if (j.optBoolean("inbox") && !j.has("resolved") && !j.optBoolean("linked")) NoticePlan.describe(j)
        val previous = findItem(c, id)
        val previousImages = imageList(previous)
        sanitizeImages(c, j)
        val nextImages = imageList(j).toSet()
        val database = db(c)
        val affected = mutableListOf<JSONObject>()
        val transition = previous != null && previous.optBoolean("done") != j.optBoolean("done")
        if (transition) database.beginTransaction()
        try {
            j.remove("spawnedBy")
            if (previous?.has("nextOccurrence") == true) j.put("nextOccurrence",previous.getString("nextOccurrence"))
            else j.remove("nextOccurrence")
            if (transition) Recurrence.transition(c,j,previous!!.optBoolean("done"),affected)
            database.execSQL("INSERT OR REPLACE INTO items VALUES(?,?)", arrayOf(id, j.toString()))
            if (transition) database.setTransactionSuccessful()
        } finally { if (transition) database.endTransaction() }
        val removed = previousImages.filter { it !in nextImages }
        if (removed.isNotEmpty()) {
            NoticeMediaStore.deleteUnreferenced(c, removed, allReferencedImages(c) + pendingImages(c))
        }
        PrismWidgets.refresh(c)
        if (j.optBoolean("active") || previous?.optBoolean("active") == true || affected.isNotEmpty()) {
            ReminderScheduler.syncChanged(c, affected + j)
        }
    }

    fun savePreview(c: Context, request: JSONObject) {
        val items = request.getJSONArray("items")
        require(items.length() in 1..100) { "请一次选择 1 至 100 项" }
        val database = db(c)
        val added = mutableListOf<JSONObject>()
        database.beginTransaction()
        try {
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                require(item.optBoolean("active") && item.optLong("at") > 0 &&
                    !item.has("proposal") && item.getString("name").isNotBlank())
                val id = item.getString("id")
                require(id.isNotBlank() && findItem(c, id) == null) { "待办已存在，请刷新" }
                item.put("images", JSONArray())
                database.execSQL("INSERT INTO items VALUES(?,?)", arrayOf(id, item.toString()))
                added.add(item)
            }
            database.setTransactionSuccessful()
        } finally { database.endTransaction() }
        PrismWidgets.refresh(c)
        ReminderScheduler.syncChanged(c, added)
    }

    fun bulk(c: Context, request: JSONObject) {
        val ids=request.getJSONArray("ids")
        val op=request.getString("op")
        val inbox=op=="archive" || op=="unarchive"
        require(ids.length()>0 && (inbox || op=="complete" || op=="restore")) {"请选择有效操作"}
        val target=op=="archive" || op=="complete"
        val database=db(c)
        val changed=mutableListOf<JSONObject>()
        database.beginTransaction()
        try {
            for(i in 0 until ids.length()){
                val id=ids.getString(i)
                val item=findItem(c,id)
                require(item!=null && item.optBoolean(if(inbox)"inbox" else "active")) {"记录已变化，请刷新后重选"}
                val field=if(inbox)"archived" else "done"
                if(item.optBoolean(field)==target)continue
                item.put(field,target)
                if(op=="restore")item.put("cancelled",false)
                if (!inbox) Recurrence.transition(c,item,!target,changed)
                database.execSQL("UPDATE items SET data=? WHERE id=?",arrayOf(item.toString(),id))
                changed.add(item)
            }
            database.setTransactionSuccessful()
        } finally {database.endTransaction()}
        PrismWidgets.refresh(c)
        if(!inbox) ReminderScheduler.syncChanged(c,changed)
        signal()
    }

    fun applyStepsLinkState(c: Context, item: JSONObject, alwaysBumpRev: Boolean) {
        val steps = item.optJSONArray("steps") ?: return
        val parentId = item.getString("id")
        val count = (0 until steps.length()).count {
            val child = steps.optJSONObject(it)?.optString("id").orEmpty()
            child.isNotBlank() && findItem(c, child)?.optString("parent") == parentId
        }
        if (count > 0) item.put("linked", true) else item.remove("linked")
        item.put("partial", count < steps.length())
        if (alwaysBumpRev || item.has("threadRev")) item.put("threadRev", UUID.randomUUID().toString())
    }

    fun syncParentState(c: Context, db: SQLiteDatabase, parentId: String) {
        val parent = findItem(c, parentId) ?: return
        if (!parent.has("steps")) return
        applyStepsLinkState(c, parent, alwaysBumpRev = true)
        db.execSQL("UPDATE items SET data=? WHERE id=?", arrayOf(parent.toString(), parentId))
    }

    fun delete(c: Context, id: String) {
        val database = db(c)
        TrashStore.pruneExpired(c)
        database.beginTransaction()
        try {
            val item = findItem(c, id) ?: throw IllegalArgumentException("记录已不存在")
            TrashStore.moveInTx(database, id, item)
            check(database.delete("items", "id=?", arrayOf(id)) == 1)
            val parentId = item.optString("parent")
            if (parentId.isNotBlank()) syncParentState(c, database, parentId)
            database.setTransactionSuccessful()
        } finally { database.endTransaction() }
        ReminderScheduler.cancelTask(c, id)
        PrismWidgets.refresh(c)
    }

    fun loadFiredReminderKeys(c: Context): Set<String> {
        val keys = mutableSetOf<String>()
        db(c).rawQuery("SELECT trigger_key FROM reminder_fired", null).use {
            while (it.moveToNext()) keys.add(it.getString(0))
        }
        return keys
    }

    fun markReminderFired(c: Context, triggerKey: String, taskId: String): Boolean {
        val now = System.currentTimeMillis()
        val cv = ContentValues().apply {
            put("trigger_key", triggerKey)
            put("task_id", taskId)
            put("fired_at", now)
        }
        val rowId = db(c).insertWithOnConflict("reminder_fired", null, cv, SQLiteDatabase.CONFLICT_IGNORE)
        // Prune old fired keys (> 30 days)
        val cutoff = now - 30L * 24 * 60 * 60 * 1000L
        db(c).delete("reminder_fired", "fired_at < ?", arrayOf(cutoff.toString()))
        return rowId != -1L
    }

    fun isDedupSeen(c: Context, fp: String, nowMillis: Long): Boolean {
        if (fp.isBlank()) return false
        db(c).rawQuery("SELECT created_at, item_id FROM dedup_log WHERE fp=?", arrayOf(fp)).use {
            if (!it.moveToFirst()) return false
            val seenAt = it.getLong(0)
            val itemId = it.getString(1)
            if (!NoticeReliability.isDuplicateWithinWindow(seenAt, nowMillis)) return false
            if (itemId == "EVENT" || itemId.isBlank()) return true
            // If user deleted the item manually, allow re-receiving a fresh notification
            return findItem(c, itemId) != null
        }
    }

    private var nextPrune = 0L
    fun recordDedup(c: Context, fp: String, itemId: String, nowMillis: Long) {
        if (fp.isBlank()) return
        db(c).execSQL(
            "INSERT OR REPLACE INTO dedup_log(fp, item_id, created_at) VALUES(?,?,?)",
            arrayOf(fp, itemId, nowMillis)
        )
        if (nowMillis < nextPrune) return
        nextPrune = nowMillis + 86_400_000L
        val cutoff = nowMillis - 14L * 24 * 60 * 60 * 1000L
        db(c).delete("dedup_log", "created_at < ?", arrayOf(cutoff.toString()))
    }

    fun upsertPendingBatch(c: Context, batch: NoticeBatch) {
        val key = batch.groupName.trim().lowercase()
        val payload = JSONObject()
            .put("groupName", batch.groupName)
            .put("senderName", batch.senderName)
            .put("parts", Timeline.encode(batch))
            .put("textSnippets", JSONArray(batch.textSnippets))
            .put("imagePaths", JSONArray(batch.imagePaths))
            .put("imageHashes", JSONArray(batch.imageHashes))
            .put("firstTimestamp", batch.firstTimestamp)
            .put("lastTimestamp", batch.lastTimestamp)
            .toString()
        val dueAt = batch.lastTimestamp + NoticeReliability.QUEUE_FLUSH_DELAY_MS
        db(c).execSQL(
            "INSERT OR REPLACE INTO pending_queue(id, group_name, sender, payload, first_ts, last_ts, due_at) VALUES(?,?,?,?,?,?,?)",
            arrayOf(key, batch.groupName, batch.senderName, payload, batch.firstTimestamp, batch.lastTimestamp, dueAt)
        )
    }

    fun removePendingBatch(c: Context, groupName: String) {
        val key = groupName.trim().lowercase()
        db(c).delete("pending_queue", "id=?", arrayOf(key))
    }

    fun pendingQueueCount(c: Context): Int {
        db(c).rawQuery("SELECT COUNT(*) FROM pending_queue", null).use {
            return if (it.moveToFirst()) it.getInt(0) else 0
        }
    }

    // Persist item, dedup marker and dequeue as one unit. A failed write
    // leaves the pending record available to the next recovery pass.
    fun commitPending(c: Context, batch: NoticeBatch) {
        val database = db(c)
        database.beginTransaction()
        try {
            removePendingBatch(c, batch.groupName)
            commitNoticeBatch(c,batch)
            database.setTransactionSuccessful()
        } finally {
            database.endTransaction()
        }
    }

    fun flushPendingQueue(c: Context, forceAll: Boolean = false): Int {
        val now = System.currentTimeMillis()
        val dueRows = mutableListOf<Pair<String, NoticeBatch>>()
        val sql = if (forceAll) {
            "SELECT id, payload FROM pending_queue ORDER BY first_ts ASC"
        } else {
            "SELECT id, payload FROM pending_queue WHERE due_at <= ? ORDER BY first_ts ASC"
        }
        val args = if (forceAll) null else arrayOf(now.toString())
        db(c).rawQuery(sql, args).use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                val obj = runCatching { JSONObject(cursor.getString(1)) }.getOrNull() ?: continue
                val texts = mutableListOf<String>()
                obj.optJSONArray("textSnippets")?.let { arr ->
                    for (i in 0 until arr.length()) texts.add(arr.optString(i))
                }
                val imgs = mutableListOf<String>()
                obj.optJSONArray("imagePaths")?.let { arr ->
                    for (i in 0 until arr.length()) imgs.add(arr.optString(i))
                }
                val hashes = mutableListOf<String>()
                obj.optJSONArray("imageHashes")?.let { arr ->
                    for (i in 0 until arr.length()) hashes.add(arr.optString(i))
                }
                dueRows.add(
                    id to NoticeBatch(
                        groupName = obj.optString("groupName"),
                        senderName = obj.optString("senderName"),
                        textSnippets = texts,
                        imagePaths = imgs,
                        firstTimestamp = obj.optLong("firstTimestamp", now),
                        lastTimestamp = obj.optLong("lastTimestamp", now),
                        imageHashes = hashes,
                        parts = Timeline.decode(obj.optJSONArray("parts"))
                    )
                )
            }
        }
        var flushed = 0
        for ((_, batch) in dueRows) {
            if (runCatching { commitPending(c, batch) }.isSuccess) flushed++
        }
        if (flushed > 0) {
            prefs(c).edit().putInt("lastFlushCount", flushed).apply()
        }
        return flushed
    }

    fun parse(raw: String): JSONObject {
        require(raw.isNotBlank() && raw.length <= 32000)
        val now = System.currentTimeMillis()
        val zone = java.time.ZoneId.systemDefault()
        val today = java.time.Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        val a = NoticePlan.analyzeOffline(raw, today = today, zone = zone)
        val obj = JSONObject()
            .put("id", UUID.randomUUID().toString())
            .put("raw", raw)
            .put("name", a.title)
            .put("place", a.location)
            .put("note", a.summary)
            .put("at", a.startTimeMillis.takeIf { it > 0 } ?: now)
            .put("timed", a.startTimeMillis > 0 && a.hasClock)
            .put("created", now)
            .put("tag", a.suggestedCategory)
            .put("source", "本地规则")
            .put("images", JSONArray())
            .put("timeKind", a.timeKind)
            .put("confidence", a.confidence)
            .put("needsConfirm", a.needsConfirmation)
            .put("confirmReason", a.confirmReason)
            .put("isChitchat", a.isChitchat)
        if (a.endTimeMillis > a.startTimeMillis && a.startTimeMillis > 0) {
            obj.put("endAt", a.endTimeMillis)
        }
        if (a.deadlineMillis > 0L) {
            obj.put("deadlineAt", a.deadlineMillis)
        }
        if (a.eventStartMillis > 0L) {
            obj.put("eventAt", a.eventStartMillis)
        }
        if (a.registrationInfo.isNotEmpty()) {
            obj.put("registration", a.registrationInfo)
        }
        return NoticePlan.describe(obj)
    }

    fun isListenerPermissionGranted(c: Context): Boolean {
        val enabled = Settings.Secure.getString(c.contentResolver, "enabled_notification_listeners")
        return NoticeReliability.isEnabledListenerListContaining(
            enabled,
            c.packageName,
            CampusListener::class.java.name
        )
    }

    fun buildDiagnosticsJson(c: Context): JSONObject {
        val prefs = prefs(c)
        val target = prefs.getString("target", "").orEmpty()
        val granted = isListenerPermissionGranted(c)
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        val notificationsEnabled = if (Build.VERSION.SDK_INT >= 24) nm?.areNotificationsEnabled() != false else true
        val pm = c.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val ignoringBattery = pm?.isIgnoringBatteryOptimizations(c.packageName) == true
        val queueCount = pendingQueueCount(c)
        val snapshot = ListenerHealthSnapshot(
            target = target,
            permissionGranted = granted,
            serviceConnected = connected,
            notificationsEnabled = notificationsEnabled,
            ignoringBatteryOptimizations = ignoringBattery,
            pendingQueueCount = queueCount,
            lastConnectedAt = prefs.getLong("lastConnectedAt", 0L),
            lastDisconnectedAt = prefs.getLong("lastDisconnectedAt", 0L),
            lastNotificationAt = prefs.getLong("lastNotificationAt", 0L),
            reconnectCount = prefs.getInt("reconnectCount", 0)
        )
        return JSONObject()
            .put("permissionGranted", snapshot.permissionGranted)
            .put("connected", snapshot.serviceConnected)
            .put("statusCode", snapshot.statusCode)
            .put("statusLabel", snapshot.statusLabel)
            .put("notificationsEnabled", snapshot.notificationsEnabled)
            .put("ignoringBattery", snapshot.ignoringBatteryOptimizations)
            .put("isHyperOs", NoticeReliability.isHyperOsOrMiui(Build.MANUFACTURER, Build.BRAND, Build.DISPLAY))
            .put("pendingQueueCount", snapshot.pendingQueueCount)
            .put("lastConnectedAt", snapshot.lastConnectedAt)
            .put("lastDisconnectedAt", snapshot.lastDisconnectedAt)
            .put("lastNotificationAt", snapshot.lastNotificationAt)
            .put("reconnectCount", snapshot.reconnectCount)
            .also { ReminderHealth.describe(c,it) }
            .put("exactAlarmAllowed", ReminderScheduler.canScheduleExactAlarms(c))
    }

    fun stateJson(c: Context, full: Boolean = true, snapshot: List<JSONObject>? = null): JSONObject {
        val prefs = prefs(c)
        val themeMode = prefs.getString("themeMode", null)
            ?: if (prefs.getBoolean("dark", false)) "dark" else "system"
        val state = JSONObject()
            .put("terms", StudyStore.read(db(c)))
            .put("courseLead",prefs.getInt(CourseSchedule.LEAD,-1))
            .put("courseDue",prefs.getLong(CourseSchedule.DUE,0L))
            .put("courseMode",prefs.getString("courseMode","off"))
            .put("courseAllowed",ReminderHealth.allowed(c))
            .put("target", prefs.getString("target", ""))
            .put("auto", prefs.getBoolean("auto", false))
            .put("connected", connected)
            .put("dark", prefs.getBoolean("dark", false))
            .put("themeMode", themeMode)
            .put("pureBlack", prefs.getBoolean("pureBlack", false))
            .put("seedColor", prefs.getInt("seedColor", 0xFF0574F9.toInt()))
            .put("colorStyle", prefs.getString("colorStyle", "vivid"))
            .put("tabAnim", prefs.getString("tabAnim", "slide"))
            .put("textScaleCustom", prefs.getBoolean("textScaleCustom", false))
            .put("textScalePct", prefs.getInt("textScalePct", 100))
            .put("haptics", prefs.getBoolean("haptics", true))
            .put("reduceMotion", prefs.getBoolean("reduceMotion", false))
            .put("quality", prefs.getInt("quality", 2))
            .put("wall",prefs.getString("wall","none"))
            .put("wallPath",prefs.getString("wallPath",""))
            .put("wallX",prefs.getFloat("wallX",.5f).toDouble())
            .put("wallY",prefs.getFloat("wallY",.5f).toDouble())
            .put("wallZoom",prefs.getFloat("wallZoom",1f).toDouble())
            .put("canShareApk", PackageExchange.shareable(c))
            .put("preset",Personal.available(c))
            .put("shared",Personal.shared(c))
            .put("autoAi", AutoExtract.state(c))
            .put("manualUsage", ManualUsage.state(c))
            .put("hasSavedCustom",Personal.hasSavedCustom(c))
            .put("savedCustomModel",Personal.savedCustomModel(c))
            .put("model", prefs.getString("model", Personal.MODEL))
            .put("endpoint", prefs.getString("endpoint", Personal.ENDPOINT))
            .put("apiKey", Personal.read(c))
            .put("remindEnabled", prefs.getBoolean("remindEnabled", true))
            .put("remindMinutes", prefs.getInt("remindMinutes", 30))
            .put("remindAllDayHour", prefs.getInt("remindAllDayHour", 8))
            .put("remindAllDayMinute", prefs.getInt("remindAllDayMinute", 30))
            .put("diagnostics", buildDiagnosticsJson(c))
        if (full) {
            state.put("trash", TrashStore.list(c))
            val items = snapshot ?: loadAllItems(c)
            val legacy = items.filter { it.optBoolean("inbox") && !it.has("category") && it.optString("raw").isNotBlank() }
            if(legacy.isNotEmpty()) {
                val database=db(c)
                database.beginTransaction()
                try {
                    for(item in legacy) {
                        if(runCatching { NoticePlan.describe(item) }.isFailure) continue
                        database.execSQL("UPDATE items SET data=? WHERE id=?",arrayOf(item.toString(),item.getString("id")))
                    }
                    database.setTransactionSuccessful()
                } finally { database.endTransaction() }
            }
            state.put("items", JSONArray(items))
            state.put("showGuide", items.isEmpty() && !prefs.getBoolean("guideSeen95",false) &&
                c.packageManager.getPackageInfo(c.packageName,0).let { it.firstInstallTime == it.lastUpdateTime })
        }
        WidgetSettings.read(prefs,state)
        if (full) pendingWidgetAction.getAndSet(null)?.let { state.put("widgetAction",it) }
        val openId = pendingOpenTaskId
        if (!openId.isNullOrBlank()) {
            state.put("openTaskId", openId)
            pendingOpenTaskId = null
        }
        return state
    }

    fun state(c: Context): String = stateJson(c).toString()

    private fun legacyTargets(c: Context): List<JSONObject> =
        loadAllItems(c) + TrashStore.ids(c).map { JSONObject().put("id", it) }

    fun previewLegacyImport(c: Context, rawJson: String): JSONObject {
        if (PrismBackup.matches(rawJson)) return PrismBackup.preview(c, rawJson)
        val plan = LegacyStorageBridge.planImport(rawJson, legacyTargets(c))
        return plan.toPreviewJson()
    }

    fun commitLegacyImport(c: Context, rawJson: String): String {
        if (PrismBackup.matches(rawJson)) return PrismBackup.commit(c, rawJson)
        val plan = LegacyStorageBridge.planImport(rawJson, legacyTargets(c))
        val database = db(c)
        database.beginTransaction()
        try {
            for (record in plan.records) {
                val obj = LegacyStorageBridge.recordToJson(record)
                database.execSQL(
                    "INSERT INTO items VALUES(?,?)",
                    arrayOf(obj.getString("id"), obj.toString())
                )
            }
            database.setTransactionSuccessful()
        } finally {
            database.endTransaction()
        }
        PrismWidgets.refresh(c)
        ReminderScheduler.syncAll(c)
        return stateJson(c).put("importReport", plan.toPreviewJson()).toString()
    }

    fun buildCalendarIntent(rawJson: String): Intent {
        val j = JSONObject(rawJson)
        val spec = CalendarIntentSpec.fromItem(
            name = j.optString("name"),
            note = j.optString("note"),
            raw = j.optString("raw"),
            place = j.optString("place"),
            group = j.optString("group"),
            atMillis = j.optLong("at", System.currentTimeMillis()),
            endAtMillis = j.optLong("endAt", 0L),
            timed = j.optBoolean("timed", false)
        )
        return Intent(Intent.ACTION_INSERT).apply {
            data = CalendarContract.Events.CONTENT_URI
            putExtra(CalendarContract.Events.TITLE, spec.title)
            if (spec.description.isNotEmpty()) {
                putExtra(CalendarContract.Events.DESCRIPTION, spec.description)
            }
            if (spec.location.isNotEmpty()) {
                putExtra(CalendarContract.Events.EVENT_LOCATION, spec.location)
            }
            if (spec.allDay) {
                putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, true)
            }
            putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, spec.beginMillis)
            putExtra(CalendarContract.EXTRA_EVENT_END_TIME, spec.endMillis)
        }
    }

    private fun mergedPaths(existing: List<String>, batch: NoticeBatch): List<String> {
        if (batch.imagePaths.isEmpty()) return existing
        val keys = mutableSetOf<String>()
        return (existing + batch.imagePaths).distinct().filter { path ->
            val key = runCatching {
                val digest = java.security.MessageDigest.getInstance("SHA-256")
                java.io.File(path).inputStream().buffered().use { stream ->
                    val buffer = ByteArray(16384)
                    while (true) {
                        val count = stream.read(buffer)
                        if (count < 0) break
                        digest.update(buffer, 0, count)
                    }
                }
                android.util.Base64.encodeToString(digest.digest(), android.util.Base64.NO_WRAP)
            }.getOrDefault(path)
            keys.add(key)
        }.take(NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM)
    }

    private fun shouldAutoActivate(prefs: SharedPreferences, parsed: JSONObject): Boolean {
        if (parsed.optBoolean("reviewOnly")) return false
        // Wait for the next fragment instead of locking a vague evening event to 09:00.
        if (!parsed.optBoolean("timed") && parsed.optString("timeKind") == "event" &&
            Regex("明晚|今晚|明早|早上|上午|中午|下午|傍晚|晚上|晚间|凌晨").containsMatchIn(parsed.optString("raw"))) return false
        if (!prefs.getBoolean("auto", false)) return false
        if (parsed.optBoolean("isChitchat", false)) return false
        if (parsed.optBoolean("needsConfirm", false)) return false
        if (parsed.optInt("confidence", 0) < 65) return false
        if (parsed.optString("timeKind", "unknown") == "unknown") return false
        return true
    }

    // Only compare new listener revisions, never historical imports or manual edits.
    private fun checkForward(c: Context, item: JSONObject) {
        item.remove("forwardOf")
        item.remove("forwardRev")
        item.remove("forwardExact")
        if (item.optBoolean("linked") || item.has("proposal") || item.optBoolean("quiet")) return
        val original = runCatching { ForwardMatcher.find(c, item) }.getOrNull() ?: return
        item.put("forwardOf", original.getString("id"))
            .put("forwardRev", original.optString("threadRev"))
            .put("forwardExact", item.optString("raw").trim() == original.optString("raw").trim()
                && imageList(item).isEmpty() && imageList(original).isEmpty())
            .put("active", false)
    }

    fun commitNoticeBatch(c: Context, b: NoticeBatch) {
        val prefs = prefs(c)
        val target = prefs.getString("target", "").orEmpty().trim()
        if (!NoticeTargetMatcher.matchesAny(b.groupName, target)) {
            NoticeMediaStore.deleteUnreferenced(c, b.imagePaths, allReferencedImages(c) + pendingImages(c))
            return
        }
        val (files, lines) = b.textSnippets.partition(NoticeAttachmentFilter::isGroupFile)
        val raw = (lines + files).joinToString("\n").take(32000).trim()
        if (raw.isBlank() && b.imagePaths.isEmpty()) return

        val now = b.lastTimestamp.takeIf { it > 0L } ?: System.currentTimeMillis()
        val contentFp = NoticeReliability.contentFingerprint(b.groupName, b.senderName, raw, b.imageHashes)
        // Distinct bare group-file uploads share the same placeholder. Exact event replays are filtered upstream.
        if (!NoticeAttachmentFilter.isBareGroupFile(raw) && isDedupSeen(c, contentFp, now)) {
            NoticeMediaStore.deleteUnreferenced(c, b.imagePaths, allReferencedImages(c) + pendingImages(c))
            return
        }

        val isChange = NoticePlan.isChange(raw)
        val incoming = TopicIncoming(
            group = b.groupName,
            sender = b.senderName,
            raw = raw,
            firstTimestamp = b.firstTimestamp,
            lastTimestamp = b.lastTimestamp,
            textCount = b.textSnippets.size,
            imageCount = b.imagePaths.size,
            supplementary = b.supplementary,
            isChangeNotice = isChange
        )
        val matched = findRecentInboxItem(c, b.groupName, b.senderName, incoming)
        if (matched != null) {
            val (recentCandidate, topicMatch) = matched
            val mergeMode = topicMatch.mode
            val history = Timeline.entries(recentCandidate) + Timeline.incoming(b)
            val existingImages = imageList(recentCandidate)
            if (!isChange && mergeMode == DelayedMergeMode.APPEND_TO_EXISTING &&
                recentCandidate.optString("raw").length + raw.length < 32000 &&
                existingImages.size + b.imagePaths.size <= NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM &&
                history.size <= 64
            ) {
                val mergedImages = mergedPaths(existingImages, b)
                val unusedImages = b.imagePaths.filter { it !in mergedImages }
                val wasPending = !recentCandidate.optBoolean("active") && !recentCandidate.optBoolean("linked")
                val existingRaw = recentCandidate.optString("raw")
                val combinedRaw = if (raw.isNotBlank() && raw != "[图片]" && !existingRaw.contains(raw)) {
                    val base = existingRaw.takeUnless { it == "[图片]" }.orEmpty()
                    val mergedLines = (base.lines() + raw.lines()).filter { it.isNotBlank() }
                    val (allFiles, allBody) = mergedLines.partition(NoticeAttachmentFilter::isGroupFile)
                    (allBody + allFiles).joinToString("\n").take(32000)
                } else {
                    existingRaw
                }
                if (combinedRaw.isNotBlank()) recentCandidate.put("raw", combinedRaw)
                if (combinedRaw != existingRaw && !recentCandidate.optBoolean("linked") &&
                    !recentCandidate.optBoolean("active") && raw.isNotBlank() && !NoticeAttachmentFilter.isMentionOnly(raw)) {
                    // Never retain suggestions derived from an older message revision.
                    if (recentCandidate.optString("source") == "自动 AI")
                        recentCandidate.put("source","本地规则")
                    for (key in listOf("aiSteps","autoAi","autoAiHash")) recentCandidate.remove(key)
                }
                if (recentCandidate.optString("sender").isBlank() && b.senderName.isNotBlank()) {
                    recentCandidate.put("sender", b.senderName)
                }
                val substantiveIncoming = raw.isNotBlank() && raw != "[图片]" && !NoticeAttachmentFilter.isMentionOnly(raw)
                if (existingRaw == "[图片]" && mergedImages.isNotEmpty() && raw.isBlank()) {
                    recentCandidate.put("note", "收到 ${mergedImages.size} 张通知附图")
                } else if (substantiveIncoming) {
                    val existingNote = recentCandidate.optString("note")
                    if (!existingNote.contains(raw)) {
                        recentCandidate.put(
                            "note",
                            listOf(existingNote, raw).filter { it.isNotBlank() }.joinToString("\n").take(4000)
                        )
                    }
                    // Fill missing location or registration without overwriting existing/manual edits.
                    val reParsed = RuleBasedAnalyzer.analyze(combinedRaw)
                    val curPlace = recentCandidate.optString("place").trim()
                    if ((curPlace.isBlank() || curPlace == "未指定地点") && reParsed.location.isNotBlank()) {
                        recentCandidate.put("place", reParsed.location)
                    }
                    if (recentCandidate.optString("registration").isBlank() && reParsed.registrationInfo.isNotBlank()) {
                        recentCandidate.put("registration", reParsed.registrationInfo)
                    }
                }
                if (!recentCandidate.optBoolean("active") && !recentCandidate.optBoolean("linked") &&
                    substantiveIncoming && !NoticeAttachmentFilter.isGroupFile(raw)
                ) {
                    val fresh = parse(combinedRaw)
                    fresh.put("name", TopicMatcher.pickBestTitle(combinedRaw, fresh.optString("name")))
                    for (key in listOf("name", "note", "timeKind", "confidence", "needsConfirm", "confirmReason", "isChitchat",
                        "deadlineAt", "eventAt", "endAt", "timed", "at", "tag", "place", "registration")) {
                        if (fresh.has(key)) recentCandidate.put(key, fresh.get(key)) else recentCandidate.remove(key)
                    }
                    if (shouldAutoActivate(prefs, fresh)) {
                        recentCandidate.put("active", true)
                    }
                }
                // High-confidence same-topic followup safely updates matching linked child task without overwriting manual edits.
                if (recentCandidate.optBoolean("linked") && topicMatch.highConfidenceTopicMatch &&
                    (substantiveIncoming || b.imagePaths.isNotEmpty())
                ) {
                    val steps = recentCandidate.optJSONArray("steps")
                    if (steps != null && steps.length() > 0) {
                        val activeChildren = LinkedHashMap<String, JSONObject>()
                        val summaries = mutableListOf<Pair<String, String>>()
                        for (i in 0 until steps.length().coerceAtMost(12)) {
                            val stepId = steps.optJSONObject(i)?.optString("id").orEmpty()
                            if (stepId.isBlank()) continue
                            val child = findItem(c, stepId) ?: continue
                            if (!child.optBoolean("active") || child.optBoolean("done") || child.optBoolean("cancelled")) continue
                            activeChildren[stepId] = child
                            summaries.add(stepId to "${child.optString("name")}\n${child.optString("raw")}")
                        }
                        val targetChildId = TopicMatcher.selectBestLinkedStep(summaries, raw)
                        val child = targetChildId?.let { activeChildren[it] }
                        if (child != null) {
                            if (substantiveIncoming) {
                                val childNote = child.optString("note")
                                if (!childNote.contains(raw)) {
                                    child.put("note", listOf(childNote, raw).filter { it.isNotBlank() }.joinToString("\n").take(4000))
                                }
                                val followAnalysis = RuleBasedAnalyzer.analyze(raw)
                                val childPlace = child.optString("place").trim()
                                if ((childPlace.isBlank() || childPlace == "未指定地点") && followAnalysis.location.isNotBlank()) {
                                    child.put("place", followAnalysis.location)
                                }
                                if (child.optString("registration").isBlank() && followAnalysis.registrationInfo.isNotBlank()) {
                                    child.put("registration", followAnalysis.registrationInfo)
                                }
                            }
                            if (b.imagePaths.isNotEmpty()) {
                                val childMergedImages = mergedPaths(imageList(child), b)
                                child.put("images", JSONArray(childMergedImages))
                            }
                            child.put("updated", b.lastTimestamp)
                            save(c, child)
                        }
                    }
                }
                recentCandidate.put("images", JSONArray(mergedImages))
                recentCandidate.put("updated", b.lastTimestamp)
                Timeline.attach(recentCandidate, history)
                if (wasPending) checkForward(c, recentCandidate)
                save(c, recentCandidate)
                recordDedup(c, contentFp, recentCandidate.getString("id"), now)
                prefs.edit().putLong("lastNotificationAt", now).apply()
                if (unusedImages.isNotEmpty()) {
                    NoticeMediaStore.deleteUnreferenced(c, unusedImages, allReferencedImages(c) + pendingImages(c))
                }
                signal()
                runCatching { AutoExtract.enqueue(c, JSONObject(recentCandidate.toString())) }
                return
            }
            if (!recentCandidate.optBoolean("active") && !recentCandidate.optBoolean("linked") &&
                (mergeMode == DelayedMergeMode.HYDRATE_IMAGE_PLACEHOLDER ||
                    mergeMode == DelayedMergeMode.HYDRATE_GROUP_FILE ||
                    mergeMode == DelayedMergeMode.HYDRATE_OPENER) &&
                raw.isNotBlank() &&
                existingImages.size + b.imagePaths.size <= NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM &&
                history.size <= 64
            ) {
                val mergedImages = mergedPaths(existingImages, b)
                val unusedImages = b.imagePaths.filter { it !in mergedImages }
                val existingRaw = recentCandidate.optString("raw")
                val hydratedRaw = when (mergeMode) {
                    DelayedMergeMode.HYDRATE_GROUP_FILE ->
                        if (!raw.contains(existingRaw)) (raw + "\n" + existingRaw).take(32000) else raw
                    DelayedMergeMode.HYDRATE_OPENER ->
                        if (!raw.contains(existingRaw)) (existingRaw + "\n" + raw).take(32000) else raw
                    else -> raw
                }
                val parsed = parse(hydratedRaw)
                parsed.put("name", TopicMatcher.pickBestTitle(hydratedRaw, parsed.optString("name")))
                val autoActive = recentCandidate.optBoolean("active", false) || shouldAutoActivate(prefs, parsed)
                parsed
                    .put("id", recentCandidate.getString("id"))
                    .put("group", b.groupName)
                    .put("sender", recentCandidate.optString("sender").ifBlank { b.senderName })
                    .put("created", recentCandidate.optLong("created", b.firstTimestamp))
                    .put("updated", b.lastTimestamp)
                    .put("inbox", true)
                    .put("active", autoActive)
                    .put("done", recentCandidate.optBoolean("done", false))
                    .put("images", JSONArray(mergedImages))
                Timeline.attach(parsed, history)
                checkForward(c, parsed)
                save(c, parsed)
                recordDedup(c, contentFp, parsed.getString("id"), now)
                prefs.edit().putLong("lastNotificationAt", now).apply()
                if (unusedImages.isNotEmpty()) {
                    NoticeMediaStore.deleteUnreferenced(c, unusedImages, allReferencedImages(c) + pendingImages(c))
                }
                signal()
                runCatching { AutoExtract.enqueue(c, JSONObject(parsed.toString())) }
                return
            }
        }

        val item = if (raw.isBlank()) {
            JSONObject()
                .put("id", UUID.randomUUID().toString())
                .put("raw", "[图片]")
                .put("name", "【图片通知】")
                .put("place", "")
                .put("note", "收到 ${b.imagePaths.size} 张通知附图")
                .put("at", b.firstTimestamp)
                .put("timed", false)
                .put("created", b.firstTimestamp)
                .put("updated", b.lastTimestamp)
                .put("tag", "事务通知")
                .put("source", "本地附图")
                .put("group", b.groupName)
                .put("sender", b.senderName)
                .put("inbox", true)
                .put("active", false)
                .put("timeKind", "unknown")
                .put("confidence", 40)
                .put("needsConfirm", true)
                .put("confirmReason", "仅包含附图，请查看图片后手动确认待办")
                .put("isChitchat", false)
                .put("images", JSONArray(b.imagePaths.take(NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM)))
        } else {
            val parsed = parse(raw)
            parsed.put("name", TopicMatcher.pickBestTitle(raw, parsed.optString("name")))
            parsed
                .put("group", b.groupName)
                .put("sender", b.senderName)
                .put("created", b.firstTimestamp)
                .put("updated", b.lastTimestamp)
                .put("inbox", true)
                .put("active", shouldAutoActivate(prefs, parsed))
                .put("images", JSONArray(b.imagePaths.take(NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM)))
        }
        Timeline.attach(item, Timeline.incoming(b))
        checkForward(c, item)
        save(c, item)
        recordDedup(c, contentFp, item.getString("id"), now)
        prefs.edit().putLong("lastNotificationAt", now).apply()
        signal()
        runCatching { AutoExtract.enqueue(c, JSONObject(item.toString())) }
    }

    private fun findRecentInboxItem(
        c: Context,
        groupName: String,
        sender: String,
        incoming: TopicIncoming
    ): Pair<JSONObject, TopicMatch>? {
        val byId = LinkedHashMap<String, JSONObject>()
        val candidates = mutableListOf<TopicCandidate>()
        // Bounded newest-first scan to avoid unbounded full-table queries.
        db(c).rawQuery(
            "SELECT data FROM items WHERE instr(data, ?) > 0 ORDER BY rowid DESC LIMIT 60",
            arrayOf(JSONObject.quote(groupName))
        ).use { rows ->
            while (rows.moveToNext()) {
                val item = decodeItem(rows.getString(0)) ?: continue
                if (!item.optBoolean("inbox", false) || item.optBoolean("archived")) continue
                if (!item.optString("group").equals(groupName, ignoreCase = true)) continue
                val itemSender = item.optString("sender")
                if (sender.isNotBlank() && itemSender.isNotBlank() && itemSender != sender) continue
                if (NoticeAttachmentFilter.isAside(item.optString("raw"))) continue
                val id = item.getString("id")
                byId[id] = item
                val manuallyArranged = item.optBoolean("manualArrange", false) ||
                    (item.optBoolean("arranged", false) && !item.optBoolean("linked", false))
                candidates.add(
                    TopicCandidate(
                        id = id,
                        group = item.optString("group"),
                        sender = itemSender,
                        name = item.optString("name"),
                        raw = item.optString("raw"),
                        updatedAt = item.optLong("updated", item.optLong("created", 0L)),
                        imageCount = imageList(item).size,
                        timelineCount = Timeline.entries(item).size,
                        active = item.optBoolean("active", false),
                        done = item.optBoolean("done", false),
                        cancelled = item.optBoolean("cancelled", false),
                        archived = item.optBoolean("archived", false),
                        linked = item.optBoolean("linked", false),
                        manuallyArranged = manuallyArranged,
                        resolved = item.has("resolved"),
                        isChangeNotice = item.optString("category") == "变更通知" || item.has("proposal")
                    )
                )
            }
        }
        if (candidates.isEmpty()) return null
        val match = TopicMatcher.selectBestCandidate(candidates, incoming) ?: return null
        val chosen = byId[match.candidateId] ?: return null
        return chosen to match
    }
}

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQ_EXPORT_FILE = 3033
        private const val REQ_IMPORT_FILE = 3031
        private const val REQ_POST_NOTIF = 3032
    }

    private var restored = false
    private var channel: MethodChannel? = null
    private var wallReply: MethodChannel.Result? = null
    private var pendingExportReply: MethodChannel.Result? = null
    private var pendingImportReply: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureOpenTaskIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (captureOpenTaskIntent(intent)) {
            Store.signal()
        }
    }

    private fun captureOpenTaskIntent(intent: Intent?): Boolean {
        val widgetAction = intent?.getStringExtra("widgetAction")
        if (widgetAction in listOf("home","add","settings","study") && intent?.hasExtra("openTaskId") != true) {
            Store.pendingWidgetAction.set(widgetAction)
            intent?.removeExtra("widgetAction")
            return true
        }
        val openId = intent?.getStringExtra("openTaskId")
        if (!openId.isNullOrBlank()) {
            Store.pendingOpenTaskId = openId
            intent.removeExtra("openTaskId")
            return true
        }
        return false
    }

    // The host context is attached after Activity construction.
    private val exchange by lazy { PackageExchange(this) }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        val bridge = MethodChannel(engine.dartExecutor.binaryMessenger, "campus/data")
        channel = bridge
        Store.screen = bridge
        bridge.setMethodCallHandler { call, reply ->
            if (exchange.handle(call.method,call.arguments as? String,reply)) return@setMethodCallHandler
            if (call.method == "pinWidget") {
                val requested = runCatching { PrismWidgets.pin(this,call.arguments as? String ?: "") }.getOrDefault(false)
                reply.success(JSONObject().put("requested",requested).toString())
                return@setMethodCallHandler
            }
            if (call.method in setOf("pickWall","pickWidgetPhoto","pickSchedule")) {
                if(wallReply!=null){reply.error("busy","请完成上一次选择",null);return@setMethodCallHandler}
                wallReply=reply
                try {startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    type="image/*";addCategory(Intent.CATEGORY_OPENABLE)
                },when(call.method) { "pickWall" -> 3040; "pickSchedule" -> 3042; else -> 3041 })}catch(_:Exception){wallReply=null;reply.error("wall","无法打开图片选择器",null)}
                return@setMethodCallHandler
            }
            if (call.method == "access") {
                try {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    reply.success(null)
                } catch (_: ActivityNotFoundException) {
                    reply.error("settings", "系统未提供通知使用权入口", null)
                }
                return@setMethodCallHandler
            }
            if (call.method == "openAppSettings") {
                try {
                    startActivity(
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.fromParts("package", packageName, null)
                        }
                    )
                    reply.success(JSONObject().put("opened", true).toString())
                } catch (_: Exception) {
                    reply.error("settings", "无法打开应用详情设置", null)
                }
                return@setMethodCallHandler
            }
            if (call.method == "openBatterySettings") {
                try {
                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    reply.success(JSONObject().put("opened", true).toString())
                } catch (_: Exception) {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.fromParts("package", packageName, null)
                            }
                        )
                        reply.success(JSONObject().put("opened", true).toString())
                    } catch (_: Exception) {
                        reply.error("settings", "无法打开电池优化设置，请在系统设置中手动查找", null)
                    }
                }
                return@setMethodCallHandler
            }
            if (call.method == "openExactSettings" || call.method == "openReminderChannel") {
                val intent = if (call.method == "openReminderChannel") {
                    ReminderScheduler.ensureChannel(this)
                    Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE,packageName)
                        .putExtra(Settings.EXTRA_CHANNEL_ID,ReminderScheduler.CHANNEL_ID)
                } else {
                    Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName"))
                }
                try {
                    startActivity(intent)
                    reply.success("{}")
                } catch (_: Exception) {
                    reply.error("settings","无法打开此页面，请在系统设置中搜索对应权限",null)
                }
                return@setMethodCallHandler
            }
            if (call.method == "openNotificationSettings") {
                try {
                    val intent = if (Build.VERSION.SDK_INT >= 26) {
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                            putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        }
                    } else {
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.fromParts("package", packageName, null)
                        }
                    }
                    startActivity(intent)
                    reply.success(JSONObject().put("opened", true).toString())
                } catch (_: Exception) {
                    reply.error("settings", "无法打开系统通知设置", null)
                }
                return@setMethodCallHandler
            }
            if (call.method == "requestNotificationPermission") {
                if (Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIF)
                }
                reply.success(JSONObject().put("requested", true).toString())
                return@setMethodCallHandler
            }
            if (call.method == "calendar") {
                try {
                    val arg = call.arguments as? String ?: ""
                    startActivity(Store.buildCalendarIntent(arg))
                    reply.success(JSONObject().put("opened", true).toString())
                } catch (_: ActivityNotFoundException) {
                    reply.error("calendar", "系统未找到可用的日历应用", null)
                } catch (_: Exception) {
                    reply.error("calendar", "无法打开系统日历界面", null)
                }
                return@setMethodCallHandler
            }
            if (call.method == "exportBackup") {
                if (pendingExportReply != null || pendingImportReply != null) {
                    reply.error("export", "请先完成当前文件操作", null)
                    return@setMethodCallHandler
                }
                pendingExportReply = reply
                try {
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/json")
                        .putExtra(Intent.EXTRA_TITLE, "CampusPrism-" + java.time.LocalDate.now() + ".json")
                    startActivityForResult(intent, REQ_EXPORT_FILE)
                } catch (_: Exception) {
                    pendingExportReply = null
                    reply.error("export", "无法打开系统文件选择器", null)
                }
                return@setMethodCallHandler
            }
            if (call.method == "pickImportFile") {
                if (pendingImportReply != null || pendingExportReply != null) {
                    reply.error("import", "已有文件选择窗口打开，请先完成操作", null)
                    return@setMethodCallHandler
                }
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf(
                                "application/json",
                                "text/plain",
                                "application/octet-stream",
                                "application/x-sqlite3",
                                "application/vnd.sqlite3"
                            )
                        )
                    }
                    pendingImportReply = reply
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_IMPORT_FILE)
                } catch (_: ActivityNotFoundException) {
                    pendingImportReply = null
                    reply.error("import", "系统未提供文件选择器，请改用粘贴 JSON 导入", null)
                } catch (_: Exception) {
                    pendingImportReply = null
                    reply.error("import", "无法打开系统文件选择器", null)
                }
                return@setMethodCallHandler
            }
            val c = applicationContext
            Store.worker.execute {
                try {
                    val arg = call.arguments as? String? ?: ""
                    val result = when (call.method) {
                        "guideSeen" -> { Store.prefs(c).edit().putBoolean("guideSeen95",true).apply(); "{}" }
                        "testReminder" -> {
                            ReminderHealth.test(c)
                            Store.stateJson(c,false).toString()
                        }
                        "repairReminders" -> {
                            ReminderScheduler.syncAll(c,restoreOnly = true)
                            Store.stateJson(c,false).toString()
                        }
                        "parse" -> Store.parse(arg).toString()
                        "state" -> {
                            Store.flushPendingQueue(c, forceAll = !restored && !Store.connected)
                            // The serial worker owns both reads. Reuse the task snapshot
                            // for the initial frame without caching it across mutations.
                            val items = if (!restored || ReminderHealth.needsRefresh(c)) {
                                if (!restored) AutoExtract.resume(c)
                                ReminderScheduler.syncAll(c, restoreOnly = true).also { restored = true }
                            } else null
                            Store.stateJson(c, snapshot = items).toString()
                        }
                        "applyWall" -> {
                            val j=JSONObject(arg)
                            Personal.applyWall(c,j.getString("path"),j.getDouble("x"),j.getDouble("y"),j.getDouble("zoom"))
                            Store.stateJson(c,false).toString()
                        }
                        "discardWall" -> { Personal.discard(c,arg); "{}" }
                        "bulk" -> { Store.bulk(c,JSONObject(arg));Store.state(c) }
                        "autoAi" -> {
                            AutoExtract.configure(c, JSONObject(arg))
                            Store.stateJson(c).toString()
                        }
                        "reserveManual" -> ManualUsage.reserve(c).also { Store.signal() }.toString()
                        "sharedToken" -> Personal.sharedToken(c)
                        "useShared" -> { Personal.useShared(c);Store.stateJson(c,false).toString() }
                        "restoreCustom" -> { Personal.restoreCustom(c);Store.stateJson(c,false).toString() }
                        "plan" -> { NoticePlan.apply(c,JSONObject(arg));Store.state(c) }
                        "arrange" -> {
                            Timeline.arrange(c, JSONObject(arg))
                            Store.state(c)
                        }
                        "courseLead" -> {
                            val lead = arg.toInt()
                            require(lead in listOf(-1,0,5,10,15,30,60))
                            Store.prefs(c).edit().putInt(CourseSchedule.LEAD,lead).apply()
                            CourseSchedule.sync(c)
                            Store.stateJson(c,false).toString()
                        }
                        "study" -> {
                            StudyStore.write(Store.db(c), JSONObject(arg).getJSONArray("terms"))
                            CourseSchedule.sync(c)
                            PrismWidgets.refresh(c)
                            Store.stateJson(c, false).toString()
                        }
                        "savePreview" -> { Store.savePreview(c, JSONObject(arg)); Store.state(c) }
                        "save" -> {
                            val item = JSONObject(arg)
                            val old = Store.findItem(c, item.getString("id"))
                            if (item.has("threadRev") || old?.has("threadRev") == true) {
                                require(old != null && old.optString("threadRev") == item.optString("threadRev")) {
                                    "通知已更新，请重新打开后操作"
                                }
                                Timeline.attach(item, Timeline.entries(old))
                                item.put("threadRev", old.getString("threadRev"))
                            }
                            Store.save(c, item)
                            if (old != null && old.optBoolean("done") != item.optBoolean("done") &&
                                (old.has("nextOccurrence") || Recurrence.enabled(item))) Store.state(c)
                            else Store.stateJson(c, false).put("changedItem",item).toString()
                        }
                        "delete" -> {
                            Store.delete(c, arg)
                            Store.state(c)
                        }
                        "trashRestore" -> { TrashStore.restore(c,arg); Store.state(c) }
                        "trashPurge" -> { TrashStore.purge(c,arg); Store.state(c) }
                        "trashClear" -> { TrashStore.clear(c); Store.state(c) }
                        "flushQueue" -> {
                            val flushed = Store.flushPendingQueue(c, forceAll = true)
                            Store.stateJson(c).put("flushed", flushed).toString()
                        }
                        "rebindListener" -> {
                            if (!Store.isListenerPermissionGranted(c)) {
                                throw IllegalArgumentException("尚未授予系统通知使用权，请先前往系统设置开启")
                            }
                            val prefs = Store.prefs(c)
                            prefs.edit().putInt("reconnectCount", prefs.getInt("reconnectCount", 0) + 1).apply()
                            runCatching {
                                NotificationListenerService.requestRebind(
                                    ComponentName(c, CampusListener::class.java)
                                )
                            }
                            val flushed = Store.flushPendingQueue(c, forceAll = true)
                            Store.stateJson(c).put("flushed", flushed).put("rebindRequested", true).toString()
                        }
                        "importPreview" -> Store.previewLegacyImport(c, arg).toString()
                        "importCommit" -> Store.commitLegacyImport(c, arg)
                        "settings" -> {
                            val j = JSONObject(arg)
                            val prefs = Store.prefs(c)
                            val edit = prefs.edit()
                            val oldPhoto=prefs.getString("widgetPhoto","").orEmpty()
                            val widgetChanged=WidgetSettings.patch(prefs,edit,j)
                            if (j.has("manualLimit")) {
                                val cap = j.getInt("manualLimit")
                                require(cap in listOf(0, 10, 30, 100))
                                edit.putInt("manualLimit",cap)
                            }
                            var reminderChanged = false
                            if(j.has("apiKey")) {
                                val nextKey = j.getString("apiKey")
                                edit.remove("apiKey").putString("protectedKey",Personal.seal(nextKey))
                                if (nextKey.isNotEmpty() || !j.optBoolean("keepSavedCustom", false)) {
                                    Personal.clearSavedCustom(edit)
                                }
                            }
                            else if(j.has("endpoint") && j.getString("endpoint")!=prefs.getString("endpoint",Personal.ENDPOINT))
                                edit.remove("apiKey").remove("protectedKey")
                            for (k in listOf("target", "model", "endpoint", "wall", "themeMode", "colorStyle", "tabAnim")) {
                                if (j.has(k)) {
                                    val v = j.getString(k)
                                    edit.putString(k, v)
                                    if (k == "target") {
                                        val hasAny = NoticeTargetMatcher.parseKeywords(v).isNotEmpty()
                                        edit.putLong("targetSetAt", if (!hasAny) 0L else System.currentTimeMillis())
                                    }
                                    if (k == "themeMode") {
                                        edit.putBoolean("dark", v == "dark")
                                    }
                                }
                            }
                            for (k in listOf("auto", "dark", "remindEnabled", "pureBlack", "textScaleCustom", "haptics", "reduceMotion")) {
                                if (j.has(k)) {
                                    val b = j.getBoolean(k)
                                    edit.putBoolean(k, b)
                                    if (k == "dark" && !j.has("themeMode")) {
                                        edit.putString("themeMode", if (b) "dark" else "light")
                                    }
                                    if (k == "remindEnabled") reminderChanged = true
                                }
                            }
                            for (k in listOf("quality", "remindMinutes", "remindAllDayHour", "remindAllDayMinute", "seedColor", "textScalePct")) {
                                if (j.has(k)) {
                                    edit.putInt(k, j.getInt(k))
                                    if (k.startsWith("remind")) reminderChanged = true
                                }
                            }
                            check(edit.commit())
                            if (widgetChanged) {
                                if (oldPhoto!=prefs.getString("widgetPhoto","")) WidgetSettings.discard(c,oldPhoto)
                                PrismWidgets.refresh(c)
                            }
                            if (j.has("target")) AutoExtract.scopeChanged(c)
                            if (reminderChanged) {
                                ReminderScheduler.syncAll(c)
                            }
                            Store.stateJson(c, false).toString()
                        }
                        else -> error("method")
                    }
                    Store.main.post { reply.success(result) }
                } catch (e: IllegalArgumentException) {
                    val msg = e.message?.takeIf { it.isNotBlank() } ?: "数据格式无效，请检查后重试"
                    Store.main.post { reply.error("invalid", msg, null) }
                } catch (_: Exception) {
                    Store.main.post { reply.error("storage", "处理失败，请检查输入或存储空间", null) }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if(requestCode==PackageExchange.PICK) {
            exchange.picked(if(resultCode==Activity.RESULT_OK) data?.data else null)
            return
        }
        if(requestCode in 3040..3042) {
            val reply=wallReply ?: return
            wallReply=null
            val uri=data?.data
            val app=applicationContext
            Store.worker.execute {
                try {
                    if(requestCode==3042) {
                        val image = if(resultCode==Activity.RESULT_OK && uri!=null)
                            Personal.scheduleImage(app,uri) else ""
                        val result = JSONObject().put("image",image).toString()
                        Store.main.post { reply.success(result) }
                        return@execute
                    }
                    if(requestCode==3041) {
                        val picked=resultCode==Activity.RESULT_OK && uri!=null
                        if(picked) {
                            Personal.widgetBackground(app,requireNotNull(uri))
                            PrismWidgets.refresh(app)
                        }
                        Store.main.post { reply.success(JSONObject().put("picked",picked).toString()) }
                        return@execute
                    }
                    val path=if(resultCode==Activity.RESULT_OK && uri!=null) Personal.stageBackground(app,uri) else ""
                    val state=JSONObject().put("path",path).toString()
                    Store.main.post { reply.success(state) }
                } catch(_:Exception) {Store.main.post{reply.error("image","无法读取图片，请换用较小的截图",null)}}
            }
            return
        }
        if (requestCode == REQ_EXPORT_FILE) {
            val reply = pendingExportReply ?: return
            pendingExportReply = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                reply.success(JSONObject().put("ok",false).toString())
                return
            }
            val c = applicationContext
            Store.worker.execute {
                try {
                    require(uri.scheme == "content") { "请选择系统文件位置" }
                    val text = PrismBackup.exportJson(c)
                    val count = JSONObject(text).getJSONArray("items").length()
                    val bytes = text.toByteArray(Charsets.UTF_8)
                    require(bytes.size <= 16 * 1024 * 1024) { "备份超过 16 MB，无法导出" }
                    val stream = c.contentResolver.openOutputStream(uri, "wt")
                        ?: throw java.io.IOException()
                    stream.use { it.write(bytes); it.flush() }
                    val result = JSONObject().put("ok",true).put("count",count).toString()
                    Store.main.post { reply.success(result) }
                } catch (e: Exception) {
                    val msg = if (e is IllegalArgumentException) e.message else "保存失败，请检查存储空间，勿使用未完成的文件"
                    Store.main.post { reply.error("export",msg,null) }
                }
            }
            return
        }
        if (requestCode == REQ_IMPORT_FILE) {
            val reply = pendingImportReply
            pendingImportReply = null
            if (reply == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                reply.success(JSONObject().put("cancelled", true).toString())
                return
            }
            val c = applicationContext
            Store.worker.execute {
                try {
                    val (payload, label) = LegacyStorageBridge.readSafFile(c, uri)
                    val preview = Store.previewLegacyImport(c, payload)
                    val res = JSONObject()
                        .put("cancelled", false)
                        .put("label", label)
                        .put("payload", payload)
                        .put("preview", preview)
                        .toString()
                    Store.main.post { reply.success(res) }
                } catch (e: IllegalArgumentException) {
                    val msg = e.message?.takeIf { it.isNotBlank() } ?: "无法解析所选备份文件"
                    Store.main.post { reply.error("import", msg, null) }
                } catch (_: Exception) {
                    Store.main.post { reply.error("import", "读取旧版备份文件失败，请确认文件格式有效", null) }
                }
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        pendingImportReply = null
        pendingExportReply = null
        if (Store.screen === channel) Store.screen = null
        channel?.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(engine)
    }
}

class CampusListener : NotificationListenerService() {
    private val inbox = NoticeInbox()
    private val deadlines = mutableMapOf<String, java.util.concurrent.ScheduledFuture<*>>()
    private val apps = setOf("com.tencent.mobileqq", "com.tencent.tim", "com.tencent.minihd.qq", "com.tencent.qqlite")

    init {
        Store.pendingImagesProvider = { inbox.pendingImagePaths() }
    }

    override fun onCreate() {
        super.onCreate()
        val app = applicationContext
        Store.worker.execute {
            Store.flushPendingQueue(app, forceAll = true)
        }
    }

    override fun onListenerConnected() {
        val now = System.currentTimeMillis()
        Store.connected = true
        val prefs = Store.prefs(this)
        val lastDisconnected = prefs.getLong("lastDisconnectedAt", 0L)
        val lastNotif = prefs.getLong("lastNotificationAt", 0L)
        val targetSetAt = prefs.getLong("targetSetAt", 0L)
        prefs.edit().putLong("lastConnectedAt", now).apply()
        val app = applicationContext
        Store.worker.execute {
            Store.flushPendingQueue(app, forceAll = true)
            // Recover only active notifications posted after disconnect/targetSetAt (never old history)
            val target = prefs.getString("target", "").orEmpty().trim()
            if (NoticeTargetMatcher.parseKeywords(target).isNotEmpty() && targetSetAt > 0L) {
                val active = runCatching { activeNotifications }.getOrNull().orEmpty()
                for (sbn in active.sortedBy { it.postTime }) {
                    if (sbn.packageName !in apps) continue
                    if (NoticeReliability.shouldRecoverActiveNotification(
                            postTime = sbn.postTime,
                            nowMillis = now,
                            targetSetAt = targetSetAt,
                            lastDisconnectedAt = lastDisconnected,
                            lastNotificationAt = lastNotif
                        )
                    ) {
                        handleNotification(sbn, sbn.postTime)
                    }
                }
            }
            Store.signal()
        }
    }

    override fun onListenerDisconnected() {
        val now = System.currentTimeMillis()
        Store.connected = false
        val prefs = Store.prefs(this)
        prefs.edit().putLong("lastDisconnectedAt", now).apply()
        val app = applicationContext
        Store.worker.execute {
            // Persist any in-memory batches before disconnect so process reclaim never drops them
            deadlines.values.forEach { it.cancel(false) }
            deadlines.clear()
            for (batch in inbox.drainAll()) Store.commitPending(app, batch)
            Store.signal()
            if (Store.isListenerPermissionGranted(app) && NoticeTargetMatcher.parseKeywords(prefs.getString("target", "")).isNotEmpty()) {
                prefs.edit().putInt("reconnectCount", prefs.getInt("reconnectCount", 0) + 1).apply()
                runCatching {
                    NotificationListenerService.requestRebind(ComponentName(app, CampusListener::class.java))
                }
            }
        }
    }

    override fun onDestroy() {
        Store.pendingImagesProvider = null
        Store.connected = false
        val app = applicationContext
        Store.worker.execute {
            deadlines.values.forEach { it.cancel(false) }
            deadlines.clear()
            for (batch in inbox.drainAll()) Store.commitPending(app, batch)
        }
        Store.signal()
        super.onDestroy()
    }

    override fun onNotificationPosted(s: StatusBarNotification) {
        runCatching { handleNotification(s, System.currentTimeMillis()) }
    }

    private fun handleNotification(s: StatusBarNotification, received: Long) {
        if (s.packageName !in apps) return
        val target = Store.prefs(this).getString("target", "").orEmpty().trim()
        if (NoticeTargetMatcher.parseKeywords(target).isEmpty()) return
        val n = s.notification
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val e = n.extras ?: return
        fun field(k: String) = e.getCharSequence(k)?.toString()?.trim().orEmpty()
        val body = NotificationBody.read(n)
        val hasCandidatePicture = NoticeMediaStore.hasCandidatePicture(n)
        if (!NoticeAttachmentFilter.shouldAcceptNotification(body, hasCandidatePicture)) return

        val parseBody = body.ifBlank { "[图片]" }
        val msg = NoticeParser.parse(field(Notification.EXTRA_TITLE), field(Notification.EXTRA_SUB_TEXT), parseBody, target)
            ?: return
        val eventFp = NoticeReliability.eventFingerprint(
            packageName = s.packageName,
            notificationKey = s.key ?: "${s.id}",
            postTime = s.postTime,
            groupName = msg.group,
            rawBody = if (msg.sender.isEmpty()) msg.body else "${msg.sender}\n${msg.body}"
        )
        val app = applicationContext
        Store.worker.execute {
            if (Store.isDedupSeen(app, eventFp, received)) return@execute

            val savedImage = if (hasCandidatePicture) runCatching { NoticeMediaStore.extractAndSave(app, n) }.getOrNull() else null
            if (!NoticeAttachmentFilter.shouldAcceptNotification(msg.body, savedImage != null)) {
                NoticeMediaStore.deleteFileSafely(app, savedImage?.path)
                return@execute
            }
            val batch = inbox.accept(msg, savedImage?.path, savedImage?.hash, received) { emitted ->
                Store.commitPending(app, emitted)
            }
            if (savedImage != null && savedImage.path !in batch.imagePaths) {
                NoticeMediaStore.deleteFileSafely(app, savedImage.path)
            }
            // Persist batch snapshot immediately so process kill or screen lock never drops it
            Store.upsertPendingBatch(app, batch)
            Store.recordDedup(app, eventFp, "EVENT", received)
            deadlines.remove(batch.groupName)?.cancel(false)
            deadlines[batch.groupName] = Store.worker.schedule(
                {
                    deadlines.remove(batch.groupName)
                    if (inbox.claim(batch)) {
                        Store.commitPending(app, batch)
                    }
                },
                NoticeReliability.QUEUE_FLUSH_DELAY_MS,
                TimeUnit.MILLISECONDS
            )
        }
    }
}
