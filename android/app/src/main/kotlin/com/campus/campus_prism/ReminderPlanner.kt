package com.campus.noticetodo.service

import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs

data class ReminderConfig @JvmOverloads constructor(
    val enabled: Boolean = true,
    val defaultLeadMinutes: Int = 30,
    val allDayHour: Int = 8,
    val allDayMinute: Int = 30,
    val defaultLeadMinutesList: List<Int> = emptyList()
)

data class ReminderPlan @JvmOverloads constructor(
    val taskId: String,
    val title: String,
    val body: String,
    val triggerAtMillis: Long,
    val triggerKey: String,
    val requestCode: Int,
    val leadMinutes: Int = 0
)

/**
 * 本地提醒规划器（纯 JVM 可测）：
 * - 支持定时任务提前提醒与全天任务定时提醒
 * - 支持单条任务多提前量 remindLeads（非空时覆盖旧版 remindMinutes）或关闭提醒
 * - 自动折叠全天任务映射到同一触发时刻的重复提醒
 * - 基于确定性 triggerKey 防止重复提醒
 */
object ReminderPlanner {
    val ALLOWED_LEAD_MINUTES = listOf(0, 10, 15, 30, 60, 120, 1440)
    private val ALLOWED_LEAD_SET = ALLOWED_LEAD_MINUTES.toSet()
    const val MAX_REMINDER_SLOTS = 7

    fun stableRequestCode(taskId: String): Int {
        var h = 1125899907
        for (ch in taskId) {
            h = 31 * h + ch.code
        }
        val mod = if (h == Int.MIN_VALUE) 0 else abs(h) % 900_000
        return 10_000 + mod
    }

    fun stableRequestCode(taskId: String, slot: Int): Int {
        val base = stableRequestCode(taskId)
        val safeSlot = slot.coerceIn(0, MAX_REMINDER_SLOTS - 1)
        return base + safeSlot * 1_000_000
    }

    fun slotForLead(leadMinutes: Int): Int {
        val idx = ALLOWED_LEAD_MINUTES.indexOf(leadMinutes)
        return if (idx >= 0) idx else 0
    }

    fun normalizeLeadMinutes(leads: Collection<Int>?): List<Int> {
        if (leads.isNullOrEmpty()) return emptyList()
        val selected = leads.asSequence()
            .filter { it in ALLOWED_LEAD_SET }
            .toSet()
        if (selected.isEmpty()) return emptyList()
        return ALLOWED_LEAD_MINUTES.filter { it in selected }
    }

    fun resolveEffectiveLeads(
        taskRemindMinutes: Int?,
        taskRemindLeads: Collection<Int>?,
        config: ReminderConfig
    ): List<Int> {
        if (!config.enabled) return emptyList()
        val explicitLeads = normalizeLeadMinutes(taskRemindLeads)
        if (explicitLeads.isNotEmpty()) return explicitLeads
        if (taskRemindMinutes != null) {
            return if (taskRemindMinutes < 0) emptyList() else listOf(taskRemindMinutes)
        }
        val defaultLeads = normalizeLeadMinutes(config.defaultLeadMinutesList)
        if (defaultLeads.isNotEmpty()) return defaultLeads
        return if (config.defaultLeadMinutes < 0) emptyList() else listOf(config.defaultLeadMinutes)
    }

    fun triggerKey(taskId: String, triggerAtMillis: Long): String =
        "$taskId@${triggerAtMillis / 60_000L}"

    fun computeTriggerTime(
        atMillis: Long,
        timed: Boolean,
        leadMinutes: Int,
        config: ReminderConfig,
        zoneId: ZoneId = ZoneId.systemDefault()
    ): Long {
        if (atMillis <= 0L) return 0L
        val safeLead = leadMinutes.coerceAtLeast(0)
        if (timed) {
            return atMillis - safeLead * 60_000L
        }
        val date = Instant.ofEpochMilli(atMillis).atZone(zoneId).toLocalDate()
        val morning = date.atTime(config.allDayHour.coerceIn(0, 23), config.allDayMinute.coerceIn(0, 59))
            .atZone(zoneId).toInstant().toEpochMilli()
        return if (safeLead >= 1440) {
            date.minusDays(1).atTime(20, 0).atZone(zoneId).toInstant().toEpochMilli()
        } else {
            morning
        }
    }

