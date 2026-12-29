package com.campus.noticetodo.service

import kotlin.math.abs

data class ImageMetrics(
    val width: Int,
    val height: Int,
    val cornersTransparent: Boolean = false,
    val sameAsLargeIcon: Boolean = false
)

enum class DelayedMergeMode {
    NONE,
    APPEND_TO_EXISTING,
    HYDRATE_IMAGE_PLACEHOLDER,
    HYDRATE_GROUP_FILE,
    HYDRATE_OPENER
}

object NoticeAttachmentFilter {
    const val MAX_IMAGES_PER_ITEM = 9
    const val DELAYED_MERGE_WINDOW_MS = 60_000L
    const val CONTINUATION_MERGE_WINDOW_MS = 3 * 60_000L
    const val TOPIC_MERGE_WINDOW_MS = 24 * 60 * 60_000L
    const val MIN_IMAGE_EDGE_PX = 120
    const val MAX_SQUARE_AVATAR_PX = 256

    private val countOnly = Regex("""^\[?\d+条新消息\]?$""")
    private val ignoredPlaceholder = Regex("""^\[(?:动画表情|表情|语音|视频|文件|位置|红包|转账)\]$""")
    private val newTopicPrefix = Regex("""^(?:【|\[(?:通知|公告|重要|紧急|讲座|活动|考试|转发)\]|各位同学|请各位|关于|通知[：:]|重要通知|紧急通知|温馨提示|现通知|转发[：:])""")

    /**
     * 过滤群头像、联系人头像、圆形裁剪头像及过小表情/图标。
     */
    fun isLikelyAvatar(metrics: ImageMetrics): Boolean {
        if (metrics.width <= 0 || metrics.height <= 0) return true
        if (metrics.sameAsLargeIcon) return true
        if (metrics.width < MIN_IMAGE_EDGE_PX || metrics.height < MIN_IMAGE_EDGE_PX) return true
        val nearSquare = abs(metrics.width - metrics.height) <= 4
        if (nearSquare && metrics.width <= MAX_SQUARE_AVATAR_PX) return true
        if (nearSquare && metrics.cornersTransparent) return true
        return false
    }

    fun isAcceptableImage(metrics: ImageMetrics): Boolean = !isLikelyAvatar(metrics)

    fun shouldAcceptNotification(body: String, hasImage: Boolean): Boolean {
        val trimmed = body.trim()
        if (countOnly.matches(trimmed)) return false
        if (trimmed.isEmpty()) return hasImage
        if (trimmed == "[图片]") return hasImage
        if (ignoredPlaceholder.matches(trimmed)) return false
        return true
    }

    val change = Regex(
        """延期(?:至|到|举行)?|延至|延后(?:至|到)?|顺延(?:至|到)?|推延(?:至|到)?|延迟(?:至|到)?|延长(?:至|到)?|""" +
            """推迟(?:到|至|举行)?|提前(?:至|到(?!场|达|校|位)|举行)|改期(?:至|到|为)?|改到|改至|改在|挪到|挪至|调至|调到|换到|换至|移至|移到|""" +
            """调整(?:至|为)|改为|改成|变更为|""" +
            """(?:截止时间|截止日期|时间|日期|地点|场地|教室|材料要求)(?:变更|调整|更新)(?!为|至|到)|""" +
            """取消(?:本次|原定|活动|讲座|考试|会议|答辩|安排|通知|报名|提交|实践|作业|班会|课程|比赛|宣讲)|""" +
            """(?:本次|原定|活动|讲座|考试|会议|答辩|安排|报名|提交|实践|作业|班会|课程|比赛|宣讲|通知)(?:已|临时|现|正式|因故)?取消|""" +
            """(?:已|临时|因故|正式)取消|不再(?:举行|开展|举办|召开)|""" +
            """(?:活动|讲座|考试|会议|答辩|安排|通知|实践|报名|提交)作废|暂(?:停|缓)(?:举办|举行|开展|召开)"""
    )
    private val cancelCue = Regex("""取消|不再(?:举行|开展|举办|召开)|作废|暂(?:停|缓)(?:举办|举行|开展|召开)""")
    fun isCancelCue(text: String) = cancelCue.containsMatchIn(text)

