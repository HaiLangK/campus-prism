package com.campus.campus_prism

import android.content.Context
import com.campus.noticetodo.analyzer.NoticeAnalyzerResult
import com.campus.noticetodo.analyzer.RuleBasedAnalyzer
import com.campus.noticetodo.service.NoticeAttachmentFilter
import com.campus.noticetodo.service.TopicMatcher
import org.json.JSONArray
import org.json.JSONObject
import java.time.*
import java.util.Locale
import java.util.UUID
import kotlin.math.abs

internal object NoticePlan {
    private val extraCancel = Regex(
        """取消(?:了)?(?:本次|原定|原计划|今天|今日|明天|明日|本周|下周|这周|今晚|明晚)?(?:活动|讲座|考试|会议|答辩|安排|通知|报名|提交|实践|作业|班会|课程|比赛|宣讲|排练|集合|测验|实验|面试|听写|体测|体检|晚点名|团日|组会|例会|大扫除|查寝)|""" +
            """(?:本次|原定|原计划|今天|今日|明天|明日|本周|下周|这周|今晚|明晚)?(?:活动|讲座|考试|会议|答辩|安排|报名|提交|实践|作业|班会|课程|比赛|宣讲|排练|集合|测验|实验|面试|开会|通知|听写|体测|体检|晚点名|团日|组会|例会|大扫除|查寝)(?:现|已|已经|临时|正式|因故|统一|暂时|全部|均)?取消(?:了)?|""" +
            """(?:已|已经|临时|因故|正式|全部|统一)取消(?:了)?|""" +
            """(?:^|[，,。；;！!\s])取消了(?=[，,。；;！!\s]|$)|""" +
            """不再(?:举行|开展|举办|召开|进行|安排|开会|上课|提交|考试)|""" +
            """(?:活动|讲座|考试|会议|答辩|安排|通知|实践|报名|提交|班会|课程|比赛|宣讲|作业|听写|体测|体检|晚点名|团日)(?:作废|停办|停开|停课|不开了|不用开了|不举行了|不举办了|不开展了|不召开了|不用去了|不用交了|不用提交了|不交了|不用上了)|""" +
            """(?:今天|今日|明天|明日|本周|下周|今晚|明晚|这次|本次)?(?:不开(?:会|班会|课)|不举行了?|不举办了?|不召开了?|不考了|不用去了|不用开了|不用交了|不用提交了|不用上了)|""" +
            """暂(?:停|缓)(?:举办|举行|开展|召开|一次)"""
    )
    private val extraChange = Regex(
        """(?:改期|改时间|改地点|换教室|换地点|换场地)(?:至|到|为|成|在)?|""" +
            """(?:改成|换成|调成|挪成|移成|变更为|变更成|变更到|变更至|调整成|调整到|改为|改到|改至|改在|换到|换至|换在|挪到|挪至|调到|调至|移到|移至)|""" +
            """(?:延期|延后|后延|顺延|推延|延迟|延长|推迟)(?:至|到|为|成|举行)?|""" +
            """提前(?:至|到(?!场|达|校|位)|为|成|举行)|""" +
            """提前(?=\s*(?:半个?小时|(?:[一二两三四五六七八九十]|\d{1,2})\s*(?:个?小时|分钟|分|天|日)))|""" +
            """(?:截止时间|截止日期|活动时间|会议时间|上课时间|时间|日期|地点|场地|教室|材料要求)(?:变更|调整|更新|变动|修改)(?:为|至|到|成)?"""
    )
    private val conditionalPrefix = Regex("""(?:如有|若有|如遇|若遇|如发生|若发生|如需|如要|如果|若|倘若|万一|一旦|是否|可能会|可能|或许|也许|或将)$""")
    private val conditionalClausePrefix = Regex("""(?:如果|若|倘若|万一|一旦|如有|若有|如遇|若遇)[^，,。；;！!？?\n]{0,14}(?:就|便|会|将|则|可能|或许|需|要|也)?$""")
    private val conditionalAfter = Regex("""^\s*(?:的话|时(?!间|刻|段)|另行通知|再通知|再告知|会通知)""")
    private val negationPrefix = Regex(
        """(?:不要|不会|并未|没有|并没有|尚未|切勿|请勿|勿|别|不|未|不得|不可|不能|禁止|严禁|并非|绝不|暂无|无需|不必|不用|无法|不支持)(?:随意|擅自|轻易|随便|自行|再|都|也|仍|还)?$"""
    )
    private val negationClausePrefix = Regex(
        """(?:不会|并未|没有|并没有|不要|切勿|请勿|不得|不可|不能|禁止|严禁|并非|绝不)(?:因为|因|由于|随意|擅自|轻易|随便|自行|再|被|而)[^，,。；;！!？?\n]{0,10}$"""
    )
    private val questionClausePrefix = Regex("""(?:请问|想问|问一下|问下|是不是|会不会|有没有|是否|难道)[^，,。；;！!？?\n]{0,14}$""")
    private val questionAfter = Regex("""^\s*[^，,。；;！!？?\n]{0,10}(?:吗|嘛|么|呢)?\s*[?？]""")
    private val selfOptOutPrefix = Regex("""(?:如需|想要|需要|可以|可|申请|自行|已)$""")
    private val negatedCancelInline = Regex("""(?:不|未|无|免|没|非)取消""")
    private val nonScheduleRenamePrefix = Regex("""(?:文件名|文件命名|文档名|文件格式|提交格式|文档格式|压缩包名|命名|格式|后缀|名称|标题|密码|头像|昵称|备注|群昵称|群名片|群名)(?:统一|都)?$""")
    private val earlyArrivalAfter = Regex("""^\s*(?:半个?小时|(?:[一二两三四五六七八九十]|\d{1,2})\s*(?:个?小时|分钟|分|天|日))\s*(?:到场|到达|入场|进场|签到|候场|就座|到校|出发|集合|准备|联系|告知|说明|申请|请假|交|提交|完成|报到|到教室|到会场|到报告厅|来|去|占位|登录|进入|上线)""")

