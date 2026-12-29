package com.campus.campus_prism

import android.content.Context
import com.campus.noticetodo.analyzer.RuleBasedAnalyzer
import com.campus.noticetodo.service.NoticeAttachmentFilter
import com.campus.noticetodo.service.TopicMatcher
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import kotlin.math.abs

/**
 * Conservative local cross-group duplicate detector for campus inbox notices.
 *
 * Read-only and bounded: inspects recent inbox records from other groups within
 * the last 24 hours without mutating database state or input JSONObjects.
 */
internal object ForwardMatcher {
    private const val WINDOW_MS = 24L * 60L * 60L * 1000L
    private const val MAX_SCAN_ROWS = 60
    private const val MAX_RAW_LEN = 4096
    private const val MIN_CORE_EXACT_LEN = 12
    private const val MIN_CORE_NEAR_LEN = 14
    private const val MIN_SPECIFIC_RESIDUE_LEN = 4

    private val groupCountSuffix = Regex("""[（(]\s*\d+\s*(?:条(?:新?消息)?)?\s*[）)]$""")
    private val specialCareRegex = Regex("""(?:\[特别关心\]|【特别关心】)\s*""")
    private val mentionRegex = Regex("""(?:[\[【])?@(?:全体成员|所有人|[\u4e00-\u9fa5A-Za-z0-9_\-·]{1,24}(?=\s|$))(?:[\]】])?""")
    private val urlRegex = Regex("""https?://[^\s\u4e00-\u9fa5<>"]+""", RegexOption.IGNORE_CASE)

    private val attachmentPlaceholderLine = Regex(
        """^(?:\[(?:图片|群文件|文件|动画表情|表情|语音|视频|位置|红包|转账)\]|""" +
            """【(?:图片|群文件|文件|图片通知|动画表情|表情|语音|视频|位置|红包|转账)】)(?:\s*.*)?$|""" +
            """^收到\s*\d+\s*张通知附图$"""
    )
    private val attachmentOnlyPhrase = Regex(
        """^(?:请)?(?:各位同学|同学们|大家|各位)?(?:查收|查看|看下|看一下|注意查看)?""" +
            """(?:详见|见|附|如|请见|请看|已上传|上传了)?(?:下图|上图|图|图片|附件|群文件|文件|链接|二维码)""" +
            """(?:如下|见下|见上|请查收)?[\s！!。,.，:：~～]*$"""
    )

    private val forwardBracketPrefix = Regex(
        """^(?:【(?:转发|转|代转|转通知|转发通知|学院转发|年级转发|班级转发|班群转发|紧急转发|重要转发)】|""" +
            """\[(?:转发|转|代转|转通知|转发通知)\])\s*"""
    )
    private val forwardLabelPrefix = Regex(
        """^(?:(?:帮|帮忙|代|学院|老师|辅导员|班长|学委|团支书|教务|学工|团委)?""" +
            """(?:转发|代转|转)(?:自[\u4e00-\u9fa5A-Za-z0-9_\-]{1,18}|(?:一条|个|学院|年级|班级|学校|教务|团委|学工)?通知|一下|如下)?""" +
            """|以下(?:为|是)?(?:转发|转)(?:的)?(?:通知|消息)?|附转发(?:通知)?)\s*[:：]\s*"""
    )
    private val standaloneForwardLine = Regex(
        """^(?:(?:帮|帮忙|代|学院|老师|辅导员|班长|学委|团支书|教务|学工|团委)?""" +
            """(?:转发|代转|转)(?:自[\u4e00-\u9fa5A-Za-z0-9_\-]{1,18}|(?:一条|个|学院|年级|班级|学校|教务|团委|学工)?通知|一下|如下)?""" +
            """|以下(?:为|是)?(?:转发|转)(?:的)?(?:通知|消息)?|附转发(?:通知)?)\s*[:：！!。~～]*$"""
    )
    private val forwardFooterSuffix = Regex(
        """(?:[\s，,。！!~～]{0,8}(?:[\[【（(](?:转发|转|代转)[\]】）)]|""" +
            """(?:请|麻烦)?(?:各位同学|同学们|大家|各位)?(?:相互转告|互相转告|知悉|周知|留意一下|注意查看|及时查看|收到请回复|看到请回复))){1,3}[\s！!。~～]*$"""
    )

    private val genericBracketTag = Regex(
        """(?:【|\[)(?:通知|公告|重要|紧急|重要通知|紧急通知|转发|转|代转|转发通知|学院通知|班级通知|班群通知|年级通知|温馨提示|提醒|特别关心)(?:】|\])"""
    )
    private val leadingBracketTopic = Regex("""^(?:【([^】]{2,28})】|\[([^\]]{2,28})\])""")
    private val genericBracketSet = setOf(
        "通知", "公告", "重要", "紧急", "重要通知", "紧急通知", "转发", "转", "代转",
        "转发通知", "补充", "更正", "附件", "补充说明", "群文件", "文件", "图片",
        "特别关心", "变更", "变更通知", "提醒", "温馨提示", "学院通知", "班级通知",
        "班群通知", "年级通知", "空通知", "图片通知"
    )

    private val extraChangeRegex = Regex(
        """【(?:变更|更正|勘误|改期|取消|变更通知)】|\[(?:变更|更正|勘误|改期|取消)\]|""" +
            """(?:^|[\s，,。；;！!])(?:更正|勘误)\s*[:：]|""" +
            """(?:时间|地点|教室|场地|日期|安排|方案|名单|要求|通知)(?:已|现|临时)?(?:变更|更正|修改|变动|调整)|""" +
            """修改为|变更为|重新安排|因故(?:取消|推迟|延期|改期|暂停|停办)"""
    )

