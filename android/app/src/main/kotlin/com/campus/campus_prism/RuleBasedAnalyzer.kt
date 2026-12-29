package com.campus.noticetodo.analyzer

import java.time.*
import java.util.Locale
import java.util.regex.Pattern
import kotlin.math.abs

/**
 * 本地离线规则解析引擎（v0.4.0）：
 * 区分截止时间、活动开始时间、地点、报名要求与普通闲聊；
 * 对时间不明确、多时间冲突或低置信度通知标记为待确认，不凭空猜测。
 */
object RuleBasedAnalyzer {

    private val LOCATION_PATTERNS = listOf(
        Pattern.compile("(?:活动地点|会议地点|讲座地点|考试地点|集合地点|地点|教室|场地)[：:\\s]*([\\u4e00-\\u9fa5A-Za-z0-9_\\-（）()·]{2,28})"),
        Pattern.compile("(?:腾讯会议(?:号|ID)?|会议号)[：:\\s]*([0-9\\- ]{6,16})"),
        Pattern.compile("(?:在|于)([\\u4e00-\\u9fa5A-Za-z0-9_\\-]{2,20}?(?:大礼堂|报告厅|学术厅|会议室|教室|机房|实验室|研讨室|活动中心|体育馆|操场|图书馆|行政楼|学工办|学院楼|院楼|实训中心|礼堂|广场)[0-9A-Za-z_\\-]*)"),
        Pattern.compile("([教研实验图书学实][一二三四五六七八九十0-9]+[A-Za-z0-9_\\-]*(?:报告厅|会议室|教室|机房)?)"),
        Pattern.compile("\\b([A-Za-z][0-9]-[0-9]{3,4})\\b"),
        Pattern.compile("([0-9A-Za-z]+号楼[0-9A-Za-z_\\-]*)")
    )

    private val TITLE_TAG_PATTERN =
        Pattern.compile("【([\\u4e00-\\u9fa5A-Za-z0-9_]{2,15})】|\\[([\\u4e00-\\u9fa5A-Za-z0-9_]{2,15})\\]")

    private val CHITCHAT_EXACT = setOf(
        "收到", "收到！", "收到。", "收到啦", "收到啦！", "收到谢谢", "收到谢谢老师", "收到老师",
        "好的", "好的！", "好的老师", "好的谢谢", "好的谢谢老师", "好的呢", "好的呀", "好哒", "好嘞", "好", "好滴",
        "明白", "明白了", "了解了", "了解", "知道了", "知悉", "已阅", "已看", "已查看",
        "谢谢", "谢谢老师", "谢谢辅导员", "谢谢班长", "谢谢学委", "谢谢学长", "谢谢学姐",
        "感谢", "感谢老师", "感谢通知", "辛苦了", "老师辛苦了", "辛苦老师", "辅导员辛苦了", "班长辛苦了",
        "已填", "已填写", "已提交", "已上传", "已报名", "已收到", "已阅读", "已完成", "已打卡", "已签到", "已确认",
        "收到已填", "收到已提交", "收到已报名", "好的已填", "好的已提交", "好的已报名",
        "填好了", "交了", "交好了", "报了", "报好了",
        "ok", "okay", "okk", "roger", "copy", "yes", "yep",
        "1", "+1", "111", "666", "哈哈", "哈哈哈", "哈哈哈哈", "嗯", "嗯嗯", "嗯哼",
        "行", "行行行", "可以", "没问题", "赞", "点赞", "支持", "加油", "冲", "蹲", "插眼"
    )

    private val QQ_EMOJI_TAG = Regex(
        """\[(?:表情|动画表情|点赞|玫瑰|抱拳|强|ok|OK|比心|握手|微笑|呲牙|龇牙|害羞|鼓掌|太阳|合十|偷笑|捂脸|流泪|笑哭|加油|赞|好的|收到)\]"""
    )
    private val NON_CONTENT_CHARS = Regex("""[\s\p{P}\p{S}\p{Cf}\p{Mn}\p{Me}]+""")
    private val CHITCHAT_CN_CLOCK_GUARD = Regex("""[一二两三四五六七八九十]{1,2}点(?:半|整|一刻|三刻|\d{1,2}分?)?""")
    private val CHITCHAT_CHANGE_GUARD = Regex(
        """改期|改时间|改地点|换教室|换地点|改到|改至|改在|改成|改为|延期|延后|顺延|推迟|推延|提前|""" +
            """取消|不开了|不用开了|不用去了|不用交了|不用提交了|不考了|停课|停办|停开|作废|不再(?:举行|开展|举办|召开|进行)"""
    )