    private val result = Regex("""(?:结果|名单|成绩)(?:已出|出炉|公示|公布|已发布|已公布)|结果公告|获奖公示|立项公示""")
    private val action = Regex(
        """报名|提交|参加|填写|填报|上传|缴费|报送|上报|签到|上交|交回|交齐|完成|举行|举办|召开|考试|答辩|集合|申报|申请|面试|开会|班会|讲座|开幕|汇报|领取|截止|""" +
            """听写|测验|小测|测试|抽查|检查|验收|评审|评选|宣讲|排练|彩排|演出|比赛|竞赛|体测|体检|选课|补课|调课|上课|实验|实训|实习|值班|复习|预习|背诵|打卡|接龙|发至|发送|核对|确认|打印|审核|复试|笔试|机试|口试|模考|联考|统考|期中|期末|""" +
            """作业|报告|论文|材料|表格|问卷|总结|心得|反思|计划书|申请书|申报书|设计|课件|代码|笔记|读后感|观后感|毕设|PPT|ppt|""" +
            """(?<=前|晚|午|点|半|分|日|号|一|二|三|四|五|六|天)交"""
    )
    private const val DATED_CORE = """\d{4}[年./-]\d{1,2}[月./-]\d{1,2}|\d+月\d+|[0-9]+[./-]\d+|今天|今日|今晚|明天|明日|明早|明晚|后天|大后天|(?:本|下|这)?(?:周|星期|礼拜)[一二三四五六日天]"""
    private val dated = Regex(DATED_CORE)
    private val periodToken = Regex("""明晚|今晚|明早|凌晨|早上|上午|中午|下午|晚上|晚间|傍晚""")
    private val rangeEndLocal = Regex("""^\s*[-—–~～至到]\s*(\d{1,2})(?:[:：](\d{2})|点(半|\d{1,2}分?)?)(?!\d)""")
    private val rescheduleComparison = Regex("""(?:原定|原计划|原本).{0,35}(?:现定于|现安排|现改为|现调整|现变更为|改到|改为|调至|调到|延至|延期|推迟|提前)""")
    private val listLeadMarker = Regex("""^(?:[（(]\d{1,2}[)）]|[①②③④⑤⑥⑦⑧⑨⑩]|\d{1,2}[.、)）]|[-•·])\s*""")
    private val headerLeadPrefix = Regex("""^[^，,。；;\n]{1,12}(?:通知|提醒|安排|事项|如下|清单|任务|汇总|一览)[：:]\s*""")
    private val clauseSplitter = Regex(
        """[，,。；;！!\n]|(?:以及|并于|并在|并且|另外|同时|还有|、)(?=\s*(?:(?:[（(]\d{1,2}[)）]|[①②③④⑤⑥⑦⑧⑨⑩]|\d{1,2}[.、)）])\s*)?(?:$DATED_CORE))|(?<=\s)(?=(?:[（(]\d{1,2}[)）]|[①②③④⑤⑥⑦⑧⑨⑩]|\d{1,2}[、)）]|\d{1,2}\.(?!\d))\s*)"""
    )
    private val stepLeadingPrefix = Regex(
        """^(?:(?:请(?:各位|同学们|大家)?|各位(?:同学)?|同学们?|大家)\s*)?""" +
            """(?:\d{4}[年./-]\d{1,2}[月./-]\d{1,2}[日号]?|\d{1,2}月\d{1,2}[日号]?|\d{1,2}[/-]\d{1,2}|今天|今日|今晚|明天|明日|明早|明晚|后天|大后天|(?:本|下|这)?(?:周|星期|礼拜)[一二三四五六日天])""" +
            """(?:\s*(?:凌晨|早上|上午|中午|下午|晚上|晚间|傍晚))?""" +
            """(?:\s*(?:十二|十一|十|[一二两三四五六七八九]|\d{1,2})(?:[:：]\d{1,2}|点(?:半|一刻|三刻|整|(?:[二三四五]十[一二三四五六七八九]?|十[一二三四五六七八九]?|零[一二三四五六七八九]|\d{1,2})分?|[一二三四五六七八九]分)?))?""" +
            """(?:\s*(?:之前|前|左右|以内|起))?""" +
            """[\s：:，,、]*"""
    )
    private val fallbackLocationPattern = Regex(
        """(?:活动地点|会议地点|讲座地点|考试地点|集合地点|地点|教室|场地|地址)[：:\s]*(?:在|于|为|是)?[：:\s]*([\u4e00-\u9fa5A-Za-z0-9_\-（）()·]{2,28})"""
    )
    private val clockOnly = Regex("""(?:凌晨|早上|上午|中午|下午|晚上|晚间|傍晚)?\s*(?:十二|十一|十|[一二两三四五六七八九]|\d{1,2})(?:[:：]\d{2}|点(?:半|一刻|三刻|整|(?:[二三四五]十[一二三四五六七八九]?|十[一二三四五六七八九]?|零[一二三四五六七八九]|\d{1,2})分?|[一二三四五六七八九]分)?)""")
    private val clockSpec = Regex("""(?<!\d)(凌晨|早上|上午|中午|下午|晚上|晚间|傍晚)?\s*(\d{1,2})(?:[:：](\d{2})|点(半|\d{1,2}分?)?)(?!\d)""")
    private val shiftExpr = Regex("""^\s*(半个?小时|(?:[一二两三四五六七八九十]|\d{1,2})\s*(?:个?小时|分钟|分|天|日))""")
    private val placeCueBefore = Regex("""地点|场地|教室|地址|会议室|报告厅|房间|位置""")
    private val timeCueBefore = Regex("""时间|截止|日期|改期|延期|延后|顺延|推延|延迟|延长|推迟|提前|ddl""", RegexOption.IGNORE_CASE)
    private val placeLikeAfter = Regex("""^(?:在|于)?(?:线上|线下|腾讯会议|雨课堂|教[一二三四五六七八九十0-9]|[一二三四五六七八九十东南北西中旧新]教\s*-?\s*\d{2,4}|[A-Za-z]\d-\d{3,4}|.{0,18}(?:大礼堂|报告厅|学术厅|会议室|教室|机房|实验室|研讨室|活动中心|体育馆|操场|图书馆|行政楼|学工办|学院楼|院楼|实训中心|礼堂|广场|号楼|\d{3,4}室))""")
    private val placeTrailingChatter = Regex("""(?:[了啦呀啊哦])?(?:[，,！!~～\s]+(?:大家|各位|同学们?|请|注意|别|不要|记得|务必|互相转告|知悉|谢谢|收到|哈).*)$""")
    private val optional = Regex("""自愿|感兴趣|有意向|可自行报名|欢迎报名|自选|有意参加""")
    private val pmTextHint = Regex("""下午|晚上|晚间|傍晚|明晚|今晚""")
    private val cnHourClock = Regex(
        """(?<!第|有|这|那|每|某|任|几)(十二|十一|十|[一二两三四五六七八九]|\d{1,2})点(?:(半|一刻|三刻|整)|((?:[二三四五]十[一二三四五六七八九]?|十[一二三四五六七八九]?|零[一二三四五六七八九])分?|[一二三四五六七八九]分))?"""
    )
    private val yiDianNonClock = Regex("""^[点儿也都还没不小大事]|^(?:东西|问题|意见|建议|要求|说明|想法|体会)""")

    private data class ChangeCueMatch(val range: IntRange, val value: String, val isCancel: Boolean)
    private data class ClockSpec(val period: String, val hour: Int, val minute: Int, val bareClock: Boolean)
    private data class ResolvedTime(
        val at: Long,
        val timed: Boolean,
        val preservedDate: Boolean = false,
        val preservedPm: Boolean = false,
        val preservedClock: Boolean = false
    )

    private fun chineseNumber(token: String): Int? = when (val s = token.trim()) {
        "零", "〇" -> 0
        "一" -> 1
        "二", "两" -> 2
        "三" -> 3
        "四" -> 4
        "五" -> 5
        "六" -> 6
        "七" -> 7
        "八" -> 8
        "九" -> 9
        "十" -> 10
        else -> when {
            s.startsWith("零") && s.length == 2 -> chineseNumber(s.substring(1))
            s.startsWith("十") && s.length == 2 -> chineseNumber(s.substring(1))?.let { 10 + it }
            s.endsWith("十") && s.length == 2 -> chineseNumber(s.substring(0, 1))?.let { it * 10 }
            s.length == 3 && s[1] == '十' -> {
                val tens = chineseNumber(s.substring(0, 1))
                val ones = chineseNumber(s.substring(2, 3))
                if (tens != null && ones != null) tens * 10 + ones else null
            }
            else -> s.toIntOrNull()
        }
    }

    private fun normalizeChineseClock(text: String): String =
        cnHourClock.replace(text) { m ->
            val rawHour = m.groupValues[1]
            val specialMin = m.groupValues[2]
            val cnMin = m.groupValues[3]
            if (rawHour == "一" && specialMin.isEmpty() && cnMin.isEmpty()) {
                val tail = text.substring((m.range.last + 1).coerceAtMost(text.length))
                if (yiDianNonClock.containsMatchIn(tail)) return@replace m.value
            }
            val hour = chineseNumber(rawHour) ?: return@replace m.value
            if (hour !in 0..24) return@replace m.value
            val suffix = when {
                specialMin == "半" -> "点半"
                specialMin == "一刻" -> "点15分"
                specialMin == "三刻" -> "点45分"
                specialMin == "整" -> "点"
                cnMin.isNotEmpty() -> {
                    val mins = chineseNumber(cnMin.removeSuffix("分"))
                    if (mins != null && mins in 0..59) "点${String.format(Locale.ROOT, "%02d", mins)}分"
                    else return@replace m.value
                }
                else -> "点"
            }
            "$hour$suffix"
        }

    private fun canonicalPeriod(token: String): String = when (token) {
        "明晚", "今晚", "傍晚" -> "晚上"
        "明早" -> "早上"
        else -> token
    }