    private val weekdaySynRegex = Regex("""(?:星期|礼拜)([一二三四五六日天])""")
    private val parenWeekdayAfterDate = Regex("""(\d{1,2}月\d{1,2}[日号]?|\d{1,2}[/-]\d{1,2})\s*[（(]\s*周[一二三四五六日]\s*[）)]""")
    private val shortEveningClock = Regex("""(?<![今明昨傍夜])晚(?=(?:十二|十一|十|[一二两三四五六七八九]|\d{1,2})(?:[:：]|点))""")
    private val shortMorningClock = Regex("""(?<![今明昨清])早(?=(?:十二|十一|十|[一二两三四五六七八九]|\d{1,2})(?:[:：]|点))""")
    private val cnClockRegex = Regex(
        """(二十[一二三四]?|十[一二三四五六七八九]?|[一二两三四五六七八九])点(半|整|(?:[一二三四五]?十[一二三四五六七八九]?|[一二三四五六七八九])分?)?"""
    )
    private val exactClockZero = Regex("""(\d{1,2})点整""")
    private val cnOrdinalRegex = Regex("""第(二十[一二三四五六七八九]?|十[一二三四五六七八九]?|[一二两三四五六七八九])""")
    private val cnTeachingBuildingRegex = Regex("""教(十|[一二三四五六七八九])""")
    private val teachingRoomCompactRegex = Regex("""教(\d{1,2})\s*[-]?\s*(\d{2,4})""")
    private val cnStructCounterRegex = Regex(
        """(十[一二三四五六七八九]?|[一二两三四五六七八九])(班|组|批|楼|层|号楼|号教室|号报告厅|号会议室|号机房|号实验室|区|栋|座|单元)"""
    )

    private val numberTokenRegex = Regex("""(?<![A-Za-z0-9.])\d+(?:\.\d+)?(?![A-Za-z0-9.])""")
    private val meetingIdGroupRegex = Regex("""(?<![A-Za-z0-9])\d{3}[- ]?\d{3}[- ]?\d{3,4}(?![A-Za-z0-9])""")
    private val alphaNumCodeRegex = Regex("""(?<![A-Za-z0-9])(?:[A-Za-z]{1,4}[-]?\d{1,4}|\d{1,3}[A-Za-z]{1,2})(?![A-Za-z0-9])""")
    private val sectionLabelRegex = Regex("""(?<![A-Za-z0-9])([A-Za-z甲乙丙丁])(组|班|卷|区|座|栋|楼|馆|厅|室)""")

    private val harmlessNegationMask = Regex(
        """(?:不要|请勿|切勿|勿|别|莫|不可|不得)(?:迟到|错过|忘记|忘|缺席|喧哗|拍照|外传|泄露|私自转发)|""" +
            """别忘了|逾期不候|过时不候|过期不候|不见不散|""" +
            """不(?:晚于|迟于|少于|低于|超过|多于|小于|大于|限于|限|足|够|等|同|一|仅|止|只|管|论)|""" +
            """无(?:论|管|限制|限|条件|异议)|未(?:尽事宜|能|及时)|免费"""
    )
    private val substantiveNegationRegex = Regex(
        """无需|无须|不必|不用|不需要|不要求|非强制|非必须|非必选|免交|免提交|免参加|免考|免测|免修|免填|免报|免予|免于|""" +
            """可以不|可不|暂不|暂免|不再|不予|停课|停开|闭馆|停止|暂停|暂缓|取消|作废|""" +
            """无权|无法|无效|无课|无安排|无活动|无讲座|无考试|无作业|无要求|未通过|未开放|未安排|未开始|未开启|没有|""" +
            """(?:不得|禁止|严禁|切勿|请勿|不要|不可|不能|不允许|不开放|不接受|不受理|不安排|不组织|不开展|不进行|不举行|不举办|不开|不上|不考|不交|不提交|不上交|不参加|不参会|不填写|不填|不报名|不报)"""
    )
    private val optionalPolarityRegex = Regex("""自愿|非强制|非必须|非必选|可自行(?:报名|参加)|按需(?:报名|参加)|有意向|感兴趣|选修|自选""")
    private val mandatoryPolarityRegex = Regex("""必须|务必|强制|全员|全体(?:同学)?(?:必须|务必|参加)|一律|不得缺席|不可缺席|不要缺席|请勿缺席""")

    private val campusRegex = Regex("""九龙湖|四牌楼|丁家桥|无锡校区|苏州校区|东校区|西校区|南校区|北校区|新校区|老校区""")
    private val onlinePlatformRegex = Regex("""腾讯会议|雨课堂|钉钉|飞书会议|飞书|zoom|teams|b站|直播间|网络直播|线上""", RegexOption.IGNORE_CASE)
    private val offlineCueRegex = Regex("""线下""")
    private val labeledPlaceRegex = Regex(
        """(?:活动地点|会议地点|讲座地点|考试地点|集合地点|提交地点|上课地点|地点|教室|场地|地址)\s*[:：]\s*([\u4e00-\u9fa5A-Za-z0-9_\-（）()·]{2,28})"""
    )
    private val venueNounRegex = Regex(
        """(?:九龙湖|四牌楼|丁家桥|东校区|西校区|南校区|北校区)?""" +
            """[\u4e00-\u9fa5A-Za-z0-9_\-]{0,10}""" +
            """(?:大礼堂|报告厅|学术厅|阶梯教室|多媒体教室|会议室|教室|机房|实验室(?!安全|管理|制度)|研讨室|活动中心|体育馆|操场|田径场|图书馆(?!志愿|借阅|招新)|行政楼|学工办|学院楼|院楼|实训中心|礼堂|广场|焦廷标馆|纪忠楼|田家炳楼|健雄院)""" +
            """[0-9A-Za-z_\-]*"""
    )
    private val buildingRoomRegex = Regex(
        """(?:教学楼|教|研|实验楼|综合楼|行政楼|工训中心)[0-9A-Za-z][0-9A-Za-z_\-]{0,8}|""" +
            """(?<![A-Za-z0-9])[A-Za-z]\d{1,2}[-]?\d{2,4}(?![A-Za-z0-9])|""" +
            """\d{1,2}号楼[0-9A-Za-z_\-]*"""
    )
    private val venueChunkSplit = Regex("""[\s,，.。;；!！?？\n]|(?:请|届时|提前|举行|举办|召开|开展|进行|开始|提交|上交|交至|交到|送至|参加|参会|报名|签到|集合|前往|的|有|将|于|在)""")
    private val storedPlaceBoundary = Regex("""[,，.。;；!！?？\n]|(?:请|届时|提前|举行|举办|召开|开展)""")
    private val campusOnlySuffix = Regex("""校区$""")
    private val placeholderPlaces = setOf("未指定地点", "待定", "暂无", "无", "见通知", "见附件", "见图", "另行通知")

