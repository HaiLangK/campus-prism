package com.campus.campus_prism

import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import com.campus.noticetodo.service.LegacyRecordMapper
import com.campus.noticetodo.service.NormalizedLegacyRecord
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID

internal data class ImportPlan(
    val format: String,
    val total: Int,
    val records: List<NormalizedLegacyRecord>,
    val skipped: Int,
    val invalid: Int
) {
    fun toPreviewJson(): JSONObject {
        val samples = JSONArray()
        for (r in records.take(5)) {
            samples.put(
                JSONObject()
                    .put("name", r.name)
                    .put("tag", r.tag)
                    .put("group", r.group)
                    .put("active", r.active)
                    .put("inbox", r.inbox)
            )
        }
        return JSONObject()
            .put("format", format)
            .put("total", total)
            .put("imported", records.size)
            .put("skipped", skipped)
            .put("invalid", invalid)
            .put("samples", samples)
    }
}

internal object LegacyStorageBridge {
    private const val MAX_IMPORT_BYTES = 16 * 1024 * 1024
    private val SQLITE_MAGIC = "SQLite format 3\u0000".toByteArray(Charsets.US_ASCII)

    private data class Candidate(
        val obj: JSONObject,
        val defaultInbox: Boolean,
        val defaultActive: Boolean
    )

    fun recordToJson(r: NormalizedLegacyRecord): JSONObject {
        val obj = JSONObject()
            .put("id", r.id)
            .put("name", r.name)
            .put("place", r.place)
            .put("note", r.note)
            .put("raw", r.raw)
            .put("at", r.at)
            .put("timed", r.timed)
            .put("created", r.created)
            .put("tag", r.tag)
            .put("source", r.source)
            .put("group", r.group)
            .put("sender", r.sender)
            .put("inbox", r.inbox)
            .put("active", r.active)
            .put("done", r.done)
            .put("images", JSONArray())
        if (r.endAt > r.at) obj.put("endAt", r.endAt)
        return obj
    }