    private val ACTIONABLE_CUES = listOf(
        "通知", "截止", "提交", "报名", "参加", "举行", "举办", "召开", "考试", "讲座", "班会",
        "作业", "答辩", "面试", "评选", "奖学金", "助学金", "竞赛", "招募", "志愿",
        "调课", "补课", "签到", "集合", "填写", "问卷", "申报", "报送", "上课", "实验",
        "选课", "体测", "缴费", "体检", "宣讲", "ddl", "DDL", "请各位", "请同学们", "各位同学"
    )

    private val DEADLINE_CUES = listOf(
        "截止", "截至", "ddl", "DDL", "最晚", "逾期", "之前提交", "前提交", "之前完成", "前完成",
        "之前报名", "前报名", "之前填写", "前填写", "之前发送", "前发送", "之前上报", "前上报",
        "之前交", "前交", "之前报送", "前报送", "之前发至", "前发至", "之前扫码", "前扫码",
        "前填完", "前上传", "截止时间", "截止日期", "报送时间"
    )

    private val EVENT_CUES = listOf(
        "举行", "举办", "召开", "开展", "开始", "签到", "入场", "集合", "上课", "考试",
        "答辩", "面试", "宣讲", "讲座时间", "活动时间", "会议时间", "比赛时间", "演出时间",
        "开讲", "开考", "开会", "班会", "举办时间", "报告时间"
    )

    private val VAGUE_TIME_CUES = listOf(
        "另行通知", "待定", "时间待定", "暂定", "择期", "近期", "稍后通知", "尽快", "本周内", "月底前", "下周另行"
    )

    private val REGISTRATION_CUES = listOf(
        "报名", "问卷", "扫码", "填写", "提交", "发送至", "发至", "邮箱", "材料",
        "携带", "签到", "准考证", "学生证", "链接", "群接龙", "小程序", "飞书", "金山文档", "腾讯文档"
    )

    internal data class ParsedTime(
        val startTimeMillis: Long = 0L,
        val endTimeMillis: Long = 0L,
        val displayString: String = "",
        val hasClock: Boolean = false
    )

    internal data class TimeCandidate(
        val startMillis: Long,
        val endMillis: Long,
        val display: String,
        val hasClock: Boolean,
        val role: String, // "deadline" | "event" | "neutral"
        val startIndex: Int,
        val endIndex: Int
    )

    private val absoluteDate =
        Regex("""(?<![\dA-Za-z:：.])(?:(\d{4})[年./-](\d{1,2})[月./-](\d{1,2})[日号]?|(\d{1,2})月(\d{1,2})[日号]?|(\d{1,2})[/-](\d{1,2}))(?![\dA-Za-z:：.])""")
    private val rangeEnd = Regex("""^\s*[-—–~～至到]\s*(\d{1,2})(?:[:：](\d{2})|点(半|\d{1,2}分?)?)(?!\d)""")
    private val relativeDate = Regex("""今天|今日|今晚|明早|明晚|明天|明日|后天|大后天|(?:本|下)?(?:周|星期|礼拜)[一二三四五六日天]""")
    private val clock =
        Regex("""(?<!\d)(凌晨|早上|上午|中午|下午|晚上|晚间)?\s*(\d{1,2})(?:[:：](\d{1,2})|点(半|\d{1,2}分?)?)(?!\d)""")