    private val boilerplateRegex = Regex(
        """请各位同学|各位同学|请同学们|同学们|请大家|各位|大家|所有人|全员|全体|同学|老师|辅导员|班长|学委|团支书|助教|负责人|""" +
            """注意一下|请注意|注意啦|注意|提醒一下|通知一下|温馨提示|重要通知|紧急通知|现通知|转发|关于|本次|相关|有关|如下|以下|上述|以上|一下|""" +
            """请务必|务必|必须|需要|要求|及时|按时|尽快|提前|准时|记得|不要|不得|请于|请在|请|""" +
            """填写|填好|填完|填报|提交|上交|交回|交到|交至|交给|发给|发至|发送到|发送|上传|报送|上报|递交|""" +
            """登记|报名|申报|参加|参会|参与|出席|前往|举行|举办|召开|开展|进行|开始|结束|完成|领取|查看|查收|核对|确认|留意|关注|扫码|扫描|点击|""" +
            """链接|地址|网址|二维码|邮箱|附件|群文件|文件|材料|表格|信息|内容|说明|补充|另外|还有|此外|详见|见图|见附件|""" +
            """地点|场地|教室|时间|日期|截止时间|截止日期|截止|截至|最晚|之前|以前|逾期|开会|会议|活动|作业|通知|公告|安排|任务|事情|事项|""" +
            """统一|汇总|收集|命名|格式|问题|咨询|联系|联系人|群里|本群|学院|学校|班级|本班|""" +
            """在|于|到|至|前|的|了|和|与|或|及|并|给|把|将"""
    )
    private val residualTimeWordRegex = Regex(
        """今天|今日|今晚|明天|明日|明早|明晚|后天|大后天|(?:本|下)?周[一二三四五六日]|""" +
            """凌晨|早上|上午|中午|下午|晚上|晚间|傍晚|月底|本周内|本周|下周"""
    )
    private val cjkRunRegex = Regex("""[\u4e00-\u9fa5]{2,}""")
    private val alnumRunRegex = Regex("""[a-z0-9]{2,}""")
    private val nonWordRegex = Regex("""[^\u4e00-\u9fa5a-z0-9]+""")

    private val actionPatterns: List<Pair<String, Regex>> = listOf(
        "SUBMIT" to Regex("""提交|上交|交回|交到|交至|交给|报送|上报|上传|发至|发给|发送|递交|寄送|汇总"""),
        "ATTEND" to Regex("""参加|参会|出席|举行|举办|召开|开展|开讲|开会|前往|到场|入场|聆听|观摩|上课|补课|讲座|报告会|宣讲|班会|培训|仪式|开幕"""),
        "REGISTER" to Regex("""报名|申报|登记|申请|参评|评选|立项|招募"""),
        "FILL" to Regex("""填写|填报|填完|填好|问卷|接龙|收集表|在线表格"""),
        "PAY" to Regex("""缴费|交费|付款|支付|缴纳"""),
        "EXAM" to Regex("""考试|测验|笔试|机考|补考|缓考|开考|答卷|测评"""),
        "DEFENSE" to Regex("""答辩|汇报|中期检查|开题|结题|评审|路演"""),
        "INTERVIEW" to Regex("""面试|复试|选拔|试讲"""),
        "COLLECT" to Regex("""领取|领回|发放|签领"""),
        "CHECK" to Regex("""核对|确认|查看|查收|公示|公布|查询"""),
        "CHECKIN" to Regex("""签到|打卡|集合|报到|点名"""),
        "PHYSICAL" to Regex("""体测|体质测试|体质健康测试|体检"""),
        "COURSE" to Regex("""选课|退课|补选|重修|免修""")
    )

    private data class TimeSlot(
        val date: LocalDate,
        val startMillis: Long,
        val endMillis: Long,
        val hasClock: Boolean,
        val hasExplicitRange: Boolean,
        val role: String
    )

    private data class Profile(
        val id: String,
        val groupKey: String,
        val createdAt: Long,
        val canonText: String,
        val bracketTopic: String,
        val topicTerms: Set<String>,
        val topicBigrams: Set<String>,
        val actions: Set<String>,
        val times: List<TimeSlot>,
        val nonTimeNumbers: List<String>,
        val codeTokens: Set<String>,
        val urls: Set<String>,
        val negations: Set<String>,
        val polarity: Int,
        val campuses: Set<String>,
        val venues: Set<String>,
        val onlinePlatforms: Set<String>,
        val hasOfflineCue: Boolean,
        val domainAnchors: Set<String>
    )

