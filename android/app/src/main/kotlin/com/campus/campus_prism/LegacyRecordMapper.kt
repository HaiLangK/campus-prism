package com.campus.noticetodo.service

import com.campus.noticetodo.analyzer.RuleBasedAnalyzer
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

data class NormalizedLegacyRecord(
    val id: String,
    val name: String,
    val place: String,
    val note: String,
    val raw: String,
    val at: Long,
    val endAt: Long,
    val timed: Boolean,
    val created: Long,
    val tag: String,
    val source: String,
    val group: String,
    val sender: String,
    val inbox: Boolean,
    val active: Boolean,
    val done: Boolean
)

object LegacyRecordMapper {
    val VALID_TAGS = listOf("事务通知", "学院讲座", "课程考试", "活动竞赛", "评奖评优")

    private val dateTimePatterns = listOf(
        DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss"),
        DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm"),
        DateTimeFormatter.ofPattern("yyyy/MM/dd HH:mm:ss"),
        DateTimeFormatter.ofPattern("yyyy/MM/dd HH:mm")
    )
    private val datePatterns = listOf(
        DateTimeFormatter.ofPattern("yyyy-MM-dd"),
        DateTimeFormatter.ofPattern("yyyy/MM/dd")
    )

    fun normalizeTag(rawTag: String?, fallbackText: String): String {
        val clean = rawTag?.trim().orEmpty()
        if (clean in VALID_TAGS) return clean
        val combined = "$clean $fallbackText"
        return when {
            combined.contains("讲座") || combined.contains("学术") || combined.contains("报告") || combined.contains("论坛") -> "学院讲座"
            combined.contains("考试") || combined.contains("课程") || combined.contains("调课") || combined.contains("作业") || combined.contains("实验") -> "课程考试"
            combined.contains("奖学") || combined.contains("助学") || combined.contains("评优") || combined.contains("评奖") || combined.contains("资助") -> "评奖评优"
            combined.contains("竞赛") || combined.contains("活动") || combined.contains("比赛") || combined.contains("志愿") || combined.contains("招募") -> "活动竞赛"
            else -> "事务通知"
        }
    }

    fun normalizeSource(rawSource: String?): String {
        val clean = rawSource?.trim().orEmpty()
        return when {
            clean.isEmpty() -> "旧版导入"
            clean.equals("Rule", ignoreCase = true) -> "本地规则"
            clean.equals("Manual", ignoreCase = true) -> "手动添加"
            clean.equals("AI", ignoreCase = true) -> "AI"
            else -> clean
        }
    }

    fun parseBoolean(value: Any?): Boolean? = when (value) {
        is Boolean -> value
        is Number -> value.toInt() != 0
        is String -> when (value.trim().lowercase()) {
            "true", "1", "yes", "done", "completed", "finished" -> true
            "false", "0", "no", "pending", "open", "todo", "active" -> false
            else -> null
        }
        else -> null
    }

    fun parseTimestamp(value: Any?, zoneId: ZoneId = ZoneId.systemDefault()): Pair<Long, Boolean>? {
        when (value) {
            null -> return null
            is Number -> {
                val raw = value.toLong()
                if (raw <= 0L) return null
                val millis = if (raw < 100_000_000_000L) raw * 1000L else raw
                val dt = Instant.ofEpochMilli(millis).atZone(zoneId).toLocalDateTime()
                val timed = dt.hour != 0 || dt.minute != 0 || dt.second != 0
                return millis to timed
            }
            is String -> {
                val s = value.trim()
                if (s.isEmpty()) return null
                s.toLongOrNull()?.let { return parseTimestamp(it, zoneId) }
                runCatching { Instant.parse(s).toEpochMilli() }.getOrNull()?.let { return it to true }
                runCatching { OffsetDateTime.parse(s).toInstant().toEpochMilli() }.getOrNull()?.let { return it to true }
                for (fmt in dateTimePatterns) {
                    runCatching { LocalDateTime.parse(s, fmt).atZone(zoneId).toInstant().toEpochMilli() }
                        .getOrNull()?.let { return it to true }
                }
                for (fmt in datePatterns) {
                    runCatching { LocalDate.parse(s, fmt).atStartOfDay(zoneId).toInstant().toEpochMilli() }
                        .getOrNull()?.let { return it to false }
                }
                val parsed = RuleBasedAnalyzer.extractTime(s)
                if (parsed.startTimeMillis > 0L) {
                    return parsed.startTimeMillis to s.contains(Regex("""\d{1,2}[:：点]"""))
                }
                return null
            }
            else -> return null
        }
    }

    fun fingerprint(name: String, at: Long, raw: String, group: String): String {
        val input = "${name.trim().lowercase()}|$at|${raw.trim()}|${group.trim().lowercase()}"
        val bytes = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return bytes.joinToString("") { "%02x".format(it) }
    }