    private val bareFileLabels = setOf("[群文件]", "【群文件】")
    private val groupFileRegex = Regex("""^(?:\[群文件\]|【群文件】)(?:\s*\S.*)?$|^(?:\[文件\]|【文件】)\s+\S.*$""")
    private val filePrefixRegex = Regex("""^(?:\[群文件\]|【群文件】|\[文件\]|【文件】)\s*""")
    private val fileExtRegex = Regex("""\.(?:xlsx?|docx?|pptx?|pdf|zip|rar|7z|csv|txt|png|jpe?g|webp|wps|et|dps)$""", RegexOption.IGNORE_CASE)
    fun isBareGroupFile(text: String) = text.trim() in bareFileLabels
    fun isGroupFile(text: String) = groupFileRegex.matches(text.trim())
    fun extractFileStem(text: String): String {
        val trimmed = text.trim()
        if (!isGroupFile(trimmed)) return ""
        return trimmed.replaceFirst(filePrefixRegex, "").trim().replace(fileExtRegex, "").trim()
    }

    private val aside = Regex("""^(?:收到|好的|谢谢|感谢|明白|OK|好|辛苦了|老师辛苦了|谢谢老师|收到老师|好的老师|已填|已交|已提交|已报名|嗯|嗯嗯|\+1|1)[！!。~～]*$""", RegexOption.IGNORE_CASE)
    private val mentionOnly = Regex("""^(?:\[?@(?:全体成员|所有人|全体同学|全体)\]?[\s！!。,.，~～]*)+$""")
    private val leadIn = Regex(
        """^(?:@全体成员\s*|@所有人\s*)?(?:(?:请)?(?:各位|所有)?(?:同学们?|大家)?(?:都)?(?:注意一下|请注意|注意啦|注意|看下|看一下|查收一下|留意一下|听一下)|""" +
            """(?:同学们?|大家|各位)(?:注意一下|请注意|注意啦|注意|看下|看一下|好)|""" +
            """(?:通知一下|说个事|说一下|发个通知|提醒一下|麻烦大家看下|请大家看下|转个通知|转发一下|转一条通知|有件事通知一下|发一个通知))[！!。,.，:：~～]*$"""
    )
    private val supplement = Regex("""^(?:【(?:补充|更正|附件|补充说明)】|更正|补充|另外|还有|此外|顺便|附上|另附|报名地址|提交地址|报名链接|材料链接|相关链接|问卷链接|表格链接|详见|地址[:：]|地点[:：]|时间[:：]|表格[:：]|名单见|请查收|请见附件|见附件|见群文件|见下图|见图|如上图|如下图|截止时间[:：]|截止[:：]|地点改为|时间改为|https?://)""")
    private val topic = Regex("""^【([^】]{2,28})】""")
    private val continuationStripTime = Regex(
        """\d{4}年|\d{1,2}月\d{1,2}[日号]?|\d{1,2}[./-]\d{1,2}|\d{1,2}[:：]\d{2}|""" +
            """[一二三四五六七八九十两\d]{1,2}点(?:半|\d{1,2}分?)?|""" +
            """今天|今日|今晚|明天|明日|明早|明晚|后天|大后天|(?:本|下)?(?:周|星期|礼拜)[一二三四五六日天]|""" +
            """凌晨|早上|上午|中午|下午|晚上|晚间|傍晚|月底|本周内"""
    )
    private val continuationCue = Regex(
        """交给|上交|交回|交到|交至|发给|发至|发送到|传给|提交|报送|上传|截止|截至|最晚|逾期|""" +
            """地点|教室|场地|地址|在.{1,16}(?:教室|报告厅|礼堂|会议室|机房|实验室|楼|学工办|腾讯会议)|""" +
            """命名|格式|纸质版|电子版|签字|盖章|带好|携带|学生证|身份证|准考证|准时|不要迟到|签到|""" +
            """二维码|扫码|链接|邮箱|群接龙|联系人|有问题联系|找(?:班长|学委|团支书|辅导员|老师)|""" +
            """(?:之前|前)(?:交|提交|上交|发|填|完成|报送|上传|汇总)|https?://"""
    )
    private val continuationStopWords = Regex(
        """请大家|请各位|各位同学|同学们|大家|各位|请务必|务必|请于|请在|请|记得|不要|别忘|一定|需要|要求|必须|按时|及时|准时|尽快|最晚|之前|以前|前|截止|截至|逾期不候|逾期|过期不候|""" +
            """交给|上交|交回|交到|交至|交|发给|发至|发送到|发到|发|传给|提交|报送|上报|上传|填写|填好|填完|完成|汇总|收集|统一|""" +
            """班长|学委|团支书|辅导员|老师|助教|负责人|处|邮箱|群里|本群|私聊|微信|QQ|""" +
            """地点|场地|教室|地址|时间|日期|在|于|到|至|为|是|的|了|吧|呢|哈|哦|啊|呀|给|把|将|并|和|与|或|及|再|还|也|都|一起|""" +
            """命名|格式|文件|表格|附件|材料|电子版|纸质版|打印|签字|盖章|备注|学号|姓名|班级|专业|""" +
            """带好|带上|携带|学生证|一卡通|身份证|准考证|笔|电脑|迟到|签到|扫码|扫描|上面|下面|这个|那个|二维码|链接|群接龙|""" +
            """有问题|有疑问|疑问|咨询|联系|联系人|电话|手机|号码|编号|腾讯会议|会议号|密码|雨课堂|""" +
            """[\s,，.。;；:：!！?？()（）\[\]【】\-—–~～/\\+·、"'“”‘’0-9A-Za-z]+"""
    )
    private val distinctDomainNoun = Regex(
        """期末|期中|补考|缓考|考试|测验|讲座|报告会|论坛|班会|答辩|面试|宣讲|竞赛|比赛|奖学金|助学金|评优|体测|体检|选课|调课|补课|实验课|实验报告|高数|高等数学|大物|线代|英语|四六级|作业|论文|毕设|实习|志愿|招募|社会实践|报到|缴费|评选|立项"""
    )