    fun find(c: Context, item: JSONObject): JSONObject? {
        val incoming = buildProfile(item, isCandidate = false) ?: return null
        val zone = ZoneId.systemDefault()

        var bestItem: JSONObject? = null
        var bestTier = Int.MAX_VALUE
        var bestScore = Int.MIN_VALUE
        var bestCreatedAt = Long.MAX_VALUE
        var bestId = ""

        Store.db(c).rawQuery(
            "SELECT data FROM items ORDER BY rowid DESC LIMIT ?",
            arrayOf(MAX_SCAN_ROWS.toString())
        ).use { cursor ->
            while (cursor.moveToNext()) {
                val candJson = decodeSafe(cursor.getString(0)) ?: continue
                val candId = candJson.optString("id")
                if (incoming.id.isNotEmpty() && candId == incoming.id) continue
                if (!candJson.optBoolean("inbox", false) || candJson.optBoolean("quiet")) continue
                if (candJson.optBoolean("archived", false) ||
                    candJson.optBoolean("done", false) ||
                    candJson.optBoolean("cancelled", false)
                ) continue
                if (candJson.optString("duplicateOf").isNotBlank() ||
                    candJson.optString("forwardOf").isNotBlank() ||
                    candJson.optString("dupOf").isNotBlank()
                ) continue

                val candGroup = normalizeGroup(candJson.optString("group"))
                if (candGroup.isEmpty() || candGroup.equals(incoming.groupKey, ignoreCase = true)) continue

                val candCreated = candidateTimestamp(candJson)
                if (candCreated <= 0L) continue
                val delta = incoming.createdAt - candCreated
                if (delta < 0L || delta > WINDOW_MS) continue

                val cand = buildProfile(candJson, isCandidate = true, zone = zone) ?: continue
                val match = scoreMatch(incoming, cand) ?: continue
                val (tier, score) = match

                val better = when {
                    bestItem == null -> true
                    tier != bestTier -> tier < bestTier
                    score > bestScore + 6 -> true
                    bestScore > score + 6 -> false
                    cand.createdAt != bestCreatedAt -> cand.createdAt < bestCreatedAt
                    else -> cand.id < bestId
                }
                if (better) {
                    bestItem = candJson
                    bestTier = tier
                    bestScore = score
                    bestCreatedAt = cand.createdAt
                    bestId = cand.id
                }
            }
        }
        return bestItem
    }

    private fun decodeSafe(text: String?): JSONObject? {
        if (text.isNullOrBlank()) return null
        return runCatching { JSONObject(text) }.getOrNull()
            ?.takeIf { it.optString("id").isNotBlank() }
    }

    private fun normalizeGroup(raw: String): String =
        raw.trim().replace(groupCountSuffix, "").trim().lowercase(Locale.ROOT)

    private fun incomingTimestamp(j: JSONObject): Long {
        val created = j.optLong("created", 0L)
        if (created > 0L) return created
        val updated = j.optLong("updated", 0L)
        if (updated > 0L) return updated
        return System.currentTimeMillis()
    }

    private fun candidateTimestamp(j: JSONObject): Long {
        val created = j.optLong("created", 0L)
        if (created > 0L) return created
        val updated = j.optLong("updated", 0L)
        return if (updated > 0L) updated else 0L
    }

    private fun buildProfile(
        j: JSONObject,
        isCandidate: Boolean,
        zone: ZoneId = ZoneId.systemDefault()
    ): Profile? {
        if (isCandidate) {
            if (!j.optBoolean("inbox", false)) return null
        } else {
            if (j.has("inbox") && !j.optBoolean("inbox", false)) return null
        }
        if (j.optBoolean("archived", false) ||
            j.optBoolean("done", false) ||
            j.optBoolean("cancelled", false) ||
            j.optBoolean("isChitchat", false) ||
            j.optString("category") == "闲聊" ||
            j.optString("category") == "变更通知" ||
            j.has("proposal") ||
            j.has("resolved")
        ) return null

        val groupKey = normalizeGroup(j.optString("group"))
        if (groupKey.isEmpty()) return null

        val rawOriginal = j.optString("raw").trim()
        if (rawOriginal.isEmpty() || rawOriginal.length > MAX_RAW_LEN) return null
        if (NoticeAttachmentFilter.isOnlyGroupFile(rawOriginal) ||
            NoticeAttachmentFilter.isOnlyOpenerOrMention(rawOriginal)
        ) return null

        val widthNorm = normalizeWidth(rawOriginal)
        if (NoticePlan.isChange(widthNorm) || extraChangeRegex.containsMatchIn(widthNorm)) return null

        val stripped = stripSuperficial(widthNorm)
        if (stripped.isEmpty()) return null
        if (attachmentOnlyPhrase.matches(stripped)) return null
        if (NoticeAttachmentFilter.isAside(stripped) ||
            NoticeAttachmentFilter.isOpenerOrMention(stripped) ||
            RuleBasedAnalyzer.detectChitchat(stripped)
        ) return null

        val createdAt = if (isCandidate) candidateTimestamp(j) else incomingTimestamp(j)
        if (createdAt <= 0L) return null
        val baseDate = Instant.ofEpochMilli(createdAt).atZone(zone).toLocalDate()

        val timeReady = normalizeChineseTimeAndOrdinals(stripped)
        val rawCandidates = RuleBasedAnalyzer.extractTimeCandidates(timeReady, baseDate, zone)

        val timeRanges = mutableListOf<IntRange>()
        val timeSlots = mutableListOf<TimeSlot>()
        for (tc in rawCandidates) {
            timeRanges.add(tc.startIndex until tc.endIndex)
            val date = Instant.ofEpochMilli(tc.startMillis).atZone(zone).toLocalDate()
            val explicitRange = tc.display.contains('–')
            val slot = TimeSlot(
                date = date,
                startMillis = tc.startMillis,
                endMillis = if (explicitRange) tc.endMillis else 0L,
                hasClock = tc.hasClock,
                hasExplicitRange = explicitRange,
                role = tc.role
            )
            if (timeSlots.none {
                    it.date == slot.date &&
                        it.hasClock == slot.hasClock &&
                        (!it.hasClock || abs(it.startMillis - slot.startMillis) < 60_000L)
                }
            ) {
                timeSlots.add(slot)
            }
        }
        if (timeSlots.isEmpty()) {
            val storedAt = j.optLong("at", 0L)
            val storedKind = j.optString("timeKind", "unknown")
            val storedTimed = j.optBoolean("timed", false)
            if (storedAt > 0L && storedKind != "unknown" && abs(storedAt - createdAt) > 1_000L) {
                val date = Instant.ofEpochMilli(storedAt).atZone(zone).toLocalDate()
                timeSlots.add(
                    TimeSlot(
                        date = date,
                        startMillis = storedAt,
                        endMillis = 0L,
                        hasClock = storedTimed,
                        hasExplicitRange = false,
                        role = if (storedKind == "deadline" || storedKind == "event") storedKind else "neutral"
                    )
                )
            }
        }
        timeSlots.sortWith(compareBy<TimeSlot>({ it.date }, { it.startMillis }, { it.hasClock }))

        val canonText = buildCanonicalText(timeReady, rawCandidates, zone)
        if (canonText.length < MIN_CORE_EXACT_LEN) return null

        val urls = urlRegex.findAll(timeReady)
            .map { it.value.trimEnd('.', ',', ';', ')', ']', '。', '，', '；', '）', '】').lowercase(Locale.ROOT) }
            .toSet()

        val textNoTime = maskRanges(timeReady, timeRanges)
        val textNoTimeNoUrl = urlRegex.replace(textNoTime, " ")

        val (campuses, venues, onlinePlatforms, hasOfflineCue) = extractLocations(
            textNoTimeNoUrl,
            normalizeWidth(j.optString("place").trim())
        )

        val specificResidue = textNoTimeNoUrl
            .replace(residualTimeWordRegex, " ")
            .replace(boilerplateRegex, " ")
            .lowercase(Locale.ROOT)
            .replace(nonWordRegex, "")
        if (specificResidue.length < MIN_SPECIFIC_RESIDUE_LEN) return null

        var topicSource = textNoTimeNoUrl
            .replace(residualTimeWordRegex, " ")
            .replace(campusRegex, " ")
            .replace(onlinePlatformRegex, " ")
        for (v in venues) {
            if (v.length >= 2) {
                topicSource = topicSource.replace(v, " ", ignoreCase = true)
            }
        }
        topicSource = topicSource
            .replace(venueNounRegex, " ")
            .replace(buildingRoomRegex, " ")
            .replace(boilerplateRegex, " ")

        val topicTerms = extractTopicTerms(topicSource)
        val topicCompact = topicSource.lowercase(Locale.ROOT).replace(nonWordRegex, "")
        val topicBigrams = charBigrams(topicCompact)

        val nonTimeNumbers = extractNonTimeNumbers(textNoTimeNoUrl)
        val codeTokens = extractCodeTokens(textNoTimeNoUrl)
        val negations = extractNegations(timeReady)
        val polarity = extractPolarity(timeReady)
        val actions = extractActions(timeReady)
        val bracketTopic = extractBracketTopic(stripped)
        val domainAnchors = TopicMatcher.domainAnchors(stripped)

        return Profile(
            id = j.optString("id"),
            groupKey = groupKey,
            createdAt = createdAt,
            canonText = canonText,
            bracketTopic = bracketTopic,
            topicTerms = topicTerms,
            topicBigrams = topicBigrams,
            actions = actions,
            times = timeSlots,
            nonTimeNumbers = nonTimeNumbers,
            codeTokens = codeTokens,
            urls = urls,
            negations = negations,
            polarity = polarity,
            campuses = campuses,
            venues = venues,
            onlinePlatforms = onlinePlatforms,
            hasOfflineCue = hasOfflineCue,
            domainAnchors = domainAnchors
        )
    }