    fun analyze(
        content: String,
        groupName: String = "",
        today: LocalDate = LocalDate.now(),
        zoneId: ZoneId = ZoneId.systemDefault()
    ): NoticeAnalyzerResult {
        val trimmed = content.trim()
        if (trimmed.isEmpty()) {
            return NoticeAnalyzerResult(
                title = "【空通知】",
                summary = "",
                isActionable = false,
                parseSource = "Rule",
                timeKind = "unknown",
                confidence = 0,
                needsConfirmation = true,
                confirmReason = "通知内容为空",
                isChitchat = true
            )
        }

        val chitchat = detectChitchat(trimmed)
        val title = extractTitle(trimmed)
        val location = extractLocation(trimmed)
        val registrationInfo = extractRegistrationInfo(trimmed)
        val category = predictCategory(trimmed, title)
        val summary = extractSummary(trimmed, title)

        // Normalize only the clock parser input. Original text remains evidence.
        val clockText = Regex("""(凌晨|早上|上午|中午|下午|晚上|晚间|明天|今天|后天|明早|明晚|今晚|时间[：:]?)(\s*)(十二|十一|十|[一二两三四五六七八九])点""").replace(trimmed) { hit ->
            val hour = when (val token = hit.groupValues[3]) {
                "两" -> 2
                "十一" -> 11
                "十二" -> 12
                else -> "零一二三四五六七八九十".indexOf(token)
            }
            hit.groupValues[1] + hit.groupValues[2] + hour + "点"
        }
        val candidates = extractTimeCandidates(clockText, today, zoneId)
        val hasVagueTime = VAGUE_TIME_CUES.any { trimmed.contains(it) }

        val deadlines = candidates.filter { it.role == "deadline" }
        val events = candidates.filter { it.role == "event" }
        val neutrals = candidates.filter { it.role == "neutral" }

        val distinctDeadlines = distinctByMinute(deadlines)
        val distinctEvents = distinctByMinute(events)
        val distinctAll = distinctByMinute(candidates)

        var deadlineMillis = distinctDeadlines.firstOrNull()?.startMillis ?: 0L
        var eventStartMillis = distinctEvents.firstOrNull()?.startMillis ?: 0L
        var eventEndMillis = distinctEvents.firstOrNull()?.endMillis ?: 0L

        // If only neutral time(s) exist, infer role from whole-notice semantics when unambiguous
        if (deadlineMillis == 0L && eventStartMillis == 0L && neutrals.isNotEmpty()) {
            val wholeHasDeadline = DEADLINE_CUES.any { trimmed.contains(it, ignoreCase = true) }
            val wholeHasEvent = EVENT_CUES.any { trimmed.contains(it, ignoreCase = true) }
            val first = neutrals.first()
            when {
                wholeHasDeadline && !wholeHasEvent -> deadlineMillis = first.startMillis
                wholeHasEvent && !wholeHasDeadline -> {
                    eventStartMillis = first.startMillis
                    eventEndMillis = first.endMillis
                }
                else -> {
                    // Single date/time with clear campus task context: treat as event unless pure submission
                    if (trimmed.contains("提交") || trimmed.contains("报送") || trimmed.contains("填写")) {
                        deadlineMillis = first.startMillis
                    } else {
                        eventStartMillis = first.startMillis
                        eventEndMillis = first.endMillis
                    }
                }
            }
        }

        val primaryCandidate: TimeCandidate?
        val timeKind: String
        val startTimeMillis: Long
        val endTimeMillis: Long
        val timeDisplay: String

        when {
            deadlineMillis > 0L && eventStartMillis > 0L -> {
                // Both exist: pick the earlier actionable milestone as primary schedule time while keeping both
                if (deadlineMillis < eventStartMillis) {
                    primaryCandidate = distinctDeadlines.firstOrNull()
                    timeKind = "deadline"
                    startTimeMillis = deadlineMillis
                    endTimeMillis = 0L
                } else {
                    primaryCandidate = distinctEvents.firstOrNull()
                    timeKind = "event"
                    startTimeMillis = eventStartMillis
                    endTimeMillis = eventEndMillis
                }
                timeDisplay = buildString {
                    distinctDeadlines.firstOrNull()?.let { append("截止 ${it.display}") }
                    distinctEvents.firstOrNull()?.let {
                        if (isNotEmpty()) append(" · ")
                        append("活动 ${it.display}")
                    }
                }
            }
            deadlineMillis > 0L -> {
                primaryCandidate = distinctDeadlines.firstOrNull() ?: neutrals.firstOrNull()
                timeKind = "deadline"
                startTimeMillis = deadlineMillis
                endTimeMillis = 0L
                timeDisplay = primaryCandidate?.display.orEmpty()
            }
            eventStartMillis > 0L -> {
                primaryCandidate = distinctEvents.firstOrNull() ?: neutrals.firstOrNull()
                timeKind = "event"
                startTimeMillis = eventStartMillis
                endTimeMillis = eventEndMillis
                timeDisplay = primaryCandidate?.display.orEmpty()
            }
            else -> {
                primaryCandidate = null
                timeKind = "unknown"
                startTimeMillis = 0L
                endTimeMillis = 0L
                timeDisplay = ""
            }
        }

        // Confidence and confirmation gate
        val reasons = mutableListOf<String>()
        var confidence = 55

        if (chitchat) {
            confidence = 20
            reasons.add("疑似普通闲聊，未自动加入待办")
        } else {
            val hasActionCue = ACTIONABLE_CUES.any { trimmed.contains(it, ignoreCase = true) }
            if (hasActionCue) confidence += 15
            if (location.isNotEmpty()) confidence += 10
            if (registrationInfo.isNotEmpty()) confidence += 8
            if (primaryCandidate != null) {
                confidence += if (primaryCandidate.hasClock) 15 else 8
            }

            if (startTimeMillis <= 0L) {
                confidence -= 20
                reasons.add(if (hasVagueTime) "时间表达不明确（待定/另行通知），请手动核对" else "未明确具体日期或时间，请核对原文")
            } else if (hasVagueTime && primaryCandidate?.hasClock == false) {
                confidence -= 15
                reasons.add("包含“待定/暂定”等不确定表述，请核对时间")
            }

            val conflictingDeadlines = distinctDeadlines.size > 1
            val conflictingEvents = distinctEvents.size > 1
            val conflictingNeutrals = distinctDeadlines.isEmpty() && distinctEvents.isEmpty() && distinctAll.size > 1
            val invertedOrder = deadlineMillis > 0L && eventStartMillis > 0L &&
                deadlineMillis > eventStartMillis + 24 * 60 * 60 * 1000L

            if (conflictingDeadlines || conflictingEvents || conflictingNeutrals) {
                confidence -= 22
                reasons.add("检测到多个候选时间，请核对活动时间与截止时间")
            }
            if (invertedOrder) {
                confidence -= 18
                reasons.add("截止时间晚于活动时间，请核对原文")
            }
            if (!hasActionCue && location.isEmpty() && registrationInfo.isEmpty() && startTimeMillis <= 0L) {
                confidence -= 15
                reasons.add("缺少明确行动项，请确认是否需要加入待办")
            }
        }

        confidence = confidence.coerceIn(0, 100)
        val needsConfirmation = chitchat || reasons.isNotEmpty() || confidence < 65
        val confirmReason = reasons.distinct().joinToString("；")

        return NoticeAnalyzerResult(
            title = title,
            summary = summary,
            location = location,
            startTimeMillis = startTimeMillis,
            endTimeMillis = endTimeMillis,
            timeDisplay = timeDisplay,
            suggestedCategory = category,
            isActionable = !chitchat,
            parseSource = "Rule",
            timeKind = timeKind,
            deadlineMillis = deadlineMillis,
            eventStartMillis = eventStartMillis,
            registrationInfo = registrationInfo,
            confidence = confidence,
            needsConfirmation = needsConfirmation,
            confirmReason = confirmReason,
            isChitchat = chitchat,
            hasClock = primaryCandidate?.hasClock == true
        )
    }