    private fun normalizeTimeInput(text: String): String {
        val step1 = normalizeChineseClock(text)
        val clockHits = clockSpec.findAll(step1).toList()
        if (clockHits.isEmpty()) return step1
        val dateHits = dated.findAll(step1).iterator()
        var nextDate = if (dateHits.hasNext()) dateHits.next() else null
        var lastDateStart: Int? = null
        val sb = StringBuilder(step1.length + 16)
        var cursor = 0
        for (i in clockHits.indices) {
            val m = clockHits[i]
            val explicitPeriod = m.groupValues[1]
            val rawHourStr = m.groupValues[2]
            val hour = rawHourStr.toIntOrNull()
            var replacement = m.value
            if (explicitPeriod == "傍晚") {
                replacement = m.value.replaceFirst("傍晚", "晚上")
            } else if (explicitPeriod.isEmpty() && hour != null && hour in 1..12) {
                val explicit24h = rawHourStr.length == 2 && rawHourStr.startsWith("0")
                val beforeRange = step1.substring((m.range.first - 3).coerceAtLeast(0), m.range.first)
                val isRangeEnd = beforeRange.any { it in "-—–~～至到" }
                if (!explicit24h && !isRangeEnd) {
                    val prevClockEnd = if (i > 0) clockHits[i - 1].range.last + 1 else 0
                    while (nextDate != null && nextDate.range.last < m.range.first) {
                        lastDateStart = nextDate.range.first
                        nextDate = if (dateHits.hasNext()) dateHits.next() else null
                    }
                    val prevDateStart = lastDateStart
                    val winStart = maxOf(
                        prevClockEnd,
                        prevDateStart ?: (m.range.first - 40).coerceAtLeast(0),
                        (m.range.first - 60).coerceAtLeast(0)
                    )
                    val window = step1.substring(winStart, m.range.first)
                    val inferred = periodToken.findAll(window).lastOrNull()?.value?.let(::canonicalPeriod)
                    if (inferred != null && (hour in 1..11 || (hour == 12 && inferred == "凌晨"))) {
                        val leadWs = m.value.takeWhile { it.isWhitespace() }
                        val rest = m.value.drop(leadWs.length)
                        replacement = "$leadWs$inferred$rest"
                    }
                }
            }
            sb.append(step1, cursor, m.range.first)
            sb.append(replacement)
            cursor = m.range.last + 1
        }
        sb.append(step1, cursor, step1.length)
        return sb.toString()
    }

    private fun extractFallbackLocation(raw: String, current: String): String {
        val trimmed = current.trim()
        if (trimmed.isNotEmpty()) {
            if (trimmed.length >= 3 && trimmed[0] in listOf('在', '于', '为', '是')) {
                val rest = trimmed.substring(1).trim()
                if (rest.length >= 2 &&
                    Regex("""(?:地点|教室|场地|地址)[：:\s]*${Regex.escape(trimmed.substring(0, 1))}\s*${Regex.escape(rest)}""").containsMatchIn(raw)
                ) {
                    return rest.take(32)
                }
            }
            return trimmed
        }
        val hit = fallbackLocationPattern.find(raw)?.groupValues?.getOrNull(1)?.trim().orEmpty()
        val cleaned = hit
            .removePrefix("在").removePrefix("于").removePrefix("为").removePrefix("是").removePrefix("定于")
            .split(Regex("""[，,。.;；\n]|请|届时|提前"""))
            .firstOrNull().orEmpty()
            .trim()
            .trimEnd('，', ',', '。', '.', ';', '；', '（', '(')
        return if (cleaned.length >= 2) cleaned.take(32) else ""
    }

    private fun applySingleClockFallback(
        normalized: String,
        analysis: NoticeAnalyzerResult,
        zone: ZoneId
    ): NoticeAnalyzerResult {
        if (analysis.startTimeMillis <= 0L || analysis.hasClock || analysis.confirmReason.contains("多个")) {
            return analysis
        }
        val dateHits = dated.findAll(normalized).toList()
        if (dateHits.size != 1) return analysis
        val dh = dateHits.first()
        val primaryClocks = clockSpec.findAll(normalized).filter { m ->
            m.range.first > dh.range.last &&
                !normalized.substring((m.range.first - 3).coerceAtLeast(0), m.range.first).any { it in "-—–~～至到" }
        }.toList()
        if (primaryClocks.size != 1) return analysis
        val cm = primaryClocks.first()
        val period = cm.groupValues[1]
        var hour = cm.groupValues[2].toIntOrNull() ?: return analysis
        val colonMin = cm.groupValues[3]
        val dianMin = cm.groupValues[4]
        var minute = when {
            colonMin.isNotEmpty() -> colonMin.toIntOrNull() ?: return analysis
            dianMin == "半" -> 30
            dianMin.isNotEmpty() -> dianMin.removeSuffix("分").toIntOrNull() ?: return analysis
            else -> 0
        }
        if (hour == 24 && minute == 0) {
            hour = 23
            minute = 59
        } else {
            if (hour !in 0..23 || minute !in 0..59) return analysis
            if (hour < 12 && (period in listOf("下午", "晚上", "晚间", "傍晚") || (period == "中午" && hour in 1..3))) {
                hour += 12
            } else if (hour == 12 && period == "凌晨") {
                hour = 0
            }
        }
        val baseDate = Instant.ofEpochMilli(analysis.startTimeMillis).atZone(zone).toLocalDate()
        val patchedStart = baseDate.atTime(hour, minute).atZone(zone).toInstant().toEpochMilli()
        val isDeadline = analysis.timeKind == "deadline"
        var patchedEnd = if (isDeadline) 0L else patchedStart + 90 * 60_000L
        if (!isDeadline) {
            val tail = normalized.substring((cm.range.last + 1).coerceAtMost(normalized.length))
            val range = rangeEndLocal.find(tail)
            if (range != null) {
                var endH = range.groupValues[1].toIntOrNull() ?: -1
                val endDigits = range.groupValues[2].ifEmpty { range.groupValues[3] }
                val endM = if (endDigits == "半") 30 else endDigits.removeSuffix("分").toIntOrNull() ?: 0
                if (endH in 1..11 && hour >= 12 && endH + 12 <= 23) endH += 12
                if (endH in 0..23 && endM in 0..59 && endH * 60 + endM > hour * 60 + minute) {
                    patchedEnd = baseDate.atTime(endH, endM).atZone(zone).toInstant().toEpochMilli()
                }
            }
        }
        return analysis.copy(
            startTimeMillis = patchedStart,
            endTimeMillis = patchedEnd,
            deadlineMillis = if (isDeadline) patchedStart else analysis.deadlineMillis,
            eventStartMillis = if (!isDeadline) patchedStart else analysis.eventStartMillis,
            hasClock = true
        )
    }

    internal fun analyzeOffline(
        raw: String,
        today: LocalDate = LocalDate.now(),
        zone: ZoneId = ZoneId.systemDefault()
    ): NoticeAnalyzerResult {
        val base = RuleBasedAnalyzer.analyze(raw, today = today, zoneId = zone)
        val resolvedPlace = extractFallbackLocation(raw, base.location)
        val normalized = normalizeTimeInput(raw)
        val merged = if (normalized != raw) {
            val timed = RuleBasedAnalyzer.analyze(normalized, today = today, zoneId = zone)
            if (timed.startTimeMillis > 0L) {
                base.copy(
                    location = resolvedPlace,
                    startTimeMillis = timed.startTimeMillis,
                    endTimeMillis = timed.endTimeMillis,
                    timeDisplay = timed.timeDisplay,
                    timeKind = timed.timeKind,
                    deadlineMillis = timed.deadlineMillis,
                    eventStartMillis = timed.eventStartMillis,
                    confidence = timed.confidence,
                    needsConfirmation = timed.needsConfirmation,
                    confirmReason = timed.confirmReason,
                    hasClock = timed.hasClock
                )
            } else {
                base.copy(location = resolvedPlace)
            }
        } else {
            base.copy(location = resolvedPlace)
        }
        return applySingleClockFallback(normalized, merged, zone)
    }