    private fun scoreMatch(a: Profile, b: Profile): Pair<Int, Int>? {
        // 1. Time consistency guard
        if (!timesCompatible(a.times, b.times)) return null

        // 2. Numeric equality guard
        if (a.nonTimeNumbers != b.nonTimeNumbers) return null

        // 3. Alphanumeric / section code guard
        if (a.codeTokens != b.codeTokens) return null

        // 4. URL conflict guard
        if (a.urls.isNotEmpty() && b.urls.isNotEmpty() && a.urls.intersect(b.urls).isEmpty()) return null

        // 5. Negation & polarity guard
        if (a.negations != b.negations) return null
        if (a.polarity != 0 && b.polarity != 0 && a.polarity != b.polarity) return null

        // 6. Location conflict guard
        if (hasLocationConflict(a, b)) return null

        // 7. Bracket topic & domain anchor conflict guard
        if (a.bracketTopic.isNotEmpty() && b.bracketTopic.isNotEmpty()) {
            val aligned = a.bracketTopic == b.bracketTopic ||
                a.bracketTopic.contains(b.bracketTopic) ||
                b.bracketTopic.contains(a.bracketTopic) ||
                extractTopicTerms(a.bracketTopic).intersect(extractTopicTerms(b.bracketTopic)).isNotEmpty()
            if (!aligned) return null
        }
        if (a.domainAnchors.isNotEmpty() && b.domainAnchors.isNotEmpty() &&
            a.domainAnchors.intersect(b.domainAnchors).isEmpty()
        ) return null

        // Tier 1: Exact / superficial-wrapper canonical match
        if (a.canonText == b.canonText) {
            return 1 to 100
        }
        val shorter = if (a.canonText.length <= b.canonText.length) a.canonText else b.canonText
        val longer = if (a.canonText.length <= b.canonText.length) b.canonText else a.canonText
        if (shorter.length >= MIN_CORE_EXACT_LEN &&
            longer.contains(shorter) &&
            shorter.length.toDouble() / longer.length.toDouble() >= 0.78
        ) {
            return 1 to 96
        }

        // Tier 2: Strong near match with same topic + action + time
        if (a.canonText.length < MIN_CORE_NEAR_LEN || b.canonText.length < MIN_CORE_NEAR_LEN) return null

        val sharedActions = a.actions.intersect(b.actions)
        if (a.actions.isNotEmpty() && b.actions.isNotEmpty() && sharedActions.isEmpty()) return null
        if (a.topicTerms.isEmpty() || b.topicTerms.isEmpty()) return null

        val sharedTopic = a.topicTerms.intersect(b.topicTerms)
        if (sharedTopic.isEmpty()) return null
        val shared2 = sharedTopic.count { it.length == 2 || isAsciiToken(it) }
        val shared3 = sharedTopic.count { it.length >= 3 && !isAsciiToken(it) }
        if (shared2 < 2 && shared3 < 1) return null

        val topicDice = (2.0 * sharedTopic.size) / (a.topicTerms.size + b.topicTerms.size)
        val topicContain = sharedTopic.size.toDouble() / minOf(a.topicTerms.size, b.topicTerms.size)
        val bigramDice = dice(a.topicBigrams, b.topicBigrams)
        val sameVenue = hasExplicitLocationMatch(a, b)
        val hasTimedMatch = a.times.any { it.hasClock }

        val strongEnough = when {
            a.times.isNotEmpty() && sharedActions.isNotEmpty() -> when {
                hasTimedMatch && sameVenue ->
                    topicDice >= 0.45 || (topicContain >= 0.62 && shared2 >= 3)
                hasTimedMatch ->
                    topicDice >= 0.52 || (topicContain >= 0.68 && shared2 >= 3)
                else ->
                    topicDice >= 0.60 || (topicContain >= 0.74 && shared2 >= 3)
            }
            a.times.isNotEmpty() && a.actions.isEmpty() && b.actions.isEmpty() ->
                topicDice >= 0.78 && bigramDice >= 0.70 && shared2 >= 3
            a.times.isEmpty() && sharedActions.isNotEmpty() ->
                topicDice >= 0.75 && bigramDice >= 0.68 && shared2 >= 3
            else -> false
        }
        if (!strongEnough) return null

        val score = (
            60 +
                (topicDice * 26).toInt() +
                (if (sameVenue) 5 else 0) +
                (if (hasTimedMatch) 3 else 0)
            ).coerceIn(75, 94)
        return 2 to score
    }

