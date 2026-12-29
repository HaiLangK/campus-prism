package com.campus.noticetodo.service

import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

data class CalendarEventSpec(
    val title: String,
    val description: String,
    val location: String,
    val beginMillis: Long,
    val endMillis: Long,
    val allDay: Boolean
)

object CalendarIntentSpec {
    const val DEFAULT_DURATION_MS = 60 * 60 * 1000L
    const val MAX_DURATION_MS = 24 * 60 * 60 * 1000L

    fun fromItem(
        name: String,
        note: String = "",
        raw: String = "",
        place: String = "",
        group: String = "",
        atMillis: Long,
        endAtMillis: Long = 0L,
        timed: Boolean = false,
        zoneId: ZoneId = ZoneId.systemDefault()
    ): CalendarEventSpec {
        val safeTitle = name.trim().ifEmpty { "校园待办" }
        val safeLocation = place.trim().takeUnless { it == "未指定地点" }.orEmpty()
        val parts = mutableListOf<String>()
        val cleanNote = note.trim()
        val cleanRaw = raw.trim()
        val cleanGroup = group.trim()
        if (cleanNote.isNotEmpty()) parts.add(cleanNote)
        if (cleanRaw.isNotEmpty() && cleanRaw != cleanNote) {
            parts.add("通知原文：\n${cleanRaw.take(1000)}")
        }
        if (cleanGroup.isNotEmpty() && cleanGroup != "手动添加") {
            parts.add("来源：$cleanGroup")
        }
        val description = parts.joinToString("\n\n")

        if (!timed) {
            val localDate = Instant.ofEpochMilli(atMillis).atZone(zoneId).toLocalDate()
            val beginUtc = localDate.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
            val endUtc = localDate.plusDays(1).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
            return CalendarEventSpec(
                title = safeTitle,
                description = description,
                location = safeLocation,
                beginMillis = beginUtc,
                endMillis = endUtc,
                allDay = true
            )
        }

        val end = if (endAtMillis > atMillis && endAtMillis - atMillis <= MAX_DURATION_MS) {
            endAtMillis
        } else {
            atMillis + DEFAULT_DURATION_MS
        }
        return CalendarEventSpec(
            title = safeTitle,
            description = description,
            location = safeLocation,
            beginMillis = atMillis,
            endMillis = end,
            allDay = false
        )
    }
}