    fun isAside(text: String) = aside.matches(text.trim())
    fun isMentionOnly(text: String) = mentionOnly.matches(text.trim())
    fun isLeadIn(text: String): Boolean {
        val t = text.trim()
        return t.length in 2..24 && leadIn.matches(t)
    }
    fun isOpenerOrMention(text: String) = isLeadIn(text) || isMentionOnly(text)
    fun isOnlyOpenerOrMention(raw: String): Boolean {
        val lines = raw.lines().map { it.trim() }.filter { it.isNotEmpty() }
        return lines.isNotEmpty() && lines.all { isOpenerOrMention(it) }
    }
    fun isOnlyGroupFile(raw: String): Boolean {
        val lines = raw.lines().map { it.trim() }.filter { it.isNotEmpty() }
        return lines.isNotEmpty() && lines.all { isGroupFile(it) }
    }
    fun isFollowUp(text: String) = supplement.containsMatchIn(text.trim())
    fun refersToTopic(previous: String, incoming: String): Boolean {
        val label = previous.lines().firstNotNullOfOrNull { topic.find(it.trim())?.groupValues?.get(1) } ?: return false
        val trimmed = incoming.trim()
        if (!trimmed.contains(label)) return false
        val rest = trimmed.replaceFirst(label, "").trimStart('：', ':', ' ', '，', ',')
        return isFollowUp(rest) || isEllipticalContinuation(rest)
    }

    fun isEllipticalContinuation(text: String): Boolean {
        val t = text.trim()
        if (t.isEmpty() || t.length > 90) return false
        if (isAside(t) || isNewTopicText(t) || isLeadIn(t) || change.containsMatchIn(t)) return false
        if (isFollowUp(t) || isMentionOnly(t)) return true
        if (!continuationCue.containsMatchIn(t) && !continuationStripTime.containsMatchIn(t)) return false
        if (distinctDomainNoun.containsMatchIn(t)) return false
        val residual = t
            .replace(Regex("""https?://\S+"""), "")
            .replace(continuationStripTime, "")
            .replace(continuationStopWords, "")
        val maxResidual = if (Regex("""地点|场地|教室|地址|在.{1,14}(?:楼|厅|室|堂|房|馆|场)|邮箱|联系""").containsMatchIn(t)) 10 else 4
        return residual.length <= maxResidual
    }

    fun isClearlyDistinctBurstTopic(previousRaw: String, incomingBody: String): Boolean {
        val incoming = incomingBody.trim()
        if (incoming.length < 10) return false
        if (isAside(incoming) || isMentionOnly(incoming) || isGroupFile(incoming) ||
            incoming == "[图片]" || isFollowUp(incoming) || isEllipticalContinuation(incoming)
        ) return false
        val prevDomains = distinctDomainNoun.findAll(previousRaw).map { it.value }.toSet()
        val inDomains = distinctDomainNoun.findAll(incoming).map { it.value }.toSet()
        if (prevDomains.isEmpty() || inDomains.isEmpty()) return false
        if (prevDomains.intersect(inDomains).isNotEmpty()) return false
        val hasStandaloneSignal = continuationStripTime.containsMatchIn(incoming) ||
            Regex("""地点|教室|报告厅|礼堂|会议室|教[一二三四五六七八九十0-9]|参加|召开|举行|提交|截止|报名""").containsMatchIn(incoming)
        return hasStandaloneSignal
    }

    fun isNewTopicText(text: String): Boolean {
        val trimmed = text.trim()
        if (trimmed.isEmpty() || trimmed == "[图片]" || isOpenerOrMention(trimmed) || isGroupFile(trimmed)) return false
        return !isFollowUp(trimmed) && newTopicPrefix.containsMatchIn(trimmed)
    }