    private fun timesCompatible(a: List<TimeSlot>, b: List<TimeSlot>): Boolean {
        if (a.isEmpty() && b.isEmpty()) return true
        if (a.size != b.size) return false
        for (i in a.indices) {
            val ta = a[i]
            val tb = b[i]
            if (ta.date != tb.date) return false
            if (ta.hasClock != tb.hasClock) return false
            if (ta.hasClock && abs(ta.startMillis - tb.startMillis) >= 60_000L) return false
            if (ta.hasExplicitRange && tb.hasExplicitRange && abs(ta.endMillis - tb.endMillis) >= 60_000L) {
                return false
            }
            if ((ta.role == "deadline" && tb.role == "event") ||
                (ta.role == "event" && tb.role == "deadline")
            ) return false
        }
        return true
    }

    private fun hasLocationConflict(a: Profile, b: Profile): Boolean {
        if (a.campuses.isNotEmpty() && b.campuses.isNotEmpty() &&
            a.campuses.intersect(b.campuses).isEmpty()
        ) return true

        val aOnline = a.onlinePlatforms.isNotEmpty()
        val bOnline = b.onlinePlatforms.isNotEmpty()
        if (aOnline && !bOnline && b.hasOfflineCue) return true
        if (bOnline && !aOnline && a.hasOfflineCue) return true

        val aSpecificOnline = a.onlinePlatforms.filter { it != "线上" }.toSet()
        val bSpecificOnline = b.onlinePlatforms.filter { it != "线上" }.toSet()
        if (aSpecificOnline.isNotEmpty() && bSpecificOnline.isNotEmpty() &&
            aSpecificOnline.intersect(bSpecificOnline).isEmpty()
        ) return true

        if (a.venues.isNotEmpty() && b.venues.isNotEmpty()) {
            val allAOk = a.venues.all { va -> b.venues.any { vb -> venuesCompatible(va, vb) } }
            val allBOk = b.venues.all { vb -> a.venues.any { va -> venuesCompatible(va, vb) } }
            if (!allAOk || !allBOk) return true
        }
        return false
    }

    private fun hasExplicitLocationMatch(a: Profile, b: Profile): Boolean {
        if (a.venues.isNotEmpty() && b.venues.isNotEmpty() &&
            a.venues.any { va -> b.venues.any { vb -> venuesCompatible(va, vb) } }
        ) return true
        val aOnline = a.onlinePlatforms.filter { it != "线上" }.toSet()
        val bOnline = b.onlinePlatforms.filter { it != "线上" }.toSet()
        return aOnline.isNotEmpty() && aOnline.intersect(bOnline).isNotEmpty()
    }

    private fun venuesCompatible(va: String, vb: String): Boolean {
        if (va == vb) return true
        if (va.contains(vb) || vb.contains(va)) return true
        val strippedA = va.replace(campusRegex, "")
        val strippedB = vb.replace(campusRegex, "")
        if (strippedA.length >= 2 && strippedB.length >= 2 &&
            (strippedA == strippedB || strippedA.contains(strippedB) || strippedB.contains(strippedA))
        ) return true
        return false
    }

    private fun normalizeWidth(s: String): String {
        val sb = StringBuilder(s.length)
        for (ch in s) {
            val mapped = when (ch) {
                '\u3000' -> ' '
                in '\uFF10'..'\uFF19' -> ('0'.code + (ch.code - 0xFF10)).toChar()
                in '\uFF21'..'\uFF3A' -> ('A'.code + (ch.code - 0xFF21)).toChar()
                in '\uFF41'..'\uFF5A' -> ('a'.code + (ch.code - 0xFF41)).toChar()
                else -> ch
            }
            sb.append(mapped)
        }
        return sb.toString()
    }

    private fun stripSuperficial(text: String): String {
        val keptLines = mutableListOf<String>()
        for (rawLine in text.lines()) {
            var line = rawLine.trim()
            if (line.isEmpty()) continue
            line = specialCareRegex.replace(line, "")
            line = mentionRegex.replace(line, " ").trim()
            if (line.isEmpty()) continue
            if (attachmentPlaceholderLine.matches(line)) continue
            if (NoticeAttachmentFilter.isGroupFile(line)) continue
            if (NoticeAttachmentFilter.isOpenerOrMention(line)) continue
            if (standaloneForwardLine.matches(line)) continue

            for (step in 0 until 3) {
                val prev = line
                line = line.replaceFirst(forwardBracketPrefix, "").trim()
                line = line.replaceFirst(forwardLabelPrefix, "").trim()
                if (line == prev) break
            }
            line = genericBracketTag.replace(line, " ").trim()
            line = line.replaceFirst(forwardFooterSuffix, "").trim()
            if (line.isEmpty() || attachmentPlaceholderLine.matches(line) ||
                NoticeAttachmentFilter.isOpenerOrMention(line) ||
                standaloneForwardLine.matches(line)
            ) continue
            keptLines.add(line)
        }
        var joined = keptLines.joinToString("\n").trim()
        joined = joined.replace(forwardFooterSuffix, "").trim()
        return joined
    }