    internal fun detectChitchat(text: String): Boolean {
        val normalized = text.trim().lowercase(Locale.ROOT)
        if (normalized.isEmpty()) return true
        if (normalized.contains("[群文件]") || normalized.contains("【群文件】") ||
            normalized.contains("@全体成员") || normalized.contains("@所有人") ||
            normalized.contains("@全体同学") ||
            normalized.contains("http://") || normalized.contains("https://") ||
            Regex("""(?:结果|名单|成绩)(?:已出|出炉|公示|公布|已发布|已公布)""").containsMatchIn(normalized)
        ) return false
        val stripped = normalized
            .replace(QQ_EMOJI_TAG, "")
            .replace(Regex("""@[\u4e00-\u9fa5A-Za-z0-9_\-]{1,20}(?=\s)"""), "")
            .replace(NON_CONTENT_CHARS, "")
        if (stripped.isEmpty()) return !ACTIONABLE_CUES.any { normalized.contains(it, ignoreCase = true) }
        if (normalized in CHITCHAT_EXACT || stripped in CHITCHAT_EXACT) return true
        val hasActionCue = ACTIONABLE_CUES.any { text.contains(it, ignoreCase = true) }
        val hasRegCue = Regex("""记得带|别忘带|请带|带上|补充说明|听写|组会|晚点名""").containsMatchIn(text) || REGISTRATION_CUES.any { text.contains(it, ignoreCase = true) }
        val hasChangeCue = CHITCHAT_CHANGE_GUARD.containsMatchIn(text)
        val hasTime = absoluteDate.containsMatchIn(text) || relativeDate.containsMatchIn(text) ||
            clock.containsMatchIn(text) || CHITCHAT_CN_CLOCK_GUARD.containsMatchIn(text)
        val hasLoc = extractLocation(text).isNotEmpty()
        if (!hasActionCue && !hasRegCue && !hasChangeCue && !hasTime && !hasLoc) {
            if (stripped.length <= 12) return true
            if (text.endsWith("?") || text.endsWith("？")) {
                if (stripped.length <= 24) return true
            }
            val chatPhrases = listOf("谢谢", "辛苦", "收到", "好的", "哈哈", "请问有", "借问", "有人知道", "求问", "点赞", "加油")
            if (stripped.length <= 26 && chatPhrases.any { text.contains(it) }) return true
        }
        return false
    }

