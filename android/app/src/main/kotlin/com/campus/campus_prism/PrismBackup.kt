package com.campus.campus_prism

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import com.campus.noticetodo.service.ReminderPlanner
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import org.json.JSONTokener

internal object PrismBackup {
    const val FORMAT = "campus_prism_backup"
    const val VERSION = 1
    const val MAX_BYTES = 16 * 1024 * 1024

    private const val DISPLAY_FORMAT = "Prism 便携备份 v1"
    private const val MAX_TIMESTAMP = 253402300799999L
    private const val MAX_ITEMS = 10_000
    private const val MAX_SUBTASKS = 100
    private const val MAX_TIMELINE = 64
    private const val MAX_STEPS = 12
    private const val MAX_CHANGES = 64
    private const val MAX_REMIND_MINUTES = 43_200

    private val REPEAT_RULES = setOf("none", "daily", "weekly", "monthly", "custom")
    private val ACTIVE_REPEAT_RULES = setOf("daily", "weekly", "monthly", "custom")
    private val TIME_KINDS = setOf("deadline", "event", "unknown")
    private val PROPOSAL_TYPES = setOf("时间", "地点", "材料", "取消", "说明")
    private val ALLOWED_LEAD_SET = ReminderPlanner.ALLOWED_LEAD_MINUTES.toSet()
    private val OVERSIZED_HEADER_RE = Regex(""""format"\s*:\s*"campus_prism_backup"""")

    private class InvalidItemException : Exception()

    private data class ParsedEnvelope(
        val items: JSONArray,
        val terms: JSONArray
    )

    private data class BackupPlan(
        val total: Int,
        val records: List<JSONObject>,
        val skipped: Int,
        val invalid: Int
    ) {
        fun toPreviewJson(): JSONObject {
            val samples = JSONArray()
            for (item in records.take(5)) {
                samples.put(
                    JSONObject()
                        .put("name", item.optString("name"))
                        .put("tag", item.optString("tag", "事务通知").ifBlank { "事务通知" })
                        .put("group", item.optString("group", "手动添加").ifBlank { "手动添加" })
                        .put("active", item.optBoolean("active", false))
                        .put("inbox", item.optBoolean("inbox", false))
                )
            }
            return JSONObject()
                .put("format", DISPLAY_FORMAT)
                .put("version", VERSION)
                .put("total", total)
                .put("imported", records.size)
                .put("skipped", skipped)
                .put("invalid", invalid)
                .put("samples", samples)
        }
    }

    fun exportJson(c: Context): String {
        val trashIds = TrashStore.ids(c).mapTo(HashSet()) { it.trim() }
        val items = Store.loadAllItems(c)
        val exported = JSONArray()
        val seenIds = HashSet<String>(items.size)
        for (rawItem in items) {
            val id = (rawItem.opt("id") as? String)?.trim().orEmpty()
            require(id.isNotEmpty() && seenIds.add(id)) { "存在缺失或重复编号，未生成备份" }
            val clean = requireNotNull(sanitizeForExport(rawItem)) { "发现无法导出的记录，请检查待办名称和时间" }
            require(sanitizeForImport(clean, System.currentTimeMillis()) != null) { "记录未通过恢复检查，未生成备份" }
            for (field in listOf("subtasks", "timeline", "steps", "aiSteps", "changes")) {
                val size = rawItem.optJSONArray(field)?.length() ?: 0
                require(size == (clean.optJSONArray(field)?.length() ?: 0)) {
                    "记录中的明细不完整，未生成有缺失的备份"
                }
            }
            exported.put(clean)
            if (exported.length() > MAX_ITEMS) {
                throw IllegalArgumentException("备份记录数超过 $MAX_ITEMS 条上限")
            }
        }
        val payload = JSONObject()
            .put("format", FORMAT)
            .put("version", VERSION)
            .put("exportedAt", System.currentTimeMillis())
            .put("items", exported)
            .put("terms", StudyStore.read(Store.db(c)))
            .toString()
        if (utf8ExceedsLimit(payload)) {
            throw IllegalArgumentException("备份数据超过 16MB 限制")
        }
        return payload
    }

    fun matches(raw: String): Boolean {
        if (raw.isEmpty()) return false
        require(!utf8ExceedsLimit(raw)) { "文件超过 16 MB 限制" }
        val prefix = raw.take(512).trimStart('\uFEFF', ' ', '\t', '\r', '\n')
        if (!prefix.startsWith("{")) return false
        if (utf8ExceedsLimit(raw)) {
            return OVERSIZED_HEADER_RE.containsMatchIn(prefix) ||
                OVERSIZED_HEADER_RE.containsMatchIn(raw.takeLast(512))
        }
        val root = parseRootObjectOrNull(raw) ?: return OVERSIZED_HEADER_RE.containsMatchIn(prefix)
        return (root.opt("format") as? String) == FORMAT
    }

    fun preview(c: Context, raw: String): JSONObject {
        val envelope = parseEnvelope(raw)
        val existingIds = loadExistingIds(Store.db(c))
        val trashIds = TrashStore.ids(c)
        return StudyStore.merge(Store.db(c), envelope.terms, buildPlan(envelope, existingIds, trashIds).toPreviewJson(), false)
    }

    fun commit(c: Context, raw: String): String {
        val envelope = parseEnvelope(raw)
        val database = Store.db(c)
        val report: JSONObject
        val trashIds = TrashStore.ids(c)
        database.beginTransaction()
        try {
            val existingIds = loadExistingIds(database)
            val plan = buildPlan(envelope, existingIds, trashIds)
            for (record in plan.records) {
                database.execSQL(
                    "INSERT INTO items(id, data) VALUES(?, ?)",
                    arrayOf(record.getString("id"), record.toString())
                )
            }
            report = StudyStore.merge(database, envelope.terms, plan.toPreviewJson(), true)
            database.setTransactionSuccessful()
        } finally {
            database.endTransaction()
        }
        PrismWidgets.refresh(c)
        ReminderScheduler.syncAll(c)
        return Store.stateJson(c).put("importReport", report).toString()
    }

    private fun utf8ExceedsLimit(s: String): Boolean =
        s.length > MAX_BYTES || s.toByteArray(Charsets.UTF_8).size > MAX_BYTES

    private fun parseRootObjectOrNull(raw: String): JSONObject? {
        val trimmed = raw.trim().removePrefix("\uFEFF").trim()
        if (!trimmed.startsWith("{")) return null
        return try {
            val tokener = JSONTokener(trimmed)
            val value = tokener.nextValue()
            if (value !is JSONObject) return null
            if (tokener.nextClean() != '\u0000') return null
            value
        } catch (_: Exception) {
            null
        }
    }

    private fun parseEnvelope(raw: String): ParsedEnvelope {
        if (utf8ExceedsLimit(raw)) {
            throw IllegalArgumentException("备份文件超过 16MB 限制，请选择较小的备份文件")
        }
        val trimmed = raw.trim().removePrefix("\uFEFF").trim()
        require(trimmed.isNotEmpty()) { "备份数据为空" }
        val root = try {
            val tokener = JSONTokener(trimmed)
            val value = tokener.nextValue()
            if (value !is JSONObject) {
                throw IllegalArgumentException("备份数据必须是 JSON 对象")
            }
            if (tokener.nextClean() != '\u0000') {
                throw IllegalArgumentException("备份 JSON 包含多余或损坏内容")
            }
            value
        } catch (e: IllegalArgumentException) {
            throw e
        } catch (_: JSONException) {
            throw IllegalArgumentException("备份 JSON 格式无效")
        } catch (_: Exception) {
            throw IllegalArgumentException("备份 JSON 格式无效")
        }

        val format = root.opt("format") as? String
        if (format != FORMAT) {
            throw IllegalArgumentException("不支持的备份格式")
        }

        val versionLong = exactLongOrNull(root.opt("version"))
            ?: throw IllegalArgumentException("备份版本号缺失或无效")
        if (versionLong != VERSION.toLong()) {
            throw IllegalArgumentException("不支持的备份版本：v$versionLong")
        }

        if (root.has("exportedAt") && !root.isNull("exportedAt")) {
            val exportedAt = exactLongOrNull(root.opt("exportedAt"))
            if (exportedAt == null || exportedAt !in 0L..MAX_TIMESTAMP) {
                throw IllegalArgumentException("备份导出时间字段无效")
            }
        }

        val items = root.opt("items") as? JSONArray
            ?: throw IllegalArgumentException("备份缺少有效的 items 数据列表")
        if (items.length() > MAX_ITEMS) {
            throw IllegalArgumentException("备份记录数超过 $MAX_ITEMS 条上限")
        }
        return ParsedEnvelope(items, if (root.has("terms")) StudyStore.validate(root.getJSONArray("terms")) else JSONArray())
    }

    private fun loadExistingIds(db: SQLiteDatabase): Set<String> {
        val ids = HashSet<String>()
        db.rawQuery("SELECT id FROM items", null).use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)?.trim().orEmpty()
                if (id.isNotEmpty()) ids.add(id)
            }
        }
        return ids
    }

    private fun buildPlan(
        envelope: ParsedEnvelope,
        existingIds: Set<String>,
        trashIds: Set<String>,
        nowMillis: Long = System.currentTimeMillis()
    ): BackupPlan {
        val blockedIds = HashSet<String>(existingIds.size + trashIds.size)
        blockedIds.addAll(existingIds)
        for (id in trashIds) {
            val trimmed = id.trim()
            if (trimmed.isNotEmpty()) blockedIds.add(trimmed)
        }
        val records = ArrayList<JSONObject>()
        var skipped = 0
        var invalid = 0
        val total = envelope.items.length()
        for (i in 0 until total) {
            val rawObj = envelope.items.opt(i) as? JSONObject
            if (rawObj == null) {
                invalid++
                continue
            }
            val clean = sanitizeForImport(rawObj, nowMillis)
            if (clean == null) {
                invalid++
                continue
            }
            val id = clean.getString("id")
            if (!blockedIds.add(id)) {
                skipped++
                continue
            }
            records.add(clean)
        }
        require(invalid == 0) { "备份中有 $invalid 条记录损坏，已取消整批导入" }
        return BackupPlan(
            total = total,
            records = records,
            skipped = skipped,
            invalid = invalid
        )
    }

    private fun String.checkedText(limit: Int): String {
        require(length <= limit) { "备份中有字段超过 $limit 字符，未截断或导出，请先缩短内容" }
        return this
    }

    private fun Int.checkedCount(limit: Int): Int {
        require(this <= limit) { "记录中的明细超过 $limit 项，未生成不完整备份" }
        return this
    }

    private fun sanitizeForExport(src: JSONObject): JSONObject? {
        val id = (src.opt("id") as? String)?.trim().orEmpty()
        if (!isValidId(id)) return null
        val at = exactLongOrNull(src.opt("at")) ?: return null
        if (at !in 0L..MAX_TIMESTAMP) return null
        val active = (src.opt("active") as? Boolean) ?: false
        val inbox = (src.opt("inbox") as? Boolean) ?: false
        if (!active && !inbox) return null

        val name = ((src.opt("name") as? String) ?: "").checkedText(500)
        val rawText = ((src.opt("raw") as? String) ?: "").checkedText(32000)
        if (active && name.isBlank()) return null
        if (name.isBlank() && rawText.isBlank()) return null

        val out = JSONObject()
            .put("id", id)
            .put("name", name)
            .put("at", at)
            .put("timed", (src.opt("timed") as? Boolean) ?: false)
            .put("active", active)
            .put("inbox", inbox)
            .put("done", (src.opt("done") as? Boolean) ?: false)

        putExportString(out, src, "place", 500)
        putExportString(out, src, "note", 8000)
        if (rawText.isNotEmpty()) out.put("raw", rawText)
        putExportString(out, src, "registration", 2000)
        putExportString(out, src, "period", 32)
        val timeKind = (src.opt("timeKind") as? String)?.trim().orEmpty()
        if (timeKind in TIME_KINDS) out.put("timeKind", timeKind)

        exactLongOrNull(src.opt("endAt"))?.takeIf { it in (at + 1)..MAX_TIMESTAMP }?.let { out.put("endAt", it) }
        exactLongOrNull(src.opt("deadlineAt"))?.takeIf { it in 1L..MAX_TIMESTAMP }?.let { out.put("deadlineAt", it) }
        exactLongOrNull(src.opt("eventAt"))?.takeIf { it in 1L..MAX_TIMESTAMP }?.let { out.put("eventAt", it) }
        exactLongOrNull(src.opt("created"))?.takeIf { it in 0L..MAX_TIMESTAMP }?.let { out.put("created", it) }
        exactLongOrNull(src.opt("updated"))?.takeIf { it in 0L..MAX_TIMESTAMP }?.let { out.put("updated", it) }

        putExportBoolIfTrue(out, src, "archived")
        putExportBoolIfTrue(out, src, "cancelled")
        putExportBoolIfTrue(out, src, "userConfirmed")
        putExportBoolIfTrue(out, src, "needsConfirm")
        putExportBoolIfTrue(out, src, "isChitchat")
        putExportBoolIfTrue(out, src, "quiet")
        putExportBoolIfTrue(out, src, "reviewOnly")
        putExportBoolIfTrue(out, src, "arranged")
        putExportBoolIfTrue(out, src, "manualArrange")
        putExportBoolIfTrue(out, src, "linked")
        putExportBoolIfTrue(out, src, "partial")
        putExportBoolIfTrue(out, src, "forwardExact")

        putExportString(out, src, "tag", 64)
        exactLongOrNull(src.opt("tagColor"))
            ?.takeIf { it in Int.MIN_VALUE.toLong()..0xFFFFFFFFL }
            ?.let { out.put("tagColor", it) }
        putExportString(out, src, "tagIcon", 64)
        putExportString(out, src, "category", 64)
        putExportString(out, src, "source", 64)
        putExportString(out, src, "group", 200)
        putExportString(out, src, "sender", 200)
        exactLongOrNull(src.opt("confidence"))?.takeIf { it in 0L..100L }?.let { out.put("confidence", it.toInt()) }
        putExportString(out, src, "confirmReason", 500)

        // Subtasks
        (src.opt("subtasks") as? JSONArray)?.let { arr ->
            val cleanSubs = JSONArray()
            for (i in 0 until arr.length().checkedCount(MAX_SUBTASKS)) {
                val sub = arr.opt(i) as? JSONObject ?: continue
                val title = (sub.opt("title") as? String)?.trim().orEmpty().checkedText(300)
                if (title.isEmpty()) continue
                val done = (sub.opt("done") as? Boolean) ?: false
                cleanSubs.put(JSONObject().put("title", title).put("done", done))
            }
            if (cleanSubs.length() > 0) out.put("subtasks", cleanSubs)
        }

        // Recurrence
        val repeat = (src.opt("repeat") as? String)?.trim().orEmpty()
        if (repeat in ACTIVE_REPEAT_RULES) {
            val days = exportRepeatDays(src.opt("repeatDays") as? JSONArray)
            if (repeat != "custom" || days.isNotEmpty()) {
                out.put("repeat", repeat)
                if (days.isNotEmpty()) out.put("repeatDays", JSONArray(days))
                if (repeat == "monthly") {
                    exactLongOrNull(src.opt("repeatAnchor"))
                        ?.takeIf { it in 1L..31L }
                        ?.let { out.put("repeatAnchor", it.toInt()) }
                }
            }
        }
        putExportId(out, src, "spawnedBy")
        putExportId(out, src, "nextOccurrence")

        // Reminders (single legacy lead & multi leads)
        exactLongOrNull(src.opt("remindMinutes"))
            ?.takeIf { it in -1L..MAX_REMIND_MINUTES.toLong() }
            ?.let { out.put("remindMinutes", it.toInt()) }
        (src.opt("remindLeads") as? JSONArray)?.let { arr ->
            val rawLeads = ArrayList<Int>(arr.length())
            for (i in 0 until arr.length()) {
                exactLongOrNull(arr.opt(i))
                    ?.takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }
                    ?.toInt()
                    ?.let(rawLeads::add)
            }
            val normalized = ReminderPlanner.normalizeLeadMinutes(rawLeads)
            if (normalized.isNotEmpty()) out.put("remindLeads", JSONArray(normalized))
        }

        // Inbox / Timeline / Linked / Forward / Proposal / Change records (zero attachments/local paths)
        putExportId(out, src, "threadRev")
        putExportId(out, src, "parent")
        putExportId(out, src, "resolved")
        putExportId(out, src, "resolvedChangeId")
        putExportId(out, src, "forwardOf")
        putExportId(out, src, "forwardRev")

        (src.opt("timeline") as? JSONArray)?.let { arr ->
            val cleanTimeline = JSONArray()
            for (i in 0 until arr.length().checkedCount(MAX_TIMELINE)) {
                val entry = arr.opt(i) as? JSONObject ?: continue
                val received = exactLongOrNull(entry.opt("received")) ?: continue
                if (received !in 0L..MAX_TIMESTAMP) continue
                val cleanEntry = JSONObject()
                    .put("sender", ((entry.opt("sender") as? String) ?: "").checkedText(200))
                    .put("body", ((entry.opt("body") as? String) ?: "").checkedText(32000))
                    .put("received", received)
                if ((entry.opt("legacy") as? Boolean) == true) cleanEntry.put("legacy", true)
                cleanTimeline.put(cleanEntry)
            }
            if (cleanTimeline.length() > 0) out.put("timeline", cleanTimeline)
        }

        (src.opt("steps") as? JSONArray)?.let { arr ->
            val cleanSteps = JSONArray()
            for (i in 0 until arr.length().checkedCount(MAX_STEPS)) {
                val step = arr.opt(i) as? JSONObject ?: continue
                sanitizeStepForExport(step)?.let(cleanSteps::put)
            }
            if (cleanSteps.length() > 0) out.put("steps", cleanSteps)
        }

        (src.opt("aiSteps") as? JSONArray)?.let { arr ->
            val cleanAiSteps = JSONArray()
            for (i in 0 until arr.length().checkedCount(MAX_STEPS)) {
                val step = arr.opt(i) as? JSONObject ?: continue
                sanitizeAiStepForExport(step)?.let(cleanAiSteps::put)
            }
            if (cleanAiSteps.length() > 0) out.put("aiSteps", cleanAiSteps)
        }

        (src.opt("proposal") as? JSONObject)?.let { prop ->
            sanitizeProposalForExport(prop)?.let { out.put("proposal", it) }
        }

        (src.opt("changes") as? JSONArray)?.let { arr ->
            val cleanChanges = JSONArray()
            for (i in 0 until arr.length().checkedCount(MAX_CHANGES)) {
                val ch = arr.opt(i) as? JSONObject ?: continue
                sanitizeChangeForExport(ch)?.let(cleanChanges::put)
            }
            if (cleanChanges.length() > 0) out.put("changes", cleanChanges)
        }

        return out
    }

    private fun sanitizeForImport(src: JSONObject, nowMillis: Long): JSONObject? {
        return try {
            val id = requireStrictString(src, "id", 128).trim()
            if (!isValidId(id)) return null

            val at = requireStrictLong(src, "at", 0L, MAX_TIMESTAMP)
            val active = optStrictBoolean(src, "active", false)
            val inbox = optStrictBoolean(src, "inbox", false)
            if (!active && !inbox) return null
            if (active && at <= 0L) return null

            val name = optStrictString(src, "name", 500) ?: ""
            val rawText = optStrictString(src, "raw", 32000) ?: ""
            if (active && name.isBlank()) return null
            if (name.isBlank() && rawText.isBlank()) return null

            val timed = optStrictBoolean(src, "timed", false)
            val done = optStrictBoolean(src, "done", false)
            val created = optStrictLong(src, "created", 0L, MAX_TIMESTAMP) ?: if (at > 0L) at else nowMillis
            val updated = optStrictLong(src, "updated", 0L, MAX_TIMESTAMP)
            val endAt = optStrictLong(src, "endAt", 0L, MAX_TIMESTAMP)
            val deadlineAt = optStrictLong(src, "deadlineAt", 0L, MAX_TIMESTAMP)
            val eventAt = optStrictLong(src, "eventAt", 0L, MAX_TIMESTAMP)

            val place = optStrictString(src, "place", 500) ?: ""
            val note = optStrictString(src, "note", 8000) ?: ""
            val registration = optStrictString(src, "registration", 2000)
            val period = optStrictString(src, "period", 32)
            val timeKind = optStrictString(src, "timeKind", 32)?.trim()
            if (!timeKind.isNullOrEmpty() && timeKind !in TIME_KINDS) throw InvalidItemException()

            val tag = (optStrictString(src, "tag", 64) ?: "").ifBlank { "事务通知" }
            val tagColor = optStrictLong(src, "tagColor", Int.MIN_VALUE.toLong(), 0xFFFFFFFFL)
            val tagIcon = optStrictString(src, "tagIcon", 64)?.trim()
            val category = optStrictString(src, "category", 64)?.trim()
            val source = (optStrictString(src, "source", 64) ?: "").ifBlank { "手动添加" }
            val group = (optStrictString(src, "group", 200) ?: "").ifBlank { "手动添加" }
            val sender = optStrictString(src, "sender", 200) ?: ""

            val archived = optStrictBoolean(src, "archived", false)
            val cancelled = optStrictBoolean(src, "cancelled", false)
            val userConfirmed = optStrictBooleanOrNull(src, "userConfirmed")
            val needsConfirm = optStrictBooleanOrNull(src, "needsConfirm")
            val isChitchat = optStrictBooleanOrNull(src, "isChitchat")
            val quiet = optStrictBooleanOrNull(src, "quiet")
            val reviewOnly = optStrictBooleanOrNull(src, "reviewOnly")
            val arranged = optStrictBooleanOrNull(src, "arranged")
            val manualArrange = optStrictBooleanOrNull(src, "manualArrange")
            val linked = optStrictBooleanOrNull(src, "linked")
            val partial = optStrictBooleanOrNull(src, "partial")
            val forwardExact = optStrictBooleanOrNull(src, "forwardExact")
            val confidence = optStrictInt(src, "confidence", 0, 100)
            val confirmReason = optStrictString(src, "confirmReason", 500)

            val subtasks = parseStrictSubtasks(src)

            val repeatRaw = optStrictString(src, "repeat", 32)?.trim()
            val repeat = if (repeatRaw.isNullOrEmpty()) null else {
                if (repeatRaw !in REPEAT_RULES) throw InvalidItemException()
                repeatRaw.takeIf { it != "none" }
            }
            val repeatDays = parseStrictRepeatDays(src)
            val repeatAnchor = optStrictInt(src, "repeatAnchor", 1, 31)
            if (repeat == "custom" && repeatDays.isNullOrEmpty()) throw InvalidItemException()

            val spawnedBy = optStrictId(src, "spawnedBy")
            val nextOccurrence = optStrictId(src, "nextOccurrence")

            val remindMinutes = optStrictInt(src, "remindMinutes", -1, MAX_REMIND_MINUTES)
            val remindLeads = parseStrictRemindLeads(src)

            val threadRev = optStrictId(src, "threadRev")
            val parent = optStrictId(src, "parent")
            val resolved = optStrictId(src, "resolved")
            val resolvedChangeId = optStrictId(src, "resolvedChangeId")
            val forwardOf = optStrictId(src, "forwardOf")
            val forwardRev = optStrictId(src, "forwardRev")

            val timeline = parseStrictTimeline(src)
            val steps = parseStrictSteps(src)
            val aiSteps = parseStrictAiSteps(src)
            val proposal = parseStrictProposal(src)
            val changes = parseStrictChanges(src)

            val out = JSONObject()
                .put("id", id)
                .put("name", name)
                .put("place", place)
                .put("note", note)
                .put("raw", rawText)
                .put("at", at)
                .put("timed", timed)
                .put("created", created)
                .put("tag", tag)
                .put("source", source)
                .put("group", group)
                .put("sender", sender)
                .put("active", active)
                .put("inbox", inbox)
                .put("done", done)
                .put("images", JSONArray())

            if (updated != null) out.put("updated", updated)
            if (endAt != null && endAt > at) out.put("endAt", endAt)
            if (deadlineAt != null && deadlineAt > 0L) out.put("deadlineAt", deadlineAt)
            if (eventAt != null && eventAt > 0L) out.put("eventAt", eventAt)
            if (!registration.isNullOrEmpty()) out.put("registration", registration)
            if (!period.isNullOrEmpty()) out.put("period", period)
            if (!timeKind.isNullOrEmpty()) out.put("timeKind", timeKind)

            if (tagColor != null) out.put("tagColor", tagColor)
            if (!tagIcon.isNullOrEmpty()) out.put("tagIcon", tagIcon)
            if (!category.isNullOrEmpty()) out.put("category", category)

            if (archived) out.put("archived", true)
            if (cancelled) out.put("cancelled", true)
            if (userConfirmed != null) out.put("userConfirmed", userConfirmed)
            if (needsConfirm != null) out.put("needsConfirm", needsConfirm)
            if (isChitchat != null) out.put("isChitchat", isChitchat)
            if (quiet == true) out.put("quiet", true)
            if (reviewOnly == true) out.put("reviewOnly", true)
            if (arranged == true) out.put("arranged", true)
            if (manualArrange == true) out.put("manualArrange", true)
            if (linked == true) out.put("linked", true)
            if (partial == true) out.put("partial", true)
            if (forwardExact == true) out.put("forwardExact", true)
            if (confidence != null) out.put("confidence", confidence)
            if (!confirmReason.isNullOrEmpty()) out.put("confirmReason", confirmReason)

            if (subtasks != null && subtasks.length() > 0) out.put("subtasks", subtasks)
            if (repeat != null) {
                out.put("repeat", repeat)
                if (!repeatDays.isNullOrEmpty()) out.put("repeatDays", JSONArray(repeatDays))
                if (repeat == "monthly" && repeatAnchor != null) out.put("repeatAnchor", repeatAnchor)
            }
            if (spawnedBy != null) out.put("spawnedBy", spawnedBy)
            if (nextOccurrence != null) out.put("nextOccurrence", nextOccurrence)

            if (remindMinutes != null) out.put("remindMinutes", remindMinutes)
            if (!remindLeads.isNullOrEmpty()) out.put("remindLeads", JSONArray(remindLeads))

            if (threadRev != null) out.put("threadRev", threadRev)
            if (parent != null) out.put("parent", parent)
            if (resolved != null) out.put("resolved", resolved)
            if (resolvedChangeId != null) out.put("resolvedChangeId", resolvedChangeId)
            if (forwardOf != null) out.put("forwardOf", forwardOf)
            if (forwardRev != null) out.put("forwardRev", forwardRev)

            if (timeline != null && timeline.length() > 0) out.put("timeline", timeline)
            if (steps != null && steps.length() > 0) out.put("steps", steps)
            if (aiSteps != null && aiSteps.length() > 0) out.put("aiSteps", aiSteps)
            if (proposal != null) out.put("proposal", proposal)
            if (changes != null && changes.length() > 0) out.put("changes", changes)

            out
        } catch (_: InvalidItemException) {
            null
        }
    }

    // ---- Export helpers ----

    private fun putExportString(out: JSONObject, src: JSONObject, key: String, maxLen: Int) {
        val v = (src.opt(key) as? String)?.checkedText(maxLen) ?: return
        if (v.isNotEmpty()) out.put(key, v)
    }

    private fun putExportId(out: JSONObject, src: JSONObject, key: String) {
        val v = (src.opt(key) as? String)?.trim() ?: return
        if (isValidId(v)) out.put(key, v)
    }

    private fun putExportBoolIfTrue(out: JSONObject, src: JSONObject, key: String) {
        if ((src.opt(key) as? Boolean) == true) out.put(key, true)
    }

    private fun exportRepeatDays(arr: JSONArray?): List<Int> {
        if (arr == null) return emptyList()
        val set = LinkedHashSet<Int>()
        for (i in 0 until arr.length()) {
            val d = exactLongOrNull(arr.opt(i))
            if (d != null && d in 1L..7L) set.add(d.toInt())
        }
        return set.sorted()
    }

    private fun sanitizeStepForExport(step: JSONObject): JSONObject? {
        val id = (step.opt("id") as? String)?.trim().orEmpty()
        val name = (step.opt("name") as? String)?.trim().orEmpty().checkedText(500)
        val at = exactLongOrNull(step.opt("at")) ?: return null
        if (!isValidId(id) || name.isEmpty() || at !in 0L..MAX_TIMESTAMP) return null
        val out = JSONObject()
            .put("id", id)
            .put("name", name)
            .put("at", at)
            .put("timed", (step.opt("timed") as? Boolean) ?: false)
        exactLongOrNull(step.opt("endAt"))?.takeIf { it in (at + 1)..MAX_TIMESTAMP }?.let { out.put("endAt", it) }
        putExportString(out, step, "raw", 4000)
        putExportString(out, step, "period", 32)
        val tk = (step.opt("timeKind") as? String)?.trim().orEmpty()
        if (tk in TIME_KINDS) out.put("timeKind", tk)
        putExportString(out, step, "place", 500)
        putExportString(out, step, "tag", 64)
        exactLongOrNull(step.opt("confidence"))?.takeIf { it in 0L..100L }?.let { out.put("confidence", it.toInt()) }
        putExportString(out, step, "note", 4000)
        exactLongOrNull(step.opt("created"))?.takeIf { it in 0L..MAX_TIMESTAMP }?.let { out.put("created", it) }
        putExportString(out, step, "group", 200)
        putExportString(out, step, "sender", 200)
        putExportId(out, step, "parent")
        return out
    }

    private fun sanitizeAiStepForExport(step: JSONObject): JSONObject? {
        val name = (step.opt("name") as? String)?.trim().orEmpty().checkedText(500)
        val rawText = (step.opt("raw") as? String)?.trim().orEmpty().checkedText(4000)
        val at = exactLongOrNull(step.opt("at")) ?: return null
        if (name.isEmpty() || rawText.isEmpty() || at !in 1L..MAX_TIMESTAMP) return null
        val out = JSONObject()
            .put("name", name)
            .put("raw", rawText)
            .put("at", at)
            .put("timed", (step.opt("timed") as? Boolean) ?: false)
        putExportString(out, step, "place", 500)
        val tk = (step.opt("timeKind") as? String)?.trim().orEmpty()
        if (tk in TIME_KINDS) out.put("timeKind", tk)
        exactLongOrNull(step.opt("confidence"))?.takeIf { it in 0L..100L }?.let { out.put("confidence", it.toInt()) }
        return out
    }

    private fun sanitizeProposalForExport(prop: JSONObject): JSONObject? {
        val type = (prop.opt("type") as? String)?.trim().orEmpty()
        if (type !in PROPOSAL_TYPES) return null
        val out = JSONObject().put("type", type)
        putExportString(out, prop, "value", 500)
        putExportString(out, prop, "cue", 100)
        exactLongOrNull(prop.opt("shiftMinutes"))?.takeIf { it in -525600L..525600L }?.let { out.put("shiftMinutes", it.toInt()) }
        exactLongOrNull(prop.opt("shiftDays"))?.takeIf { it in -3650L..3650L }?.let { out.put("shiftDays", it.toInt()) }
        putExportBoolIfTrue(out, prop, "ambiguous")
        exactLongOrNull(prop.opt("targetYear"))?.takeIf { it in 1970L..9999L }?.let { out.put("targetYear", it.toInt()) }
        exactLongOrNull(prop.opt("targetMonth"))?.takeIf { it in 1L..12L }?.let { out.put("targetMonth", it.toInt()) }
        exactLongOrNull(prop.opt("targetDay"))?.takeIf { it in 1L..31L }?.let { out.put("targetDay", it.toInt()) }
        exactLongOrNull(prop.opt("hour"))?.takeIf { it in 0L..23L }?.let { out.put("hour", it.toInt()) }
        exactLongOrNull(prop.opt("minute"))?.takeIf { it in 0L..59L }?.let { out.put("minute", it.toInt()) }
        putExportString(out, prop, "period", 32)
        putExportBoolIfTrue(out, prop, "bareClock")
        exactLongOrNull(prop.opt("at"))?.takeIf { it in 0L..MAX_TIMESTAMP }?.let { out.put("at", it) }
        if (prop.opt("timed") is Boolean) out.put("timed", prop.getBoolean("timed"))
        putExportBoolIfTrue(out, prop, "dateOnly")
        putExportBoolIfTrue(out, prop, "clockOnly")
        putExportBoolIfTrue(out, prop, "cancelled")
        return out
    }

    private fun sanitizeChangeForExport(ch: JSONObject): JSONObject? {
        val id = (ch.opt("id") as? String)?.trim().orEmpty()
        val type = (ch.opt("type") as? String)?.trim().orEmpty()
        if (type.isEmpty() || type.length > 32) return null
        val out = JSONObject().put("type", type)
        if (isValidId(id)) out.put("id", id)
        putExportId(out, ch, "notice")
        putExportString(out, ch, "evidence", 500)
        for (key in listOf(
            "when", "before", "after",
            "oldEndAt", "newEndAt", "oldDeadlineAt", "newDeadlineAt",
            "oldEventAt", "newEventAt", "undoneAt"
        )) {
            exactLongOrNull(ch.opt(key))?.takeIf { it in 0L..MAX_TIMESTAMP }?.let { out.put(key, it) }
        }
        for (key in listOf(
            "oldTimed", "newTimed", "hadEndAt", "hadDeadlineAt", "hadEventAt",
            "oldDone", "newDone", "oldCancelled", "newCancelled",
            "oldNoticeQuiet", "oldNoticeNeedsConfirm", "oldNoticeArranged", "undone"
        )) {
            if (ch.opt(key) is Boolean) out.put(key, ch.getBoolean(key))
        }
        putExportString(out, ch, "oldPlace", 500)
        putExportString(out, ch, "newPlace", 500)
        putExportString(out, ch, "oldNote", 8000)
        putExportString(out, ch, "newNote", 8000)
        return out
    }

    // ---- Strict import validation helpers ----

    private fun isValidId(id: String): Boolean =
        id.length in 1..128 && id.none { it.code < 0x20 || it.code == 0x7F }

    private fun exactLongOrNull(v: Any?): Long? = when (v) {
        is Int -> v.toLong()
        is Long -> v
        is Short -> v.toLong()
        is Byte -> v.toLong()
        else -> null
    }

    private fun requireStrictString(obj: JSONObject, key: String, maxLen: Int): String {
        val v = obj.opt(key) as? String ?: throw InvalidItemException()
        if (v.length > maxLen) throw InvalidItemException()
        return v
    }

    private fun optStrictString(obj: JSONObject, key: String, maxLen: Int): String? {
        if (!obj.has(key) || obj.isNull(key)) return null
        val v = obj.opt(key) as? String ?: throw InvalidItemException()
        if (v.length > maxLen) throw InvalidItemException()
        return v
    }

    private fun optStrictId(obj: JSONObject, key: String): String? {
        val v = optStrictString(obj, key, 128)?.trim() ?: return null
        if (v.isEmpty()) return null
        if (!isValidId(v)) throw InvalidItemException()
        return v
    }

    private fun optStrictBoolean(obj: JSONObject, key: String, default: Boolean): Boolean {
        if (!obj.has(key) || obj.isNull(key)) return default
        return obj.opt(key) as? Boolean ?: throw InvalidItemException()
    }

    private fun optStrictBooleanOrNull(obj: JSONObject, key: String): Boolean? {
        if (!obj.has(key) || obj.isNull(key)) return null
        return obj.opt(key) as? Boolean ?: throw InvalidItemException()
    }

    private fun requireStrictLong(obj: JSONObject, key: String, min: Long, max: Long): Long {
        if (!obj.has(key) || obj.isNull(key)) throw InvalidItemException()
        val v = exactLongOrNull(obj.opt(key)) ?: throw InvalidItemException()
        if (v !in min..max) throw InvalidItemException()
        return v
    }

    private fun optStrictLong(obj: JSONObject, key: String, min: Long, max: Long): Long? {
        if (!obj.has(key) || obj.isNull(key)) return null
        val v = exactLongOrNull(obj.opt(key)) ?: throw InvalidItemException()
        if (v !in min..max) throw InvalidItemException()
        return v
    }

    private fun optStrictInt(obj: JSONObject, key: String, min: Int, max: Int): Int? {
        val v = optStrictLong(obj, key, min.toLong(), max.toLong()) ?: return null
        return v.toInt()
    }

    private fun parseStrictSubtasks(src: JSONObject): JSONArray? {
        if (!src.has("subtasks") || src.isNull("subtasks")) return null
        val arr = src.opt("subtasks") as? JSONArray ?: throw InvalidItemException()
        if (arr.length() > MAX_SUBTASKS) throw InvalidItemException()
        val out = JSONArray()
        for (i in 0 until arr.length()) {
            val sub = arr.opt(i) as? JSONObject ?: throw InvalidItemException()
            val title = requireStrictString(sub, "title", 300).trim()
            if (title.isEmpty()) throw InvalidItemException()
            val done = optStrictBoolean(sub, "done", false)
            out.put(JSONObject().put("title", title).put("done", done))
        }
        return out
    }

    private fun parseStrictRepeatDays(src: JSONObject): List<Int>? {
        if (!src.has("repeatDays") || src.isNull("repeatDays")) return null
        val arr = src.opt("repeatDays") as? JSONArray ?: throw InvalidItemException()
        if (arr.length() > 7) throw InvalidItemException()
        val set = LinkedHashSet<Int>()
        for (i in 0 until arr.length()) {
            val d = exactLongOrNull(arr.opt(i)) ?: throw InvalidItemException()
            if (d !in 1L..7L) throw InvalidItemException()
            set.add(d.toInt())
        }
        return set.sorted()
    }

    private fun parseStrictRemindLeads(src: JSONObject): List<Int>? {
        if (!src.has("remindLeads") || src.isNull("remindLeads")) return null
        val arr = src.opt("remindLeads") as? JSONArray ?: throw InvalidItemException()
        if (arr.length() > ReminderPlanner.MAX_REMINDER_SLOTS * 2) throw InvalidItemException()
        val leads = ArrayList<Int>(arr.length())
        for (i in 0 until arr.length()) {
            val m = exactLongOrNull(arr.opt(i)) ?: throw InvalidItemException()
            if (m !in Int.MIN_VALUE..Int.MAX_VALUE) throw InvalidItemException()
            val mi = m.toInt()
            if (mi !in ALLOWED_LEAD_SET) throw InvalidItemException()
            leads.add(mi)
        }
        return ReminderPlanner.normalizeLeadMinutes(leads)
    }

    private fun parseStrictTimeline(src: JSONObject): JSONArray? {
        if (!src.has("timeline") || src.isNull("timeline")) return null
        val arr = src.opt("timeline") as? JSONArray ?: throw InvalidItemException()
        if (arr.length() > MAX_TIMELINE) throw InvalidItemException()
        val out = JSONArray()
        for (i in 0 until arr.length()) {
            val entry = arr.opt(i) as? JSONObject ?: throw InvalidItemException()
            val sender = optStrictString(entry, "sender", 200) ?: ""
            val body = optStrictString(entry, "body", 32000) ?: ""
            val received = requireStrictLong(entry, "received", 0L, MAX_TIMESTAMP)
            val legacy = optStrictBoolean(entry, "legacy", false)
            val clean = JSONObject()
                .put("sender", sender)
                .put("body", body)
                .put("received", received)
                .put("images", JSONArray())
            if (legacy) clean.put("legacy", true)
            out.put(clean)
        }
        return out
    }

    private fun parseStrictSteps(src: JSONObject): JSONArray? {
        if (!src.has("steps") || src.isNull("steps")) return null
        val arr = src.opt("steps") as? JSONArray ?: throw InvalidItemException()
        if (arr.length() > MAX_STEPS) throw InvalidItemException()
        val out = JSONArray()
        for (i in 0 until arr.length()) {
            val step = arr.opt(i) as? JSONObject ?: throw InvalidItemException()
            val id = requireStrictString(step, "id", 128).trim()
            if (!isValidId(id)) throw InvalidItemException()
            val name = requireStrictString(step, "name", 500).trim()
            if (name.isEmpty()) throw InvalidItemException()
            val at = requireStrictLong(step, "at", 0L, MAX_TIMESTAMP)
            val endAt = optStrictLong(step, "endAt", 0L, MAX_TIMESTAMP)
            val timed = optStrictBoolean(step, "timed", false)
            val rawText = optStrictString(step, "raw", 4000) ?: ""
            val period = optStrictString(step, "period", 32)
            val timeKind = optStrictString(step, "timeKind", 32)?.trim()
            if (!timeKind.isNullOrEmpty() && timeKind !in TIME_KINDS) throw InvalidItemException()
            val place = optStrictString(step, "place", 500) ?: ""
            val tag = optStrictString(step, "tag", 64) ?: ""
            val confidence = optStrictInt(step, "confidence", 0, 100)
            val note = optStrictString(step, "note", 4000) ?: ""
            val created = optStrictLong(step, "created", 0L, MAX_TIMESTAMP)
            val group = optStrictString(step, "group", 200) ?: ""
            val sender = optStrictString(step, "sender", 200) ?: ""
            val parent = optStrictId(step, "parent")

            val clean = JSONObject()
                .put("id", id)
                .put("name", name)
                .put("raw", rawText)
                .put("at", at)
                .put("timed", timed)
                .put("place", place)
                .put("tag", tag)
                .put("note", note)
                .put("group", group)
                .put("sender", sender)
            if (endAt != null && endAt > at) clean.put("endAt", endAt)
            if (!period.isNullOrEmpty()) clean.put("period", period)
            if (!timeKind.isNullOrEmpty()) clean.put("timeKind", timeKind)
            if (confidence != null) clean.put("confidence", confidence)
            if (created != null) clean.put("created", created)
            if (parent != null) clean.put("parent", parent)
            out.put(clean)
        }
        return out
    }

    private fun parseStrictAiSteps(src: JSONObject): JSONArray? {
        if (!src.has("aiSteps") || src.isNull("aiSteps")) return null
        val arr = src.opt("aiSteps") as? JSONArray ?: throw InvalidItemException()
        if (arr.length() > MAX_STEPS) throw InvalidItemException()
        val out = JSONArray()
        for (i in 0 until arr.length()) {
            val step = arr.opt(i) as? JSONObject ?: throw InvalidItemException()
            val name = requireStrictString(step, "name", 500).trim()
            val rawText = requireStrictString(step, "raw", 4000).trim()
            if (name.isEmpty() || rawText.isEmpty()) throw InvalidItemException()
            val at = requireStrictLong(step, "at", 1L, MAX_TIMESTAMP)
            val timed = optStrictBoolean(step, "timed", false)
            val place = optStrictString(step, "place", 500) ?: ""
            val timeKind = optStrictString(step, "timeKind", 32)?.trim()
            if (!timeKind.isNullOrEmpty() && timeKind !in TIME_KINDS) throw InvalidItemException()
            val confidence = optStrictInt(step, "confidence", 0, 100)

            val clean = JSONObject()
                .put("name", name)
                .put("raw", rawText)
                .put("at", at)
                .put("timed", timed)
                .put("place", place)
            if (!timeKind.isNullOrEmpty()) clean.put("timeKind", timeKind)
            if (confidence != null) clean.put("confidence", confidence)
            out.put(clean)
        }
        return out
    }

    private fun parseStrictProposal(src: JSONObject): JSONObject? {
        if (!src.has("proposal") || src.isNull("proposal")) return null
        val prop = src.opt("proposal") as? JSONObject ?: throw InvalidItemException()
        val type = requireStrictString(prop, "type", 32).trim()
        if (type !in PROPOSAL_TYPES) throw InvalidItemException()
        val value = optStrictString(prop, "value", 500) ?: ""
        val cue = optStrictString(prop, "cue", 100)
        val shiftMinutes = optStrictInt(prop, "shiftMinutes", -525600, 525600)
        val shiftDays = optStrictInt(prop, "shiftDays", -3650, 3650)
        val ambiguous = optStrictBooleanOrNull(prop, "ambiguous")
        val targetYear = optStrictInt(prop, "targetYear", 1970, 9999)
        val targetMonth = optStrictInt(prop, "targetMonth", 1, 12)
        val targetDay = optStrictInt(prop, "targetDay", 1, 31)
        val hour = optStrictInt(prop, "hour", 0, 23)
        val minute = optStrictInt(prop, "minute", 0, 59)
        val period = optStrictString(prop, "period", 32)
        val bareClock = optStrictBooleanOrNull(prop, "bareClock")
        val at = optStrictLong(prop, "at", 0L, MAX_TIMESTAMP)
        val timed = optStrictBooleanOrNull(prop, "timed")
        val dateOnly = optStrictBooleanOrNull(prop, "dateOnly")
        val clockOnly = optStrictBooleanOrNull(prop, "clockOnly")
        val cancelled = optStrictBooleanOrNull(prop, "cancelled")

        val out = JSONObject()
            .put("type", type)
            .put("value", value)
        if (!cue.isNullOrEmpty()) out.put("cue", cue)
        if (shiftMinutes != null) out.put("shiftMinutes", shiftMinutes)
        if (shiftDays != null) out.put("shiftDays", shiftDays)
        if (ambiguous == true) out.put("ambiguous", true)
        if (targetYear != null) out.put("targetYear", targetYear)
        if (targetMonth != null) out.put("targetMonth", targetMonth)
        if (targetDay != null) out.put("targetDay", targetDay)
        if (hour != null) out.put("hour", hour)
        if (minute != null) out.put("minute", minute)
        if (!period.isNullOrEmpty()) out.put("period", period)
        if (bareClock == true) out.put("bareClock", true)
        if (at != null) out.put("at", at)
        if (timed != null) out.put("timed", timed)
        if (dateOnly == true) out.put("dateOnly", true)
        if (clockOnly == true) out.put("clockOnly", true)
        if (cancelled == true) out.put("cancelled", true)
        return out
    }

    private fun parseStrictChanges(src: JSONObject): JSONArray? {
        if (!src.has("changes") || src.isNull("changes")) return null
        val arr = src.opt("changes") as? JSONArray ?: throw InvalidItemException()
        if (arr.length() > MAX_CHANGES) throw InvalidItemException()
        val out = JSONArray()
        for (i in 0 until arr.length()) {
            val ch = arr.opt(i) as? JSONObject ?: throw InvalidItemException()
            val type = requireStrictString(ch, "type", 32).trim()
            if (type.isEmpty()) throw InvalidItemException()
            val clean = JSONObject().put("type", type)
            optStrictId(ch, "id")?.let { clean.put("id", it) }
            optStrictId(ch, "notice")?.let { clean.put("notice", it) }
            optStrictString(ch, "evidence", 500)?.let { clean.put("evidence", it) }
            for (key in listOf(
                "when", "before", "after",
                "oldEndAt", "newEndAt", "oldDeadlineAt", "newDeadlineAt",
                "oldEventAt", "newEventAt", "undoneAt"
            )) {
                optStrictLong(ch, key, 0L, MAX_TIMESTAMP)?.let { clean.put(key, it) }
            }
            for (key in listOf(
                "oldTimed", "newTimed", "hadEndAt", "hadDeadlineAt", "hadEventAt",
                "oldDone", "newDone", "oldCancelled", "newCancelled",
                "oldNoticeQuiet", "oldNoticeNeedsConfirm", "oldNoticeArranged", "undone"
            )) {
                optStrictBooleanOrNull(ch, key)?.let { clean.put(key, it) }
            }
            optStrictString(ch, "oldPlace", 500)?.let { clean.put("oldPlace", it) }
            optStrictString(ch, "newPlace", 500)?.let { clean.put("newPlace", it) }
            optStrictString(ch, "oldNote", 8000)?.let { clean.put("oldNote", it) }
            optStrictString(ch, "newNote", 8000)?.let { clean.put("newNote", it) }
            out.put(clean)
        }
        return out
    }
}