    fun planImport(
        rawJson: String,
        existingItems: List<JSONObject>,
        nowMillis: Long = System.currentTimeMillis()
    ): ImportPlan {
        val trimmed = rawJson.trim().removePrefix("\uFEFF")
        require(trimmed.isNotEmpty()) { "请输入或选择有效的旧版备份数据" }
        val root = JSONTokener(trimmed).nextValue()
        val candidates = mutableListOf<Candidate>()
        var detectedFormat = "旧版 JSON 数据"

        when (root) {
            is JSONArray -> {
                detectedFormat = "旧版 JSON 列表"
                collectArray(root, false, true, candidates)
            }
            is JSONObject -> {
                val explicitFormat = root.optString("format").trim()
                var matchedContainer = false
                if (root.has("items") && root.opt("items") is JSONArray) {
                    detectedFormat = explicitFormat.ifEmpty { "Prism JSON 备份" }
                    collectArray(root.getJSONArray("items"), false, true, candidates)
                    matchedContainer = true
                }
                for (key in listOf("todos", "tasks", "events", "records", "data")) {
                    if (root.has(key) && root.opt(key) is JSONArray) {
                        if (!matchedContainer) {
                            detectedFormat = explicitFormat.ifEmpty { "旧版待办 JSON" }
                        }
                        collectArray(root.getJSONArray(key), false, true, candidates)
                        matchedContainer = true
                    }
                }
                for (key in listOf("notices", "raw_notices", "inbox", "messages")) {
                    if (root.has(key) && root.opt(key) is JSONArray) {
                        if (!matchedContainer) {
                            detectedFormat = explicitFormat.ifEmpty { "旧版通知 JSON" }
                        }
                        collectArray(root.getJSONArray(key), true, false, candidates)
                        matchedContainer = true
                    }
                }
                if (!matchedContainer) {
                    if (root.has("name") || root.has("title") || root.has("raw") || root.has("rawContent")) {
                        detectedFormat = explicitFormat.ifEmpty { "单条旧版记录 JSON" }
                        candidates.add(Candidate(root, false, true))
                    } else {
                        throw IllegalArgumentException("未识别的 JSON 结构，请确认包含 items / todos / notices 数据")
                    }
                }
            }
            else -> throw IllegalArgumentException("备份数据必须是 JSON 对象或数组")
        }

        // A linked notice and its task share a single row in Prism.
        val linked = candidates.filter { !it.defaultInbox && it.obj.has("id") }
            .associateBy { it.obj.optString("id") }
        val merged = mutableSetOf<JSONObject>()
        for (candidate in candidates) {
            if (!candidate.defaultInbox) continue
            val notice = candidate.obj
            val todo = linked[notice.optString("generatedTodoId")]?.obj
            if (todo != null) {
                todo.put("inbox", true)
                val body = notice.optString("content")
                val original = todo.optString("rawNotice")
                if (body.isNotBlank() && !original.contains(body))
                    todo.put("rawNotice", listOf(original,body).filter { it.isNotBlank() }.joinToString("\n"))
                for (field in listOf("groupName","senderName"))
                    if (todo.optString(field).isBlank()) todo.put(field,notice.optString(field))
                merged.add(notice)
            } else if (notice.has("content")) {
                if (notice.optString("raw").isBlank()) notice.put("raw", notice.optString("content"))
                if (notice.opt("id") is Number) notice.put("id","legacy_notice_" + notice.optString("id"))
            }
        }
        val existingIds = mutableSetOf<String>()
        val existingFps = mutableSetOf<String>()
        for (item in existingItems) {
            val id = item.optString("id").trim()
            if (id.isNotEmpty()) existingIds.add(id)
            val fp = LegacyRecordMapper.fingerprint(
                name = item.optString("name"),
                at = item.optLong("at", 0L),
                raw = item.optString("raw"),
                group = item.optString("group", "手动添加")
            )
            existingFps.add(fp)
        }

        val records = mutableListOf<NormalizedLegacyRecord>()
        var skipped = 0
        var invalid = 0
        for (candidate in candidates) {
            if (candidate.obj in merged) continue
            val map = jsonObjectToMap(candidate.obj)
            val mapped = LegacyRecordMapper.mapRecord(
                map = map,
                defaultInbox = candidate.defaultInbox,
                defaultActive = candidate.defaultActive,
                nowMillis = nowMillis
            )
            if (mapped == null) {
                invalid++
                continue
            }
            val fp = LegacyRecordMapper.fingerprint(mapped.name, mapped.at, mapped.raw, mapped.group)
            if (mapped.id in existingIds || fp in existingFps) {
                skipped++
                continue
            }
            existingIds.add(mapped.id)
            existingFps.add(fp)
            records.add(mapped)
        }

        return ImportPlan(
            format = detectedFormat,
            total = candidates.size,
            records = records,
            skipped = skipped,
            invalid = invalid
        )
    }

    fun readSafFile(context: Context, uri: Uri): Pair<String, String> {
        val bytes = context.contentResolver.openInputStream(uri)?.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(16 * 1024)
            var total = 0
            while (true) {
                val read = input.read(buf)
                if (read <= 0) break
                total += read
                if (total > MAX_IMPORT_BYTES) {
                    throw IllegalArgumentException("文件超过 16MB 限制，请选择较小的备份文件")
                }
                out.write(buf, 0, read)
            }
            out.toByteArray()
        } ?: throw IllegalArgumentException("无法读取所选文件")

        if (bytes.isEmpty()) throw IllegalArgumentException("所选文件为空")

        if (isSqliteFile(bytes)) {
            val jsonText = extractSqliteAsJson(context, bytes)
            return jsonText to "旧版 SQLite 数据库"
        }