    private fun splitTaskClauses(raw: String): List<String> =
        raw.split(clauseSplitter)
            .map { part ->
                val trimmed = part.trim().replaceFirst(listLeadMarker, "").trim()
                val headerStripped = trimmed.replaceFirst(headerLeadPrefix, "").trim()
                if (headerStripped.isNotEmpty() && headerStripped != trimmed && dated.containsMatchIn(headerStripped)) {
                    headerStripped
                } else {
                    trimmed
                }
            }
            .filter { it.length >= 3 }

    private fun extractStepTitle(part: String, fallback: String): String {
        val stripped = part.replaceFirst(stepLeadingPrefix, "").trim()
        return when {
            stripped.length >= 2 -> stripped
            part.isNotBlank() -> part
            else -> fallback
        }
    }

    private fun isValidCue(raw: String, range: IntRange, value: String, isCancel: Boolean): Boolean {
        val before = raw.substring((range.first - 14).coerceAtLeast(0), range.first).trimEnd()
        val clauseBefore = before.substringAfterLast('\n')
            .substringAfterLast('。')
            .substringAfterLast('！')
            .substringAfterLast('!')
            .substringAfterLast('？')
            .substringAfterLast('?')
            .substringAfterLast('；')
            .substringAfterLast(';')
            .substringAfterLast('，')
            .substringAfterLast(',')
            .trimEnd()
        val after = raw.substring((range.last + 1).coerceAtMost(raw.length))
        if (isCancel && negatedCancelInline.containsMatchIn(value)) return false
        if (conditionalPrefix.containsMatchIn(before) || conditionalClausePrefix.containsMatchIn(clauseBefore)) return false
        if (conditionalAfter.containsMatchIn(after)) return false
        if (negationPrefix.containsMatchIn(before) || negationClausePrefix.containsMatchIn(clauseBefore)) return false
        if (questionClausePrefix.containsMatchIn(clauseBefore) || questionAfter.containsMatchIn(after)) return false
        if (isCancel && (value.contains("取消报名") || value.contains("取消预约")) && selfOptOutPrefix.containsMatchIn(before)) return false
        if (!isCancel && value in setOf("改成", "改为", "换成") && nonScheduleRenamePrefix.containsMatchIn(before)) return false
        if (!isCancel && value == "提前") {
            if (earlyArrivalAfter.containsMatchIn(after)) return false
        }
        return true
    }

    private fun findChangeCue(raw: String): ChangeCueMatch? {
        val cancelCandidates = mutableListOf<ChangeCueMatch>()
        for (m in NoticeAttachmentFilter.change.findAll(raw)) {
            if (NoticeAttachmentFilter.isCancelCue(m.value) && isValidCue(raw, m.range, m.value, true)) {
                cancelCandidates.add(ChangeCueMatch(m.range, m.value, true))
            }
        }
        for (m in extraCancel.findAll(raw)) {
            val trimmedValue = m.value.trimStart('，', ',', '。', '；', ';', '！', '!', ' ')
            val start = m.range.first + (m.value.length - trimmedValue.length)
            val range = start..m.range.last
            if (isValidCue(raw, range, trimmedValue, true)) {
                cancelCandidates.add(ChangeCueMatch(range, trimmedValue, true))
            }
        }
        cancelCandidates.minByOrNull { it.range.first }?.let { return it }

        val changeCandidates = mutableListOf<ChangeCueMatch>()
        for (m in NoticeAttachmentFilter.change.findAll(raw)) {
            if (!NoticeAttachmentFilter.isCancelCue(m.value) && isValidCue(raw, m.range, m.value, false)) {
                changeCandidates.add(ChangeCueMatch(m.range, m.value, false))
            }
        }
        for (m in extraChange.findAll(raw)) {
            if (isValidCue(raw, m.range, m.value, false)) {
                changeCandidates.add(ChangeCueMatch(m.range, m.value, false))
            }
        }
        return changeCandidates.minWithOrNull(compareBy<ChangeCueMatch> { it.range.first }.thenByDescending { it.value.length })
    }

    fun isChange(text: String): Boolean = findChangeCue(text) != null

    private fun cleanPlaceValue(rawAfter: String): String {
        val stripped = rawAfter
            .trim()
            .trimStart('：', ':', '在', '于')
            .substringBefore('\n')
            .substringBefore('。')
            .replace(placeTrailingChatter, "")
            .trim()
            .trimEnd('了', '啦', '哦', '呀', '，', ',', '！', '!')
            .trim()
        return stripped.take(160)
    }

    private fun extractClockSpec(afterNorm: String): ClockSpec? {
        val matches = clockSpec.findAll(afterNorm).toList()
        if (matches.isEmpty()) return null
        val m = matches.first()
        val period = m.groupValues[1]
        val rawHourStr = m.groupValues[2]
        var hour = rawHourStr.toIntOrNull() ?: return null
        val colonMin = m.groupValues[3]
        val dianMin = m.groupValues[4]
        val minute = when {
            colonMin.isNotEmpty() -> colonMin.toIntOrNull() ?: return null
            dianMin == "半" -> 30
            dianMin.isNotEmpty() -> dianMin.removeSuffix("分").toIntOrNull() ?: return null
            else -> 0
        }
        var explicit24h = hour >= 13 || hour == 0 || (rawHourStr.length == 2 && rawHourStr.startsWith("0"))
        if (hour == 24 && minute == 0) {
            hour = 23
            explicit24h = true
        }
        if (hour !in 0..23 || minute !in 0..59) return null
        val bareClock = period.isEmpty() && !explicit24h && hour in 1..12
        return ClockSpec(period, hour, minute, bareClock)
    }

    private fun parseShift(cue: String, after: String): Pair<Int, Int>? {
        val isShiftCue = Regex("""推迟|延后|顺延|延期|延迟|提前""").containsMatchIn(cue)
        if (!isShiftCue) return null
        val m = shiftExpr.find(after) ?: return null
        val expr = m.groupValues[1].replace(" ", "")
        val sign = if (cue.startsWith("提前")) -1 else 1
        return when {
            expr == "半小时" || expr == "半个小时" -> (sign * 30) to 0
            expr.endsWith("小时") -> {
                val n = chineseNumber(expr.removeSuffix("个小时").removeSuffix("小时")) ?: return null
                if (n !in 1..24) return null
                (sign * n * 60) to 0
            }
            expr.endsWith("分钟") || expr.endsWith("分") -> {
                val n = chineseNumber(expr.removeSuffix("分钟").removeSuffix("分")) ?: return null
                if (n !in 1..720) return null
                (sign * n) to 0
            }
            expr.endsWith("天") || expr.endsWith("日") -> {
                val n = chineseNumber(expr.removeSuffix("天").removeSuffix("日")) ?: return null
                if (n !in 1..30) return null
                0 to (sign * n)
            }
            else -> null
        }
    }

    private fun isTargetPm(target: JSONObject, targetZdt: ZonedDateTime?): Boolean {
        if (target.optBoolean("timed", false) && targetZdt != null) {
            return targetZdt.hour >= 12
        }
        val period = target.optString("period")
        if (period in listOf("下午", "晚上", "傍晚")) return true
        return pmTextHint.containsMatchIn(target.optString("raw"))
    }

    private fun resolveHour(proposal: JSONObject, target: JSONObject, targetZdt: ZonedDateTime?): Int? {
        val rawHour = proposal.optInt("hour", -1)
        if (rawHour !in 0..23) return null
        val period = proposal.optString("period")
        val bareClock = proposal.optBoolean("bareClock", false)
        val cue = proposal.optString("cue")
        if (period.isNotEmpty()) {
            return when {
                rawHour < 12 && (period in listOf("下午", "晚上", "晚间", "傍晚") || (period == "中午" && rawHour in 1..3)) -> rawHour + 12
                rawHour == 12 && period == "凌晨" -> 0
                else -> rawHour
            }
        }
        if (!bareClock) return rawHour
        if (rawHour == 12) return 12
        val targetTimed = target.optBoolean("timed", false)
        val targetIsPm = isTargetPm(target, targetZdt)
        if (targetIsPm) {
            val pmHour = rawHour + 12
            if (cue.startsWith("提前") && targetTimed && targetZdt != null && rawHour < targetZdt.hour && pmHour > targetZdt.hour) {
                return rawHour
            }
            if (targetTimed && targetZdt != null && targetZdt.hour in 12..16 && rawHour == 11) {
                return 11
            }
            return pmHour
        }
        return if (rawHour in 1..5) rawHour + 12 else rawHour
    }