    private fun extractTitle(text: String): String {
        val matcher = TITLE_TAG_PATTERN.matcher(text)
        if (matcher.find()) {
            val tag = matcher.group(1) ?: matcher.group(2) ?: ""
            val afterTag = text.substring(matcher.end()).trim()
            val firstLine = afterTag.lines().firstOrNull { it.isNotBlank() } ?: ""
            val cleanSubject = firstLine.take(26).trim().trimEnd('：', ':', ',', '，', '。')
            return if (cleanSubject.isNotBlank()) "【$tag】$cleanSubject" else "【$tag】学院通知"
        }

        val firstLine = text.lines().firstOrNull { it.isNotBlank() } ?: text
        val cleaned = firstLine.take(30).trim().trimEnd('：', ':', ',', '，')
        return if (cleaned.length < 5) "【学院通知】$cleaned" else cleaned
    }

    private fun extractLocation(text: String): String {
        for (pattern in LOCATION_PATTERNS) {
            val matcher = pattern.matcher(text)
            if (matcher.find()) {
                val rawLoc = matcher.group(1)?.trim().orEmpty()
                val cleaned = rawLoc.removePrefix("在").removePrefix("定于")
                    .split(Regex("""[，,。.;；\n]|请|届时|提前"""))
                    .firstOrNull().orEmpty()
                    .trim()
                    .trimEnd('，', ',', '。', '.', ';', '；', '（', '(')
                if (cleaned.length >= 2) {
                    if (pattern.pattern().contains("腾讯会议")) {
                        return "腾讯会议 $cleaned"
                    }
                    return cleaned.take(32)
                }
            }
        }
        if (text.contains("腾讯会议")) return "线上 · 腾讯会议"
        if (text.contains("雨课堂")) return "线上 · 雨课堂"
        return ""
    }

    internal fun extractRegistrationInfo(text: String): String {
        val lines = text.lines().map { it.trim() }.filter { it.isNotBlank() }
        val matched = mutableListOf<String>()
        for (line in lines) {
            if (REGISTRATION_CUES.any { line.contains(it, ignoreCase = true) }) {
                val snippet = line.take(80)
                if (snippet !in matched) matched.add(snippet)
            }
        }
        if (matched.isNotEmpty()) {
            return matched.take(2).joinToString("；").take(160)
        }
        // Check sentence clauses if single long paragraph
        val clauses = text.split(Regex("""[。！？；\n]""")).map { it.trim() }.filter { it.isNotBlank() }
        for (clause in clauses) {
            if (REGISTRATION_CUES.any { clause.contains(it, ignoreCase = true) }) {
                matched.add(clause.take(80))
            }
        }
        return matched.distinct().take(2).joinToString("；").take(160)
    }