        val text = bytes.toString(Charsets.UTF_8).trim().removePrefix("\uFEFF")
        if (!text.startsWith("{") && !text.startsWith("[")) {
            throw IllegalArgumentException("仅支持 JSON 备份文件或 SQLite (.db) 数据库文件")
        }
        return text to "JSON 备份文件"
    }

    private fun isSqliteFile(bytes: ByteArray): Boolean {
        if (bytes.size < SQLITE_MAGIC.size) return false
        for (i in SQLITE_MAGIC.indices) {
            if (bytes[i] != SQLITE_MAGIC[i]) return false
        }
        return true
    }

    private fun extractSqliteAsJson(context: Context, bytes: ByteArray): String {
        val tmp = File(context.applicationContext.cacheDir, "legacy_import_${UUID.randomUUID()}.db")
        try {
            tmp.writeBytes(bytes)
            val prismItems = JSONArray()
            val todos = JSONArray()
            val notices = JSONArray()

            SQLiteDatabase.openDatabase(tmp.absolutePath, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                val tables = mutableListOf<String>()
                db.rawQuery(
                    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%' AND name NOT LIKE 'room_%'",
                    null
                ).use { c ->
                    while (c.moveToNext()) tables.add(c.getString(0))
                }

                // The original Room database stores categories separately. Never
                // infer a task from a category row just because it has a name.
                val categories = mutableMapOf<Long, String>()
                if ("categories" in tables) {
                    db.rawQuery("SELECT id,name FROM categories", null).use { rows ->
                        while (rows.moveToNext()) categories[rows.getLong(0)] = rows.getString(1).orEmpty()
                    }
                }
                for (table in tables) {
                    if (table.lowercase() !in setOf("todos","tasks","items","events","records","raw_notices","notices","messages","inbox","todo","notice")) continue
                    val safeTable = table.replace("\"", "\"\"")
                    db.rawQuery("SELECT * FROM \"$safeTable\"", null).use { cursor ->
                        val cols = cursor.columnNames
                        val lowerCols = cols.map { it.lowercase() }.toSet()
                        if (table.equals("items", ignoreCase = true) && "data" in lowerCols) {
                            val dataIdx = cursor.getColumnIndex("data")
                            while (cursor.moveToNext()) {
                                val raw = cursor.getString(dataIdx) ?: continue
                                runCatching { JSONObject(raw) }.getOrNull()?.let { prismItems.put(it) }
                            }
                        } else if (hasRecognizableColumns(lowerCols)) {
                            val isNoticeTable = table.contains("notice", ignoreCase = true) ||
                                table.contains("inbox", ignoreCase = true) ||
                                table.contains("message", ignoreCase = true)
                            val target = if (isNoticeTable) notices else todos
                            while (cursor.moveToNext()) {
                                val row = cursorRowToJson(cursor, cols)
                                categories[row.optLong("categoryId", -1)]?.let { row.put("category", it) }
                                target.put(row)
                            }
                        }
                    }
                }
            }

            if (prismItems.length() == 0 && todos.length() == 0 && notices.length() == 0) {
                throw IllegalArgumentException("数据库中未找到可识别的旧版待办或通知记录")
            }
            return JSONObject()
                .put("format", "旧版 SQLite 数据库")
                .put("items", prismItems)
                .put("todos", todos)
                .put("notices", notices)
                .toString()
        } finally {
            if (tmp.exists()) tmp.delete()
        }
    }

    private fun hasRecognizableColumns(cols: Set<String>): Boolean =
        cols.any {
            it in setOf(
                "name", "title", "subject", "eventtitle",
                "raw", "rawcontent", "rawtext", "originaltext", "content", "noticecontent"
            )
        }

    private fun cursorRowToJson(cursor: Cursor, cols: Array<String>): JSONObject {
        val obj = JSONObject()
        for (i in cols.indices) {
            when (cursor.getType(i)) {
                Cursor.FIELD_TYPE_INTEGER -> obj.put(cols[i], cursor.getLong(i))
                Cursor.FIELD_TYPE_FLOAT -> obj.put(cols[i], cursor.getDouble(i))
                Cursor.FIELD_TYPE_STRING -> obj.put(cols[i], cursor.getString(i))
                else -> Unit
            }
        }
        return obj
    }

    private fun collectArray(
        array: JSONArray,
        defaultInbox: Boolean,
        defaultActive: Boolean,
        out: MutableList<Candidate>
    ) {
        for (i in 0 until array.length()) {
            val item = array.optJSONObject(i) ?: continue
            out.add(Candidate(item, defaultInbox, defaultActive))
        }
    }

    private fun jsonObjectToMap(obj: JSONObject): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            val v = obj.opt(k)
            map[k] = if (v == null || v === JSONObject.NULL) null else v
        }
        return map
    }
}