    private fun resolveProposalTimeInternal(
        proposal: JSONObject,
        target: JSONObject,
        zone: ZoneId = ZoneId.systemDefault()
    ): ResolvedTime? {
        if (proposal.optString("type") != "时间" || proposal.optBoolean("ambiguous")) return null
        val targetAt = target.optLong("at", 0L)
        val targetTimed = target.optBoolean("timed", false)
        val targetZdt = if (targetAt > 0L) Instant.ofEpochMilli(targetAt).atZone(zone) else null

        val shiftMinutes = proposal.optInt("shiftMinutes", 0)
        val shiftDays = proposal.optInt("shiftDays", 0)
        if (shiftMinutes != 0 || shiftDays != 0) {
            if (targetZdt == null) return null
            if (shiftMinutes != 0) {
                if (!targetTimed) return null
                val next = targetZdt.plusMinutes(shiftMinutes.toLong())
                return ResolvedTime(next.toInstant().toEpochMilli(), timed = true, preservedDate = true)
            }
            val next = targetZdt.plusDays(shiftDays.toLong())
            return ResolvedTime(next.toInstant().toEpochMilli(), timed = targetTimed, preservedClock = targetTimed)
        }

        if (proposal.optBoolean("clockOnly")) {
            if (targetZdt == null) return null
            val minute = proposal.optInt("minute", 0)
            if (minute !in 0..59) return null
            val resolvedHour = resolveHour(proposal, target, targetZdt) ?: return null
            val next = targetZdt.toLocalDate().atTime(resolvedHour, minute).atZone(zone)
            val preservedPm = proposal.optBoolean("bareClock") && resolvedHour >= 13 && isTargetPm(target, targetZdt)
            return ResolvedTime(
                at = next.toInstant().toEpochMilli(),
                timed = true,
                preservedDate = true,
                preservedPm = preservedPm
            )
        }

        val y = proposal.optInt("targetYear", 0)
        val mo = proposal.optInt("targetMonth", 0)
        val d = proposal.optInt("targetDay", 0)
        val explicitDate = if (y > 0 && mo in 1..12 && d in 1..31) runCatching { LocalDate.of(y, mo, d) }.getOrNull() else null

        if (explicitDate != null && proposal.optBoolean("dateOnly")) {
            if (targetTimed && targetZdt != null) {
                val next = explicitDate.atTime(targetZdt.toLocalTime()).atZone(zone)
                return ResolvedTime(next.toInstant().toEpochMilli(), timed = true, preservedClock = true)
            }
            val fallbackAt = proposal.optLong("at", 0L)
            if (fallbackAt > 0L) return ResolvedTime(fallbackAt, timed = false)
            return null
        }

        if (explicitDate != null && proposal.optBoolean("bareClock")) {
            val minute = proposal.optInt("minute", 0)
            if (minute !in 0..59) return null
            val resolvedHour = resolveHour(proposal, target, targetZdt) ?: return null
            val next = explicitDate.atTime(resolvedHour, minute).atZone(zone)
            val preservedPm = resolvedHour >= 13 && isTargetPm(target, targetZdt)
            return ResolvedTime(next.toInstant().toEpochMilli(), timed = true, preservedPm = preservedPm)
        }

        val directAt = proposal.optLong("at", 0L)
        if (directAt > 0L) {
            return ResolvedTime(directAt, timed = proposal.optBoolean("timed", false))
        }
        return null
    }

    fun resolveProposal(proposal: JSONObject, target: JSONObject): JSONObject? {
        return when (proposal.optString("type")) {
            "时间" -> {
                val r = resolveProposalTimeInternal(proposal, target) ?: return null
                JSONObject()
                    .put("type", "时间")
                    .put("at", r.at)
                    .put("timed", r.timed)
                    .put("preservedDate", r.preservedDate)
                    .put("preservedPm", r.preservedPm)
                    .put("preservedClock", r.preservedClock)
            }
            "地点" -> {
                val place = cleanPlaceValue(proposal.optString("value"))
                if (place.isBlank()) null else JSONObject().put("type", "地点").put("place", place)
            }
            "取消" -> JSONObject().put("type", "取消").put("cancelled", true)
            else -> JSONObject().put("type", proposal.optString("type", "说明")).put("value", proposal.optString("value"))
        }
    }