    private fun firstString(map: Map<String, Any?>, vararg keys: String): String {
        for (key in keys) {
            val v = map[key] ?: continue
            val s = v.toString().trim()
            if (s.isNotEmpty() && !s.equals("null", ignoreCase = true)) return s
        }
        return ""
    }

    private fun firstValue(map: Map<String, Any?>, vararg keys: String): Any? {
        for (key in keys) {
            if (map.containsKey(key) && map[key] != null) return map[key]
        }
        return null
    }

    fun mapRecord(
        map: Map<String, Any?>,
        defaultInbox: Boolean = false,
        defaultActive: Boolean = true,
        nowMillis: Long = System.currentTimeMillis(),
        zoneId: ZoneId = ZoneId.systemDefault()
    ): NormalizedLegacyRecord? {
        val raw = firstString(map, "raw", "rawNotice", "rawContent", "rawText", "originalText", "originalContent", "noticeContent", "message")
        val explicitName = firstString(map, "name", "title", "subject", "eventTitle")
        val analyzed = if (explicitName.isEmpty() && raw.isNotEmpty()) RuleBasedAnalyzer.analyze(raw) else null
        val name = explicitName.ifEmpty { analyzed?.title.orEmpty() }.trim()
        if (name.isEmpty()) return null

        val note = firstString(map, "note", "summary", "description", "content", "remark", "detail")
            .ifEmpty { analyzed?.summary.orEmpty() }
        val place = firstString(map, "place", "location", "venue", "address")
            .ifEmpty { analyzed?.location.orEmpty() }
            .takeUnless { it == "未指定地点" }.orEmpty()
        val group = firstString(map, "group", "groupName", "sourceGroup", "chatName", "fromGroup")
            .ifEmpty { "旧版导入" }
        val sender = firstString(map, "sender", "senderName", "author", "fromUser")

        val datePart = firstString(map, "date")
        val timePart = firstString(map, "time")
        val combinedDateTime = when {
            datePart.isNotEmpty() && timePart.isNotEmpty() && timePart != "全天" -> "$datePart $timePart"
            datePart.isNotEmpty() -> datePart
            else -> null
        }

        val parsedAt = parseTimestamp(
            firstValue(map, "at", "startTimeMillis", "startTime", "dueTime", "deadline", "eventTime", "triggerAt")
                ?: combinedDateTime,
            zoneId
        ) ?: analyzed?.startTimeMillis?.takeIf { it > 0L }?.let { it to true }

        val parsedCreated = parseTimestamp(
            firstValue(map, "created", "createdAt", "createTime", "receivedAt", "receiveTime", "timestamp"),
            zoneId
        )
        val created = parsedCreated?.first ?: parsedAt?.first ?: nowMillis
        val at = parsedAt?.first ?: created

        val explicitTimed = parseBoolean(firstValue(map, "timed", "hasTime"))
            ?: parseBoolean(firstValue(map, "allDay", "isAllDay"))?.let { !it }
        val timed = explicitTimed ?: parsedAt?.second ?: false

        val parsedEnd = parseTimestamp(firstValue(map, "endAt", "endTimeMillis", "endTime"), zoneId)
        val endAt = parsedEnd?.first?.takeIf { it > at }
            ?: analyzed?.endTimeMillis?.takeIf { it > at }
            ?: 0L

        val status = firstString(map, "status").uppercase()
        val done = parseBoolean(firstValue(map, "done", "isDone", "isCompleted", "completed", "finished"))
            ?: (status == "DONE" || status == "COMPLETED" || status == "FINISHED")
        val inbox = parseBoolean(firstValue(map, "inbox", "isInbox"))
            ?: (defaultInbox || (raw.isNotEmpty() && (map.containsKey("groupName") || map.containsKey("receivedAt"))))
        val active = parseBoolean(firstValue(map, "active", "isActive", "addedToTodo", "isConfirmed", "confirmed"))
            ?: when (status) {
                "PENDING", "INBOX", "UNCONFIRMED" -> false
                else -> defaultActive
            }

        val tag = normalizeTag(
            firstString(map, "tag", "category", "suggestedCategory", "type"),
            "$name $note $raw"
        )
        val source = normalizeSource(firstString(map, "source", "parseSource"))
        val fp = fingerprint(name, if (parsedAt == null && parsedCreated == null) 0L else at, raw, group)
        val id = firstString(map, "id", "uid", "uuid", "recordId")
            .ifEmpty { "legacy_${fp.take(16)}" }

        return NormalizedLegacyRecord(
            id = id,
            name = name.take(200),
            place = place.take(120),
            note = note.take(4000),
            raw = raw.take(32000),
            at = at,
            endAt = endAt,
            timed = timed,
            created = created,
            tag = tag,
            source = source,
            group = group.take(120),
            sender = sender.take(80),
            inbox = inbox,
            active = active,
            done = done
        )
    }
}