    fun canDelayedMerge(
        existingGroup: String,
        existingSender: String,
        existingUpdatedAt: Long,
        existingRaw: String,
        existingImageCount: Int,
        incomingGroup: String,
        incomingSender: String,
        incomingTimestamp: Long,
        incomingTextCount: Int,
        incomingImageCount: Int,
        incomingSupplementary: Boolean,
        windowMs: Long = DELAYED_MERGE_WINDOW_MS
    ): DelayedMergeMode = canDelayedMerge(
        existingGroup = existingGroup,
        existingSender = existingSender,
        existingUpdatedAt = existingUpdatedAt,
        existingRaw = existingRaw,
        existingImageCount = existingImageCount,
        incomingGroup = incomingGroup,
        incomingSender = incomingSender,
        incomingTimestamp = incomingTimestamp,
        incomingTextCount = incomingTextCount,
        incomingImageCount = incomingImageCount,
        incomingSupplementary = incomingSupplementary,
        incomingRaw = "",
        windowMs = windowMs
    )

    fun canDelayedMerge(
        existingGroup: String,
        existingSender: String,
        existingUpdatedAt: Long,
        existingRaw: String,
        existingImageCount: Int,
        incomingGroup: String,
        incomingSender: String,
        incomingTimestamp: Long,
        incomingTextCount: Int,
        incomingImageCount: Int,
        incomingSupplementary: Boolean,
        incomingRaw: String,
        windowMs: Long = DELAYED_MERGE_WINDOW_MS
    ): DelayedMergeMode {
        if (existingGroup.isBlank() || !existingGroup.equals(incomingGroup, ignoreCase = true)) {
            return DelayedMergeMode.NONE
        }
        val delta = incomingTimestamp - existingUpdatedAt
        if (delta < 0L || delta > windowMs) return DelayedMergeMode.NONE
        val compatibleSender = existingSender.isBlank() ||
            incomingSender.isBlank() ||
            existingSender == incomingSender
        if (!compatibleSender) return DelayedMergeMode.NONE

        if (isAside(existingRaw) || isAside(incomingRaw)) return DelayedMergeMode.NONE
        if (existingSender.isBlank() != incomingSender.isBlank() && incomingRaw.isNotBlank())
            return DelayedMergeMode.NONE
        if (isOnlyOpenerOrMention(existingRaw) && incomingRaw.isNotBlank() &&
            !isLeadIn(incomingRaw) && !isMentionOnly(incomingRaw)
        ) {
            if (existingSender.isBlank() || incomingSender != existingSender) return DelayedMergeMode.NONE
            return DelayedMergeMode.HYDRATE_OPENER
        }
        if (isLeadIn(incomingRaw)) return DelayedMergeMode.NONE
        if (isMentionOnly(incomingRaw)) {
            if (existingSender.isBlank() || incomingSender != existingSender) return DelayedMergeMode.NONE
            return DelayedMergeMode.APPEND_TO_EXISTING
        }
        // A group file is a text placeholder. Require positive sender identity in both directions.
        if (isOnlyGroupFile(existingRaw) || isGroupFile(incomingRaw)) {
            if (existingSender.isBlank() || incomingSender != existingSender) return DelayedMergeMode.NONE
            if (isOnlyGroupFile(existingRaw) && incomingRaw.isNotBlank() && !isGroupFile(incomingRaw))
                return DelayedMergeMode.HYDRATE_GROUP_FILE
            if (isGroupFile(incomingRaw)) return DelayedMergeMode.APPEND_TO_EXISTING
        }
        if (existingRaw.trim() == "[图片]" && existingImageCount > 0 && incomingTextCount > 0) {
            return DelayedMergeMode.HYDRATE_IMAGE_PLACEHOLDER
        }
        // 新主题通知不与已有正文错误合并
        if (incomingRaw.isNotBlank() && existingRaw.trim() != "[图片]" && isNewTopicText(incomingRaw) && !incomingSupplementary) {
            return DelayedMergeMode.NONE
        }
        if (existingSender.isNotBlank() && (isFollowUp(incomingRaw) || refersToTopic(existingRaw, incomingRaw) || isEllipticalContinuation(incomingRaw)))
            return DelayedMergeMode.APPEND_TO_EXISTING
        if ((incomingTextCount == 0 && incomingImageCount > 0) ||
            (incomingSupplementary && (incomingImageCount > 0 || incomingTextCount > 0))
        ) {
            return DelayedMergeMode.APPEND_TO_EXISTING
        }
        return DelayedMergeMode.NONE
    }
}