    fun describe(j: JSONObject): JSONObject {
        val raw = j.optString("raw").take(32000)
        val created = j.optLong("created").takeIf { it > 0L } ?: System.currentTimeMillis()
        val zone = ZoneId.systemDefault()
        val date = Instant.ofEpochMilli(created).atZone(zone).toLocalDate()
        val match = findChangeCue(raw)
        val kind = when {
            match != null -> "变更通知"
            result.containsMatchIn(raw) && !Regex("""(?:务必|请|需要|前)(?:各位|同学们|大家)?(?:提交|报名|参加|报送|填写|上传|完成)|截止""").containsMatchIn(raw) -> "结果公示"
            optional.containsMatchIn(raw) -> "自愿报名"
            j.optBoolean("isChitchat") -> "闲聊"
            Regex("""提交|填写|上传|缴费|报送|上交|完成|务必|必须""").containsMatchIn(raw) -> "需办理"
            Regex("""讲座|集合|会议|答辩|考试|活动|举行|参加|班会""").containsMatchIn(raw) -> "活动安排"
            Regex("""^(补充|附件|详见|另附|更正)""").containsMatchIn(raw) -> "补充说明"
            else -> "通知"
        }
        j.put("category", kind)
        if (kind == "结果公示" || kind == "闲聊") {
            j.put("quiet", true).put("needsConfirm", false).put("confirmReason", "")
        } else j.remove("quiet")

        // Normalize Chinese clock numerals and cross-line/cross-word period cues for unconfirmed local notices
        if (match == null &&
            !j.optBoolean("active") &&
            !j.optBoolean("userConfirmed") &&
            !j.has("resolved") &&
            !j.optBoolean("linked") &&
            j.optString("source") !in listOf("AI", "自动 AI", "手动添加") &&
            kind !in listOf("结果公示", "闲聊")
        ) {
            val reAnalyzed = analyzeOffline(raw, today = date, zone = zone)
            val prevAt = j.optLong("at", 0L)
            val pmShiftFix = j.optBoolean("timed") &&
                reAnalyzed.hasClock &&
                prevAt > 0L &&
                reAnalyzed.startTimeMillis - prevAt == 12L * 3600_000L
            if (reAnalyzed.startTimeMillis > 0L && reAnalyzed.hasClock && (!j.optBoolean("timed") || pmShiftFix)) {
                j.put("at", reAnalyzed.startTimeMillis)
                    .put("timed", true)
                    .put("timeKind", reAnalyzed.timeKind)
                    .put("confidence", reAnalyzed.confidence)
                    .put("needsConfirm", reAnalyzed.needsConfirmation)
                    .put("confirmReason", reAnalyzed.confirmReason)
                if (reAnalyzed.endTimeMillis > reAnalyzed.startTimeMillis) {
                    j.put("endAt", reAnalyzed.endTimeMillis)
                } else {
                    j.remove("endAt")
                }
                if (reAnalyzed.deadlineMillis > 0L) j.put("deadlineAt", reAnalyzed.deadlineMillis)
                if (reAnalyzed.eventStartMillis > 0L) j.put("eventAt", reAnalyzed.eventStartMillis)
            }
            if (j.optString("place").isBlank() && reAnalyzed.location.isNotBlank()) {
                j.put("place", reAnalyzed.location)
            }
        }

        if (match != null) {
            val after = raw.substring(match.range.last + 1).trim().trimStart('：', ':').substringBefore('\n').substringBefore('。').trim()
            val afterNorm = normalizeChineseClock(after)
            val before = raw.substring(0, match.range.first)
            val ctxBefore = before.takeLast(14) + match.value
            val shift = if (match.isCancel) null else parseShift(match.value, after)
            val hasExplicitDate = dated.containsMatchIn(afterNorm)
            val clockHit = extractClockSpec(afterNorm)
            val hasClock = clockHit != null || clockOnly.containsMatchIn(after)
            val lastPlaceIdx = placeCueBefore.findAll(ctxBefore).lastOrNull()?.range?.last ?: -1
            val lastTimeIdx = timeCueBefore.findAll(ctxBefore).lastOrNull()?.range?.last ?: -1
            val placeCloserThanTime = lastPlaceIdx >= 0 && lastPlaceIdx > lastTimeIdx
            val type = when {
                match.isCancel -> "取消"
                before.endsWith("材料要求") || match.value.contains("材料") -> "材料"
                placeCloserThanTime && !hasExplicitDate && !hasClock && shift == null -> "地点"
                shift != null || hasExplicitDate || hasClock -> "时间"
                placeCueBefore.containsMatchIn(ctxBefore) || placeLikeAfter.containsMatchIn(after) -> "地点"
                else -> "说明"
            }
            val cleanedValue = if (type == "地点") cleanPlaceValue(after) else after.take(500)
            val proposal = JSONObject()
                .put("type", type)
                .put("value", cleanedValue)
                .put("cue", match.value)
            if (type == "时间") {
                if (shift != null) {
                    if (shift.first != 0) proposal.put("shiftMinutes", shift.first)
                    if (shift.second != 0) proposal.put("shiftDays", shift.second)
                } else {
                    val a = RuleBasedAnalyzer.analyze(afterNorm, today = date, zoneId = zone)
                    if (a.confirmReason.contains("多个")) {
                        proposal.put("ambiguous", true)
                    } else if (hasExplicitDate) {
                        if (a.startTimeMillis > 0L) {
                            val resolvedDate = Instant.ofEpochMilli(a.startTimeMillis).atZone(zone).toLocalDate()
                            proposal.put("targetYear", resolvedDate.year)
                                .put("targetMonth", resolvedDate.monthValue)
                                .put("targetDay", resolvedDate.dayOfMonth)
                            if (clockHit != null) {
                                proposal.put("hour", clockHit.hour)
                                    .put("minute", clockHit.minute)
                                    .put("period", clockHit.period)
                                    .put("bareClock", clockHit.bareClock)
                                    .put("at", a.startTimeMillis)
                                    .put("timed", true)
                            } else {
                                val impliedPeriod = Regex("""今晚|明晚|明早""").containsMatchIn(afterNorm)
                                proposal.put("at", a.startTimeMillis)
                                    .put("timed", a.hasClock)
                                    .put("dateOnly", !impliedPeriod && !a.hasClock)
                            }
                        }
                    } else if (clockHit != null) {
                        proposal.put("clockOnly", true)
                            .put("bareClock", clockHit.bareClock)
                            .put("hour", clockHit.hour)
                            .put("minute", clockHit.minute)
                            .put("period", clockHit.period)
                    }
                }
            }
            j.put("proposal", proposal)
        } else j.remove("proposal")

        val suggestions = JSONArray()
        if (match == null &&
            kind !in listOf("结果公示", "闲聊", "变更通知") &&
            !rescheduleComparison.containsMatchIn(raw)
        ) {
            val clauses = splitTaskClauses(raw)
            for (part in clauses) {
                if (suggestions.length() >= 12) break
                if (!dated.containsMatchIn(part) || !action.containsMatchIn(part)) continue
                if (isChange(part)) continue
                val a = analyzeOffline(part, today = date, zone = zone)
                if (a.startTimeMillis <= 0L || a.confirmReason.contains("多个")) continue
                val title = extractStepTitle(part, a.title)
                val key = UUID.nameUUIDFromBytes((j.getString("id") + "|" + part).toByteArray()).toString()
                if ((0 until suggestions.length()).any { suggestions.getJSONObject(it).getString("id") == key }) continue
                val period = periodToken.find(part)?.value?.let(::canonicalPeriod) ?: "全天"
                val step = JSONObject()
                    .put("id", key)
                    .put("name", title.take(60))
                    .put("raw", part)
                    .put("at", a.startTimeMillis)
                    .put("period", period)
                    .put("timeKind", a.timeKind)
                    .put("timed", a.hasClock)
                    .put("place", a.location)
                    .put("tag", a.suggestedCategory)
                    .put("confidence", a.confidence)
                    .put("note", part)
                    .put("created", j.optLong("created"))
                    .put("group", j.optString("group"))
                    .put("sender", j.optString("sender"))
                    .put("parent", j.getString("id"))
                if (a.endTimeMillis > a.startTimeMillis) {
                    step.put("endAt", a.endTimeMillis)
                }
                suggestions.put(step)
            }
        }
        val ai = j.optJSONArray("aiSteps")
        if (ai != null && ai.length() in 2..12 && kind !in listOf("变更通知", "结果公示", "闲聊") && !j.optBoolean("active")) {
            val validated = JSONArray()
            for (i in 0 until ai.length()) {
                val row = ai.optJSONObject(i) ?: continue
                val evidence = row.optString("raw")
                if (evidence.length !in 3..800 || !raw.contains(evidence) || row.optString("name").isBlank() || row.optLong("at") !in 1..253402300799999L) continue
                val key = UUID.nameUUIDFromBytes((j.getString("id") + "|ai|" + i).toByteArray()).toString()
                validated.put(
                    JSONObject().put("id", key).put("name", row.optString("name").take(80)).put("raw", evidence).put("at", row.optLong("at"))
                        .put("timed", row.optBoolean("timed")).put("timeKind", row.optString("timeKind")).put("place", row.optString("place").take(160))
                        .put("confidence", row.optInt("confidence", 50).coerceIn(0, 100)).put("note", evidence).put("tag", j.optString("tag"))
                        .put("created", j.optLong("created")).put("group", j.optString("group"))
                        .put("sender", j.optString("sender")).put("parent", j.getString("id"))
                )
            }
            if (validated.length() == ai.length()) {
                j.put("steps", validated).put("reviewOnly", true)
                return j
            }
        }
        if (!j.optBoolean("active") && suggestions.length() > 1) j.put("steps", suggestions) else j.remove("steps")
        if (j.has("steps") || kind in listOf("变更通知", "自愿报名", "结果公示", "闲聊", "补充说明")) j.put("reviewOnly", true)
        else j.remove("reviewOnly")
        return j
    }

    private fun mentionsTargetDate(noticeRaw: String, noticeRefMillis: Long, targetZdt: ZonedDateTime, zone: ZoneId): Boolean {
        val m = targetZdt.monthValue
        val d = targetZdt.dayOfMonth
        if (Regex("""(?<!\d)${m}月${d}(?!\d)""").containsMatchIn(noticeRaw)) return true
        val noticeDate = Instant.ofEpochMilli(noticeRefMillis).atZone(zone).toLocalDate()
        val diff = java.time.temporal.ChronoUnit.DAYS.between(noticeDate, targetZdt.toLocalDate())
        return when (diff) {
            0L -> Regex("""今天|今日|今晚""").containsMatchIn(noticeRaw)
            1L -> Regex("""明天|明日|明早|明晚""").containsMatchIn(noticeRaw)
            2L -> noticeRaw.contains("后天")
            else -> false
        }
    }