    private fun normalizeChineseTimeAndOrdinals(text: String): String {
        var out = text
            .replace("今日", "今天")
            .replace("明日", "明天")
        out = weekdaySynRegex.replace(out) { m ->
            val d = m.groupValues[1]
            "周" + if (d == "天") "日" else d
        }
        out = out.replace("周天", "周日")
        out = parenWeekdayAfterDate.replace(out, "$1 ")
        out = shortEveningClock.replace(out, "晚上")
        out = shortMorningClock.replace(out, "早上")
        out = cnClockRegex.replace(out) { m ->
            val h = parseCnNumber(m.groupValues[1])
            val tail = m.groupValues[2]
            if (h == null) {
                m.value
            } else {
                val normTail = when {
                    tail.isEmpty() || tail == "整" -> ""
                    tail == "半" -> "半"
                    else -> {
                        val minStr = tail.removeSuffix("分")
                        val min = parseCnNumber(minStr)
                        if (min != null) "${min}分" else tail
                    }
                }
                "${h}点$normTail"
            }
        }
        out = exactClockZero.replace(out, "$1点")
        out = cnOrdinalRegex.replace(out) { m ->
            parseCnNumber(m.groupValues[1])?.let { "第$it" } ?: m.value
        }
        out = cnTeachingBuildingRegex.replace(out) { m ->
            parseCnNumber(m.groupValues[1])?.let { "教$it" } ?: m.value
        }
        out = teachingRoomCompactRegex.replace(out, "教$1-$2")
        out = cnStructCounterRegex.replace(out) { m ->
            val n = parseCnNumber(m.groupValues[1])
            if (n != null) "$n${m.groupValues[2]}" else m.value
        }
        return out
    }

    private fun parseCnNumber(s: String): Int? {
        if (s.isEmpty()) return null
        fun digit(c: Char): Int? = when (c) {
            '零', '〇' -> 0
            '一' -> 1
            '二', '两' -> 2
            '三' -> 3
            '四' -> 4
            '五' -> 5
            '六' -> 6
            '七' -> 7
            '八' -> 8
            '九' -> 9
            else -> null
        }
        if (s.length == 1) {
            return if (s[0] == '十') 10 else digit(s[0])
        }
        val tenIdx = s.indexOf('十')
        if (tenIdx >= 0) {
            val tens = if (tenIdx == 0) 1 else (digit(s[0]) ?: return null)
            val ones = if (tenIdx == s.lastIndex) 0 else (digit(s[s.lastIndex]) ?: return null)
            return tens * 10 + ones
        }
        return null
    }

    private fun buildCanonicalText(
        normalized: String,
        candidates: List<RuleBasedAnalyzer.TimeCandidate>,
        zone: ZoneId
    ): String {
        val sorted = candidates.sortedBy { it.startIndex }
        val sb = StringBuilder(normalized.length + 16)
        var cursor = 0
        for (tc in sorted) {
            if (tc.startIndex < cursor || tc.startIndex > normalized.length) continue
            sb.append(normalized, cursor, tc.startIndex)
            val zdt = Instant.ofEpochMilli(tc.startMillis).atZone(zone)
            sb.append(
                if (tc.hasClock) {
                    String.format(
                        Locale.ROOT,
                        "%04d%02d%02d%02d%02d",
                        zdt.year, zdt.monthValue, zdt.dayOfMonth, zdt.hour, zdt.minute
                    )
                } else {
                    String.format(Locale.ROOT, "%04d%02d%02d", zdt.year, zdt.monthValue, zdt.dayOfMonth)
                }
            )
            cursor = tc.endIndex.coerceAtMost(normalized.length)
        }
        if (cursor < normalized.length) sb.append(normalized, cursor, normalized.length)
        return sb.toString().lowercase(Locale.ROOT).replace(nonWordRegex, "")
    }

    private fun maskRanges(text: String, ranges: List<IntRange>): String {
        if (ranges.isEmpty()) return text
        val chars = text.toCharArray()
        for (r in ranges) {
            val start = r.first.coerceAtLeast(0)
            val end = r.last.coerceAtMost(chars.lastIndex)
            for (i in start..end) chars[i] = ' '
        }
        return String(chars)
    }

    private data class LocationInfo(
        val campuses: Set<String>,
        val venues: Set<String>,
        val onlinePlatforms: Set<String>,
        val hasOfflineCue: Boolean
    )