    private fun resolveRelativeDate(token: String, today: LocalDate): LocalDate = when (token) {
        "今天", "今日", "今晚" -> today
        "明天", "明日", "明早", "明晚" -> today.plusDays(1)
        "后天" -> today.plusDays(2)
        "大后天" -> today.plusDays(3)
        else -> {
            val weekday = "一二三四五六日".indexOf(token.last()).let { if (it < 0) 7 else it + 1 }
            val offset = weekday - today.dayOfWeek.value
            val next = token.startsWith("下") || (!token.startsWith("本") && offset < 0)
            today.plusDays(offset.toLong() + if (next) 7 else 0)
        }
    }

    private fun parseClockAt(
        match: MatchResult?,
        dateToken: String?,
        defaultHour: Int,
        defaultMinute: Int
    ): Triple<Int, Int, Boolean>? {
        if (match == null) {
            return when (dateToken) {
                "今晚", "明晚" -> Triple(19, 0, false)
                "明早" -> Triple(8, 30, false)
                else -> Triple(defaultHour, defaultMinute, false)
            }
        }
        val period = match.groupValues[1].ifEmpty {
            when (dateToken) {
                "今晚", "明晚" -> "晚上"
                "明早" -> "早上"
                else -> ""
            }
        }
        var hour = match.groupValues[2].toIntOrNull() ?: return null
        val digits = match.groupValues[3].ifEmpty { match.groupValues[4] }
        val minute = if (digits == "半") 30 else digits.removeSuffix("分").toIntOrNull() ?: 0
        if (hour == 24 && minute == 0) {
            return Triple(23, 59, true)
        }
        if (hour > 23 || minute > 59) return null
        if (hour < 12 && (period == "下午" || period == "晚上" || period == "晚间" || (period == "中午" && hour in 1..3))) {
            hour += 12
        }
        if (hour == 12 && period == "凌晨") hour = 0
        return Triple(hour, minute, true)
    }

    private fun classifyRole(text: String, startIdx: Int, endIdx: Int): String {
        val before = text.substring((startIdx - 18).coerceAtLeast(0), startIdx)
        val after = text.substring(endIdx, (endIdx + 14).coerceAtMost(text.length))
        val window = "$before $after"
        val afterTrimmed = after.trimStart()
        val deadlineHit = DEADLINE_CUES.any { window.contains(it, ignoreCase = true) } ||
            afterTrimmed.startsWith("前") || afterTrimmed.startsWith("之前") || afterTrimmed.startsWith("截止")
        val eventHit = EVENT_CUES.any { window.contains(it, ignoreCase = true) }
        return when {
            deadlineHit && !eventHit -> "deadline"
            eventHit && !deadlineHit -> "event"
            deadlineHit && eventHit -> {
                // Closer cue wins
                val dPos = before.lastIndexOfAny(DEADLINE_CUES, ignoreCase = true)
                val ePos = before.lastIndexOfAny(EVENT_CUES, ignoreCase = true)
                if (afterTrimmed.startsWith("前") || afterTrimmed.startsWith("之前") || dPos > ePos) "deadline" else "event"
            }
            else -> "neutral"
        }
    }