    fun suggestTargets(c: Context, noticeId: String): JSONArray {
        val notice = Store.findItem(c, noticeId) ?: return JSONArray()
        val proposal = notice.optJSONObject("proposal") ?: return JSONArray()
        val group = notice.optString("group")
        if (group.isBlank()) return JSONArray()
        val allItems = Store.loadAllItems(c)
        val byId = allItems.associateBy { it.optString("id") }
        val zone = ZoneId.systemDefault()
        val noticeSender = notice.optString("sender")
        val noticeRaw = notice.optString("raw")
        val noticeTs = notice.optLong("updated").takeIf { it > 0L }
            ?: notice.optLong("created").takeIf { it > 0L }
            ?: System.currentTimeMillis()
        val pType = proposal.optString("type")

        data class Scored(
            val task: JSONObject,
            val score: Int,
            val reasons: List<String>,
            val resolved: ResolvedTime?,
            val taskTs: Long
        )

        val scoredList = mutableListOf<Scored>()
        for (task in allItems) {
            if (task.optString("id") == noticeId) continue
            if (!task.optBoolean("active") || task.optBoolean("done") || task.optBoolean("cancelled")) continue
            if (task.optString("group") != group) continue

            var score = 0
            val reasons = mutableListOf<String>()
            val taskSender = task.optString("sender").ifBlank {
                byId[task.optString("parent")]?.optString("sender").orEmpty()
            }
            if (noticeSender.isNotBlank() && taskSender.isNotBlank()) {
                if (noticeSender == taskSender) {
                    score += 18
                    reasons.add("同发送者")
                } else {
                    score -= 6
                }
            }

            val taskAt = task.optLong("at", 0L)
            val taskZdt = if (taskAt > 0L) Instant.ofEpochMilli(taskAt).atZone(zone) else null
            if (taskZdt != null && mentionsTargetDate(noticeRaw, noticeTs, taskZdt, zone)) {
                score += 24
                reasons.add("日期吻合")
            }

            val taskPlace = task.optString("place").trim().trimStart('在', '于')
            if (taskPlace.length >= 2 && noticeRaw.contains(taskPlace)) {
                score += 20
                reasons.add("地点吻合")
            }

            val sim = TopicMatcher.computeTopicSimilarity(task.optString("name"), task.optString("raw"), noticeRaw)
            if (sim > 0) {
                score += (sim / 2).coerceAtMost(35)
                reasons.add("主题匹配")
            } else if (sim < 0) {
                score += (sim / 2).coerceAtLeast(-25)
            }

            val taskTs = task.optLong("updated").takeIf { it > 0L } ?: task.optLong("created", 0L)
            val delta = noticeTs - taskTs
            when {
                delta in 0..15 * 60_000L -> {
                    score += 22
                    reasons.add("刚刚发布")
                }
                delta in (15 * 60_000L + 1)..2 * 60 * 60_000L -> {
                    score += 16
                    reasons.add("近期消息")
                }
                delta in (2 * 60 * 60_000L + 1)..24 * 60 * 60_000L -> {
                    score += 10
                    reasons.add("今日相关")
                }
                delta in (24 * 60 * 60_000L + 1)..3 * 24 * 60 * 60_000L -> score += 4
                delta < 0L -> score -= 4
            }

            val resolved = if (pType == "时间") resolveProposalTimeInternal(proposal, task, zone) else null
            if (pType == "时间" && proposal.optBoolean("clockOnly")) {
                if (task.optBoolean("timed") && taskAt >= noticeTs - 24 * 60 * 60_000L) {
                    score += 6
                }
                if (resolved != null && resolved.at == taskAt) {
                    score -= 8
                }
            } else if (pType == "地点") {
                val targetPlace = cleanPlaceValue(proposal.optString("value"))
                if (targetPlace.isNotBlank() && task.optString("place").trim() == targetPlace) {
                    score -= 8
                }
            }
            scoredList.add(Scored(task, score, reasons, resolved, taskTs))
        }

        scoredList.sortWith(
            compareByDescending<Scored> { it.score }
                .thenByDescending { it.taskTs }
                .thenBy { abs(it.task.optLong("at", Long.MAX_VALUE) - noticeTs) }
        )

        val out = JSONArray()
        for (item in scoredList) {
            val row = JSONObject()
                .put("targetId", item.task.getString("id"))
                .put("name", item.task.optString("name"))
                .put("score", item.score)
                .put("reasons", JSONArray(item.reasons))
                .put("oldAt", item.task.optLong("at"))
                .put("oldTimed", item.task.optBoolean("timed"))
                .put("oldPlace", item.task.optString("place"))
            if (item.resolved != null) {
                row.put("resolvedAt", item.resolved.at)
                    .put("resolvedTimed", item.resolved.timed)
                    .put("preservedDate", item.resolved.preservedDate)
                    .put("preservedPm", item.resolved.preservedPm)
                    .put("preservedClock", item.resolved.preservedClock)
            }
            out.put(row)
        }
        return out
    }

    private fun latestActiveChange(task: JSONObject): JSONObject? {
        val changes = task.optJSONArray("changes") ?: return null
        for (i in changes.length() - 1 downTo 0) {
            val entry = changes.optJSONObject(i) ?: continue
            if (!entry.optBoolean("undone", false)) return entry
        }
        return null
    }

    private fun matchesPostChangeState(task: JSONObject, log: JSONObject): Boolean {
        if (log.optString("id").isBlank()) return false
        if (task.optLong("at") != log.optLong("after")) return false
        if (task.optBoolean("timed") != log.optBoolean("newTimed")) return false
        if (task.optString("place") != log.optString("newPlace")) return false
        if (task.optString("note") != log.optString("newNote")) return false
        if (task.optBoolean("done") != log.optBoolean("newDone")) return false
        if (task.optBoolean("cancelled") != log.optBoolean("newCancelled")) return false
        if (task.optLong("endAt", 0L) != log.optLong("newEndAt", 0L)) return false
        if (task.optLong("deadlineAt", 0L) != log.optLong("newDeadlineAt", 0L)) return false
        if (task.optLong("eventAt", 0L) != log.optLong("newEventAt", 0L)) return false
        return true
    }

    fun canUndo(task: JSONObject): Boolean {
        if (!task.optBoolean("active")) return false
        val latest = latestActiveChange(task) ?: return false
        return matchesPostChangeState(task, latest)
    }