    private fun extractLocations(textNoTimeNoUrl: String, storedPlace: String): LocationInfo {
        val combined = buildString {
            append(textNoTimeNoUrl)
            if (storedPlace.isNotEmpty() && storedPlace !in placeholderPlaces) {
                append('\n')
                append(normalizeChineseTimeAndOrdinals(storedPlace))
            }
        }
        val campuses = campusRegex.findAll(combined).map { it.value }.toSet()
        val onlinePlatforms = onlinePlatformRegex.findAll(combined)
            .map { normalizeOnlinePlatform(it.value) }
            .toSet()

        val venues = LinkedHashSet<String>()
        fun addVenue(raw: String) {
            val cleaned = raw
                .trim()
                .lowercase(Locale.ROOT)
                .replace(Regex("""[\s\-—–·（）()]+"""), "")
            if (cleaned.length < 2 || cleaned in placeholderPlaces) return
            val withoutCampus = cleaned.replace(campusRegex, "").replace(campusOnlySuffix, "")
            if (withoutCampus.length < 2) return
            if (onlinePlatformRegex.containsMatchIn(cleaned) &&
                !venueNounRegex.containsMatchIn(cleaned) &&
                !buildingRoomRegex.containsMatchIn(cleaned)
            ) return
            venues.add(cleaned)
        }

        if (storedPlace.isNotEmpty() && storedPlace !in placeholderPlaces) {
            val normPlace = normalizeChineseTimeAndOrdinals(storedPlace)
            if (!onlinePlatformRegex.containsMatchIn(normPlace)) {
                addVenue(normPlace.split(storedPlaceBoundary).firstOrNull().orEmpty())
            }
        }
        for (m in labeledPlaceRegex.findAll(textNoTimeNoUrl)) {
            addVenue(m.groupValues[1].split(storedPlaceBoundary).firstOrNull().orEmpty())
        }
        for (chunk in textNoTimeNoUrl.split(venueChunkSplit)) {
            val trimmed = chunk.trim()
            if (trimmed.length < 2) continue
            for (m in venueNounRegex.findAll(trimmed)) {
                addVenue(m.value)
            }
            for (m in buildingRoomRegex.findAll(trimmed)) {
                addVenue(m.value)
            }
        }

        val hasOffline = offlineCueRegex.containsMatchIn(combined) || venues.isNotEmpty()
        return LocationInfo(campuses, venues, onlinePlatforms, hasOffline)
    }

    private fun normalizeOnlinePlatform(raw: String): String {
        val low = raw.lowercase(Locale.ROOT)
        return when {
            low.contains("飞书") -> "飞书"
            low.contains("直播") -> "直播"
            else -> low
        }
    }

    private fun extractNonTimeNumbers(textNoTimeNoUrl: String): List<String> {
        val out = mutableListOf<String>()
        val usedRanges = mutableListOf<IntRange>()
        for (m in meetingIdGroupRegex.findAll(textNoTimeNoUrl)) {
            val compact = m.value.replace(Regex("""[- ]"""), "")
            if (compact.length >= 9) {
                out.add(normalizeNumericString(compact))
                usedRanges.add(m.range)
            }
        }
        val afterMeeting = maskRanges(textNoTimeNoUrl, usedRanges)
        val codeRanges = mutableListOf<IntRange>()
        for (m in alphaNumCodeRegex.findAll(afterMeeting)) {
            for (d in Regex("""\d+""").findAll(m.value)) {
                out.add(normalizeNumericString(d.value))
            }
            codeRanges.add(m.range)
        }
        val remaining = maskRanges(afterMeeting, codeRanges)
        for (m in numberTokenRegex.findAll(remaining)) {
            out.add(normalizeNumericString(m.value))
        }
        out.sort()
        return out
    }

    private fun normalizeNumericString(num: String): String {
        val parts = num.split('.')
        val intPart = parts[0].trimStart('0').ifEmpty { "0" }
        if (parts.size == 1) return intPart
        val fracPart = parts[1].trimEnd('0')
        return if (fracPart.isEmpty()) intPart else "$intPart.$fracPart"
    }

    private fun extractCodeTokens(textNoTimeNoUrl: String): Set<String> {
        val out = LinkedHashSet<String>()
        for (m in alphaNumCodeRegex.findAll(textNoTimeNoUrl)) {
            val token = m.value.lowercase(Locale.ROOT).replace("-", "")
            out.add(token)
        }
        for (m in sectionLabelRegex.findAll(textNoTimeNoUrl)) {
            out.add("${m.groupValues[1].lowercase(Locale.ROOT)}${m.groupValues[2]}")
        }
        return out
    }

    private fun extractNegations(text: String): Set<String> {
        val masked = harmlessNegationMask.replace(text, " ")
        return substantiveNegationRegex.findAll(masked).map { it.value }.toSet()
    }

    private fun extractPolarity(text: String): Int {
        val opt = optionalPolarityRegex.containsMatchIn(text)
        val mand = mandatoryPolarityRegex.containsMatchIn(text)
        return when {
            opt && !mand -> -1
            mand && !opt -> 1
            else -> 0
        }
    }

    private fun extractActions(text: String): Set<String> {
        val out = LinkedHashSet<String>()
        for ((name, regex) in actionPatterns) {
            if (regex.containsMatchIn(text)) out.add(name)
        }
        return out
    }

    private fun extractBracketTopic(text: String): String {
        for (line in text.lines()) {
            val m = leadingBracketTopic.find(line.trim()) ?: continue
            val label = (m.groupValues[1].ifEmpty { m.groupValues[2] }).trim()
            if (label.length >= 2 && label !in genericBracketSet) return label
        }
        return ""
    }

    private fun extractTopicTerms(cleaned: String): Set<String> {
        val terms = LinkedHashSet<String>()
        for (m in cjkRunRegex.findAll(cleaned)) {
            val run = m.value
            if (run.length in 2..8) terms.add(run)
            for (i in 0..run.length - 2) {
                terms.add(run.substring(i, i + 2))
            }
            if (run.length >= 3) {
                for (i in 0..run.length - 3) {
                    terms.add(run.substring(i, i + 3))
                }
            }
        }
        for (m in alnumRunRegex.findAll(cleaned.lowercase(Locale.ROOT))) {
            val token = m.value
            if (token.any { it.isLetter() } || token.length >= 3) {
                terms.add(token)
            }
        }
        return terms
    }

    private fun charBigrams(compact: String): Set<String> {
        if (compact.length < 2) return emptySet()
        val out = LinkedHashSet<String>(compact.length)
        for (i in 0..compact.length - 2) {
            out.add(compact.substring(i, i + 2))
        }
        return out
    }

    private fun dice(a: Set<String>, b: Set<String>): Double {
        if (a.isEmpty() || b.isEmpty()) return 0.0
        val inter = a.intersect(b).size
        return (2.0 * inter) / (a.size + b.size)
    }

    private fun isAsciiToken(s: String): Boolean =
        s.isNotEmpty() && s.all { it in 'a'..'z' || it in '0'..'9' }
}