    internal fun extractTimeCandidates(
        text: String,
        today: LocalDate = LocalDate.now(),
        zoneId: ZoneId = ZoneId.systemDefault()
    ): List<TimeCandidate> {
        data class DateHit(val date: LocalDate, val label: String, val range: IntRange, val isRelative: Boolean)

        val dateHits = mutableListOf<DateHit>()
        for (m in absoluteDate.findAll(text)) {
            val yearStr = m.groupValues[1]
            val monthStr = m.groupValues[2].ifEmpty { m.groupValues[4] }.ifEmpty { m.groupValues[6] }
            val dayStr = m.groupValues[3].ifEmpty { m.groupValues[5] }.ifEmpty { m.groupValues[7] }
            val month = monthStr.toIntOrNull() ?: continue
            val day = dayStr.toIntOrNull() ?: continue
            if (month !in 1..12 || day !in 1..31) continue
            val resolvedYear = yearStr.toIntOrNull() ?: run {
                val sameYear = runCatching { LocalDate.of(today.year, month, day) }.getOrNull()
                if (sameYear != null && sameYear.isBefore(today.minusDays(180))) today.year + 1 else today.year
            }
            val parsedDate = runCatching { LocalDate.of(resolvedYear, month, day) }.getOrNull() ?: continue
            dateHits.add(DateHit(parsedDate, m.value, m.range, false))
        }
        for (m in relativeDate.findAll(text)) {
            val overlaps = dateHits.any { it.range.first <= m.range.last && m.range.first <= it.range.last }
            if (!overlaps) {
                dateHits.add(DateHit(resolveRelativeDate(m.value, today), m.value, m.range, true))
            }
        }
        dateHits.sortBy { it.range.first }

        val clockHits = clock.findAll(text).toList()
        val usedClocks = mutableSetOf<Int>()
        val results = mutableListOf<TimeCandidate>()

        for (i in dateHits.indices) {
            val dh = dateHits[i]
            val nextDateStart = dateHits.getOrNull(i + 1)?.range?.first ?: text.length
            // Find first clock immediately after this date (within 18 chars and before next date)
            val pairClockIdx = clockHits.indexOfFirst { cm ->
                cm.range.first > dh.range.last &&
                    cm.range.first - dh.range.last <= 18 &&
                    cm.range.first < nextDateStart
            }
            val pairedClock = if (pairClockIdx >= 0 && pairClockIdx !in usedClocks) {
                usedClocks.add(pairClockIdx)
                clockHits[pairClockIdx]
            } else null

            val spanEnd = pairedClock?.range?.last ?: dh.range.last
            val role = classifyRole(text, dh.range.first, spanEnd + 1)
            val defaultHour = if (role == "deadline") 23 else 9
            val defaultMin = if (role == "deadline") 59 else 0
            val (hour, minute, hasClock) = parseClockAt(pairedClock, if (dh.isRelative) dh.label else null, defaultHour, defaultMin)
                ?: continue

            val startMillis = dh.date.atTime(hour, minute).atZone(zoneId).toInstant().toEpochMilli()
            val labelBase = listOfNotNull(
                dh.label,
                if (hasClock) String.format(Locale.ROOT, "%02d:%02d", hour, minute) else null
            ).joinToString(" ")

            var endMillis = if (role == "deadline" || !hasClock) 0L else startMillis + 90 * 60_000L
            var display = labelBase
            var finalEndIdx = spanEnd + 1

            if (pairedClock != null) {
                val tail = text.substring((pairedClock.range.last + 1).coerceAtMost(text.length))
                val range = rangeEnd.find(tail)
                if (range != null) {
                    var endH = range.groupValues[1].toIntOrNull() ?: -1
                    val endDigits = range.groupValues[2].ifEmpty { range.groupValues[3] }
                    val endM = if (endDigits == "半") 30 else endDigits.removeSuffix("分").toIntOrNull() ?: 0
                    if (endH in 1..11 && hour >= 12 && endH + 12 <= 23) endH += 12
                    if (endH in 0..23 && endM in 0..59 && endH * 60 + endM > hour * 60 + minute) {
                        endMillis = dh.date.atTime(endH, endM).atZone(zoneId).toInstant().toEpochMilli()
                        display = "$labelBase–${String.format(Locale.ROOT, "%02d:%02d", endH, endM)}"
                        finalEndIdx = pairedClock.range.last + 1 + range.range.last + 1
                    }
                }
            }

            results.add(
                TimeCandidate(
                    startMillis = startMillis,
                    endMillis = endMillis,
                    display = display,
                    hasClock = hasClock,
                    role = role,
                    startIndex = dh.range.first,
                    endIndex = finalEndIdx
                )
            )
        }

        // Standalone clocks without any date hit
        if (dateHits.isEmpty()) {
            for (i in clockHits.indices) {
                if (i in usedClocks) continue
                val cm = clockHits[i]
                // Skip if preceded immediately by range connector (already part of range)
                val prevSlice = text.substring((cm.range.first - 3).coerceAtLeast(0), cm.range.first)
                if (prevSlice.any { it in "-—–~～至到" }) continue
                val role = classifyRole(text, cm.range.first, cm.range.last + 1)
                val (hour, minute, hasClock) = parseClockAt(cm, null, 9, 0) ?: continue
                val startMillis = today.atTime(hour, minute).atZone(zoneId).toInstant().toEpochMilli()
                val label = String.format(Locale.ROOT, "%02d:%02d", hour, minute)
                var endMillis = if (role == "deadline") 0L else startMillis + 90 * 60_000L
                var display = label
                val tail = text.substring((cm.range.last + 1).coerceAtMost(text.length))
                val range = rangeEnd.find(tail)
                if (range != null) {
                    var endH = range.groupValues[1].toIntOrNull() ?: -1
                    val endDigits = range.groupValues[2].ifEmpty { range.groupValues[3] }
                    val endM = if (endDigits == "半") 30 else endDigits.removeSuffix("分").toIntOrNull() ?: 0
                    if (endH in 1..11 && hour >= 12 && endH + 12 <= 23) endH += 12
                    if (endH in 0..23 && endM in 0..59 && endH * 60 + endM > hour * 60 + minute) {
                        endMillis = today.atTime(endH, endM).atZone(zoneId).toInstant().toEpochMilli()
                        display = "$label–${String.format(Locale.ROOT, "%02d:%02d", endH, endM)}"
                    }
                }
                results.add(
                    TimeCandidate(
                        startMillis = startMillis,
                        endMillis = endMillis,
                        display = display,
                        hasClock = hasClock,
                        role = role,
                        startIndex = cm.range.first,
                        endIndex = cm.range.last + 1
                    )
                )
            }
        }

        return results
    }