    private fun buildConfiguredPlans(
        taskId: String,
        title: String,
        place: String,
        timeKind: String,
        atMillis: Long,
        timed: Boolean,
        active: Boolean,
        done: Boolean,
        taskRemindMinutes: Int?,
        taskRemindLeads: Collection<Int>?,
        config: ReminderConfig,
        zoneId: ZoneId
    ): List<ReminderPlan> {
        if (!config.enabled || !active || done || taskId.isBlank() || atMillis <= 0L) return emptyList()

        val explicitLeads = normalizeLeadMinutes(taskRemindLeads)
        val defaultLeads = normalizeLeadMinutes(config.defaultLeadMinutesList)
        val useMultiSlots: Boolean
        val effectiveLeads: List<Int>
        when {
            explicitLeads.isNotEmpty() -> {
                useMultiSlots = true
                effectiveLeads = explicitLeads
            }
            taskRemindMinutes != null -> {
                if (taskRemindMinutes < 0) return emptyList()
                useMultiSlots = false
                effectiveLeads = listOf(taskRemindMinutes)
            }
            defaultLeads.isNotEmpty() -> {
                useMultiSlots = true
                effectiveLeads = defaultLeads
            }
            else -> {
                if (config.defaultLeadMinutes < 0) return emptyList()
                useMultiSlots = false
                effectiveLeads = listOf(config.defaultLeadMinutes)
            }
        }

        // Deduplicate triggers mapping to the same minute bucket (e.g. all-day <1440 leads).
        val uniqueByKey = LinkedHashMap<String, Pair<Int, Long>>()
        for (lead in effectiveLeads) {
            val triggerAt = computeTriggerTime(atMillis, timed, lead, config, zoneId)
            if (triggerAt <= 0L) continue
            val key = triggerKey(taskId, triggerAt)
            if (!uniqueByKey.containsKey(key)) {
                uniqueByKey[key] = lead to triggerAt
            }
        }
        if (uniqueByKey.isEmpty()) return emptyList()

        val safeTitle = title.trim().ifEmpty { "校园待办" }
        val kindLabel = when (timeKind) {
            "deadline" -> "即将截止"
            "event" -> "活动即将开始"
            else -> "待办提醒"
        }
        val safePlace = place.trim().takeUnless { it.isEmpty() || it == "未指定地点" }

        return uniqueByKey.entries
            .sortedWith(compareBy<Map.Entry<String, Pair<Int, Long>>> { it.value.second }.thenByDescending { it.value.first })
            .map { (key, pair) ->
                val (lead, triggerAt) = pair
                val leadLabel = when {
                    !timed && lead >= 1440 -> "明日全天待办"
                    !timed -> "今日全天待办"
                    lead == 0 -> "已到设定时间"
                    lead >= 1440 -> "提前 1 天提醒"
                    lead >= 60 && lead % 60 == 0 -> "提前 ${lead / 60} 小时提醒"
                    else -> "提前 $lead 分钟提醒"
                }
                val body = listOfNotNull(kindLabel, leadLabel, safePlace).joinToString(" · ")
                val requestCode = if (useMultiSlots) {
                    stableRequestCode(taskId, slotForLead(lead))
                } else {
                    stableRequestCode(taskId)
                }
                ReminderPlan(
                    taskId = taskId,
                    title = safeTitle,
                    body = body,
                    triggerAtMillis = triggerAt,
                    triggerKey = key,
                    requestCode = requestCode,
                    leadMinutes = lead
                )
            }
    }

    @JvmOverloads
    fun plansForTask(
        taskId: String,
        title: String,
        place: String,
        timeKind: String,
        atMillis: Long,
        timed: Boolean,
        active: Boolean,
        done: Boolean,
        taskRemindMinutes: Int?,
        taskRemindLeads: Collection<Int>?,
        config: ReminderConfig,
        nowMillis: Long,
        firedTriggerKeys: Set<String>,
        zoneId: ZoneId = ZoneId.systemDefault()
    ): List<ReminderPlan> {
        return buildConfiguredPlans(
            taskId = taskId,
            title = title,
            place = place,
            timeKind = timeKind,
            atMillis = atMillis,
            timed = timed,
            active = active,
            done = done,
            taskRemindMinutes = taskRemindMinutes,
            taskRemindLeads = taskRemindLeads,
            config = config,
            zoneId = zoneId
        ).filter { it.triggerAtMillis > nowMillis && it.triggerKey !in firedTriggerKeys }
    }

    @JvmOverloads
    fun findPlanByTriggerKey(
        taskId: String,
        title: String,
        place: String,
        timeKind: String,
        atMillis: Long,
        timed: Boolean,
        active: Boolean,
        done: Boolean,
        taskRemindMinutes: Int?,
        taskRemindLeads: Collection<Int>?,
        config: ReminderConfig,
        targetTriggerKey: String,
        zoneId: ZoneId = ZoneId.systemDefault()
    ): ReminderPlan? {
        if (targetTriggerKey.isBlank()) return null
        return buildConfiguredPlans(
            taskId = taskId,
            title = title,
            place = place,
            timeKind = timeKind,
            atMillis = atMillis,
            timed = timed,
            active = active,
            done = done,
            taskRemindMinutes = taskRemindMinutes,
            taskRemindLeads = taskRemindLeads,
            config = config,
            zoneId = zoneId
        ).firstOrNull { it.triggerKey == targetTriggerKey }
    }

    fun planForTask(
        taskId: String,
        title: String,
        place: String,
        timeKind: String,
        atMillis: Long,
        timed: Boolean,
        active: Boolean,
        done: Boolean,
        taskRemindMinutes: Int?, // null=跟随全局, -1=关闭, >=0=自定义提前分钟
        config: ReminderConfig,
        nowMillis: Long,
        firedTriggerKeys: Set<String>,
        zoneId: ZoneId = ZoneId.systemDefault()
    ): ReminderPlan? {
        return plansForTask(
            taskId = taskId,
            title = title,
            place = place,
            timeKind = timeKind,
            atMillis = atMillis,
            timed = timed,
            active = active,
            done = done,
            taskRemindMinutes = taskRemindMinutes,
            taskRemindLeads = null,
            config = config,
            nowMillis = nowMillis,
            firedTriggerKeys = firedTriggerKeys,
            zoneId = zoneId
        ).firstOrNull()
    }
}