    fun apply(c: Context, req: JSONObject) {
        val db = Store.db(c)
        val touched = mutableListOf<JSONObject>()
        fun write(j: JSONObject) {
            db.execSQL("INSERT OR REPLACE INTO items VALUES(?,?)", arrayOf(j.getString("id"), j.toString()))
            touched.add(j)
        }
        db.beginTransaction()
        try {
            when (req.getString("op")) {
                "add" -> {
                    val notice = Store.findItem(c, req.getString("id"))
                    require(notice != null && notice.optBoolean("inbox") && notice.optString("threadRev") == req.optString("rev")) { "通知已变化，请重新打开" }
                    val steps = notice.getJSONArray("steps")
                    val ids = req.getJSONArray("ids")
                    require(ids.length() > 0) { "请先选择任务" }
                    for (i in 0 until ids.length()) {
                        val key = ids.getString(i)
                        val step = (0 until steps.length()).map { steps.getJSONObject(it) }.firstOrNull { it.optString("id") == key }
                        require(step != null && Store.findItem(c, key) == null) { "任务已加入或内容已变化" }
                        val child = JSONObject(step.toString()).put("active", true).put("inbox", false).put("source", "关联任务")
                        if (child.optString("sender").isBlank() && notice.optString("sender").isNotBlank()) {
                            child.put("sender", notice.optString("sender"))
                        }
                        child.put(if (child.optString("timeKind") == "deadline") "deadlineAt" else "eventAt", child.getLong("at"))
                        write(child)
                    }
                    notice.put("linked", true).put("partial", (0 until steps.length()).any { Store.findItem(c, steps.getJSONObject(it).getString("id")) == null })
                    notice.put("arranged", true).put("threadRev", UUID.randomUUID().toString())
                    write(notice)
                }
                "apply" -> {
                    val notice = Store.findItem(c, req.getString("id"))
                    require(notice != null && notice.optBoolean("inbox") && notice.optString("threadRev") == req.optString("rev")) { "通知已变化，请重新打开" }
                    val group = notice.optString("group")
                    val task = Store.findItem(c, req.getString("target"))
                    require(
                        !notice.has("resolved") &&
                            task != null &&
                            task.optBoolean("active") &&
                            !task.optBoolean("done") &&
                            !task.optBoolean("cancelled") &&
                            task.optString("group") == group &&
                            group.isNotBlank() &&
                            task.getString("id") != notice.getString("id") &&
                            task.optLong("at") == req.optLong("oldAt") &&
                            task.optString("place") == req.optString("oldPlace") &&
                            (!req.has("oldNote") || task.optString("note") == req.optString("oldNote")) &&
                            (!req.has("oldTimed") || task.optBoolean("timed") == req.optBoolean("oldTimed"))
                    ) { "待办已变化，请重新选择" }
                    val p = notice.getJSONObject("proposal")
                    val pType = p.getString("type")
                    val history = task.optJSONArray("changes") ?: JSONArray()
                    val changeId = UUID.randomUUID().toString()
                    val log = JSONObject()
                        .put("id", changeId)
                        .put("when", System.currentTimeMillis())
                        .put("type", pType)
                        .put("notice", notice.getString("id"))
                        .put("evidence", notice.optString("raw").take(500))
                        .put("before", task.optLong("at"))
                        .put("oldTimed", task.optBoolean("timed"))
                        .put("hadEndAt", task.has("endAt"))
                        .put("oldEndAt", task.optLong("endAt", 0L))
                        .put("hadDeadlineAt", task.has("deadlineAt"))
                        .put("oldDeadlineAt", task.optLong("deadlineAt", 0L))
                        .put("hadEventAt", task.has("eventAt"))
                        .put("oldEventAt", task.optLong("eventAt", 0L))
                        .put("oldPlace", task.optString("place"))
                        .put("oldNote", task.optString("note"))
                        .put("oldDone", task.optBoolean("done"))
                        .put("oldCancelled", task.optBoolean("cancelled"))
                        .put("oldNoticeQuiet", notice.optBoolean("quiet"))
                        .put("oldNoticeNeedsConfirm", notice.optBoolean("needsConfirm"))
                        .put("oldNoticeArranged", notice.optBoolean("arranged"))

                    when (pType) {
                        "取消" -> task.put("cancelled", true).put("done", true)
                        "地点" -> {
                            val nextPlace = cleanPlaceValue(p.optString("value"))
                            require(nextPlace.isNotBlank()) { "地点不明确" }
                            task.put("place", nextPlace)
                        }
                        "时间" -> {
                            val resolved = resolveProposalTimeInternal(p, task)
                            require(resolved != null && resolved.at > 0L) { "时间不明确，请手动编辑" }
                            val expectedAt = req.optLong("expectedAt", 0L)
                            if (expectedAt > 0L) {
                                require(resolved.at == expectedAt) { "时间预览已变化，请重新核对" }
                            }
                            val old = task.optLong("at")
                            val next = resolved.at
                            for (key in listOf("deadlineAt", "eventAt")) {
                                if (task.optLong(key) == old) task.put(key, next)
                            }
                            task.put("at", next).put("timed", resolved.timed).remove("endAt")
                        }
                        else -> task.put("note", (task.optString("note") + "\n" + notice.getString("raw").take(500)).trim())
                    }

                    log.put("after", task.optLong("at"))
                        .put("newTimed", task.optBoolean("timed"))
                        .put("newEndAt", task.optLong("endAt", 0L))
                        .put("newDeadlineAt", task.optLong("deadlineAt", 0L))
                        .put("newEventAt", task.optLong("eventAt", 0L))
                        .put("newPlace", task.optString("place"))
                        .put("newNote", task.optString("note"))
                        .put("newDone", task.optBoolean("done"))
                        .put("newCancelled", task.optBoolean("cancelled"))
                        .put("undone", false)
                    task.put("changes", history.put(log))
                    if (task.has("threadRev")) {
                        task.put("threadRev", UUID.randomUUID().toString())
                    }
                    notice.put("resolved", task.getString("id"))
                        .put("resolvedChangeId", changeId)
                        .put("quiet", true)
                        .put("needsConfirm", false)
                        .put("arranged", true)
                        .put("threadRev", UUID.randomUUID().toString())
                    write(task)
                    write(notice)
                }
                "undo" -> {
                    val taskId = req.optString("target").ifBlank { req.getString("id") }
                    val task = Store.findItem(c, taskId)
                    require(task != null && task.optBoolean("active")) { "待办不存在或已删除" }
                    val latest = latestActiveChange(task)
                    require(latest != null) { "没有可撤销的变更" }
                    val requestedChangeId = req.optString("changeId")
                    require(latest.optString("id").isNotBlank()) { "早期变更记录缺少撤销快照，请手动编辑" }
                    if (requestedChangeId.isNotBlank()) {
                        require(latest.optString("id") == requestedChangeId) { "变更记录已变化，请刷新后重试" }
                    }
                    if (req.has("rev") && req.optString("rev").isNotBlank() && task.has("threadRev")) {
                        require(task.optString("threadRev") == req.optString("rev")) { "待办已变化，请重新打开" }
                    }
                    if (req.has("expectedAt")) {
                        require(task.optLong("at") == req.optLong("expectedAt")) { "待办已被手动修改，无法安全撤销" }
                    }
                    if (req.has("expectedPlace")) {
                        require(task.optString("place") == req.optString("expectedPlace")) { "待办已被手动修改，无法安全撤销" }
                    }
                    if (req.has("expectedDone")) {
                        require(task.optBoolean("done") == req.optBoolean("expectedDone")) { "待办状态已变化，无法安全撤销" }
                    }
                    if (req.has("expectedCancelled")) {
                        require(task.optBoolean("cancelled") == req.optBoolean("expectedCancelled")) { "待办状态已变化，无法安全撤销" }
                    }
                    require(matchesPostChangeState(task, latest)) { "待办已被手动修改，无法安全撤销，请手动编辑" }

                    task.put("at", latest.getLong("before"))
                        .put("timed", latest.optBoolean("oldTimed"))
                        .put("place", latest.optString("oldPlace"))
                        .put("note", latest.optString("oldNote"))
                        .put("done", latest.optBoolean("oldDone"))
                        .put("cancelled", latest.optBoolean("oldCancelled"))
                    if (latest.optBoolean("hadEndAt") && latest.optLong("oldEndAt") > 0L) {
                        task.put("endAt", latest.optLong("oldEndAt"))
                    } else {
                        task.remove("endAt")
                    }
                    if (latest.optBoolean("hadDeadlineAt") && latest.optLong("oldDeadlineAt") > 0L) {
                        task.put("deadlineAt", latest.optLong("oldDeadlineAt"))
                    } else {
                        task.remove("deadlineAt")
                    }
                    if (latest.optBoolean("hadEventAt") && latest.optLong("oldEventAt") > 0L) {
                        task.put("eventAt", latest.optLong("oldEventAt"))
                    } else {
                        task.remove("eventAt")
                    }
                    latest.put("undone", true).put("undoneAt", System.currentTimeMillis())
                    if (task.has("threadRev")) {
                        task.put("threadRev", UUID.randomUUID().toString())
                    }
                    write(task)

                    val noticeId = latest.optString("notice")
                    if (noticeId.isNotBlank()) {
                        val notice = Store.findItem(c, noticeId)
                        if (notice != null &&
                            notice.optString("resolved") == task.getString("id") &&
                            notice.optString("resolvedChangeId").let { it.isBlank() || it == latest.optString("id") }
                        ) {
                            notice.remove("resolved")
                            notice.remove("resolvedChangeId")
                            if (latest.optBoolean("oldNoticeQuiet")) notice.put("quiet", true) else notice.remove("quiet")
                            notice.put("needsConfirm", latest.optBoolean("oldNoticeNeedsConfirm"))
                            if (latest.optBoolean("oldNoticeArranged")) notice.put("arranged", true) else notice.remove("arranged")
                            describe(notice)
                            notice.put("threadRev", UUID.randomUUID().toString())
                            write(notice)
                        }
                    }
                }
                else -> throw IllegalArgumentException("未知操作")
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        ReminderScheduler.syncChanged(c, touched.toList())
        PrismWidgets.refresh(c)
        Store.signal()
    }
}