    private fun distinctByMinute(list: List<TimeCandidate>): List<TimeCandidate> {
        val out = mutableListOf<TimeCandidate>()
        for (c in list) {
            if (out.none { abs(it.startMillis - c.startMillis) < 60_000L }) {
                out.add(c)
            }
        }
        return out
    }

    internal fun extractTime(
        text: String,
        today: LocalDate = LocalDate.now(),
        zoneId: ZoneId = ZoneId.systemDefault()
    ): ParsedTime {
        val candidates = extractTimeCandidates(text, today, zoneId)
        val first = candidates.firstOrNull() ?: return ParsedTime()
        return ParsedTime(
            startTimeMillis = first.startMillis,
            endTimeMillis = first.endMillis,
            displayString = first.display,
            hasClock = first.hasClock
        )
    }

    internal fun editedTime(input: String, original: String?, start: Long?, end: Long?): ParsedTime =
        if (input.trim() == original?.trim()) ParsedTime(start ?: 0, end ?: 0, input.trim(), (start ?: 0) > 0)
        else extractTime(input)

    private fun predictCategory(text: String, title: String): String {
        val combined = "$title $text"
        return when {
            combined.contains("讲座") || combined.contains("学术报告") || combined.contains("论坛") || combined.contains("前沿报告") -> "学院讲座"
            combined.contains("考试") || combined.contains("调课") || combined.contains("补课") || combined.contains("作业") || combined.contains("期末") || combined.contains("实验课") -> "课程考试"
            combined.contains("奖学金") || combined.contains("助学金") || combined.contains("评优") || combined.contains("表彰") || combined.contains("资助") || combined.contains("申报") -> "评奖评优"
            combined.contains("竞赛") || combined.contains("招募") || combined.contains("志愿") || combined.contains("比赛") || combined.contains("活动") || combined.contains("报名") -> "活动竞赛"
            else -> "事务通知"
        }
    }

    private fun extractSummary(text: String, title: String): String {
        val lines = text.lines().map { it.trim() }.filter { it.isNotBlank() }
        if (lines.size <= 2) return text

        val importantLines = lines.filter { line ->
            line.contains("请") || line.contains("要求") || line.contains("截止") ||
                line.contains("时间") || line.contains("地点") || line.contains("注意") ||
                line.contains("提交") || line.contains("参加") || line.contains("报名")
        }

        return if (importantLines.isNotEmpty()) {
            importantLines.take(4).joinToString("\n• ", prefix = "• ")
        } else {
            text.take(150) + if (text.length > 150) "..." else ""
        }
    }
}
