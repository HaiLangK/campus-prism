package com.campus.noticetodo.service

import java.util.Locale

data class TopicCandidate(
    val id: String,
    val group: String,
    val sender: String,
    val name: String,
    val raw: String,
    val updatedAt: Long,
    val imageCount: Int,
    val timelineCount: Int,
    val active: Boolean,
    val done: Boolean,
    val cancelled: Boolean,
    val archived: Boolean,
    val linked: Boolean,
    val manuallyArranged: Boolean,
    val resolved: Boolean,
    val isChangeNotice: Boolean
)

data class TopicIncoming(
    val group: String,
    val sender: String,
    val raw: String,
    val firstTimestamp: Long,
    val lastTimestamp: Long,
    val textCount: Int,
    val imageCount: Int,
    val supplementary: Boolean,
    val isChangeNotice: Boolean = false
)

data class TopicMatch(
    val candidateId: String,
    val mode: DelayedMergeMode,
    val confidence: Int,
    val highConfidenceTopicMatch: Boolean
)

/**
 * Pure JVM deterministic topic & thread matcher for campus group notices.
 * Associates same group + sender messages across time and interleaved topics
 * without merging unrelated topics, senders, or groups.
 */
object TopicMatcher {
    private val bracketRegex = Regex("""^(?:【([^】]{2,28})】|\[([^\]]{2,28})\])""")
    private val genericBrackets = setOf(
        "通知", "公告", "重要", "紧急", "重要通知", "紧急通知", "转发", "补充", "更正",
        "附件", "补充说明", "群文件", "文件", "图片", "特别关心", "变更", "变更通知",
        "提醒", "温馨提示", "学院通知", "空通知", "图片通知"
    )
    private val urlRegex = Regex("""https?://\S+""")
    private val mentionToken = Regex("""@[\u4e00-\u9fa5A-Za-z0-9_\-]{1,20}""")
    private val tagWrapper = Regex("""\[(?:群文件|文件|图片|特别关心)\]|【(?:群文件|文件|图片|特别关心|补充|更正|附件|补充说明|通知|公告|重要通知|紧急通知|变更|学院通知)】""")
    private val extRegex = Regex("""\.(?:xlsx?|docx?|pptx?|pdf|zip|rar|7z|csv|txt|png|jpe?g|webp|wps|et|dps)\b""", RegexOption.IGNORE_CASE)
    private val timeRegex = Regex(
        """\d{4}年|\d{1,2}月\d{1,2}[日号]?|\d{1,2}[./-]\d{1,2}|\d{1,2}[:：]\d{2}|""" +
            """[一二三四五六七八九十两\d]{1,2}点(?:半|\d{1,2}分?)?|""" +
            """今天|今日|今晚|明天|明日|明早|明晚|后天|大后天|(?:本|下)?(?:周|星期|礼拜)[一二三四五六日天]|""" +
            """凌晨|早上|上午|中午|下午|晚上|晚间|傍晚"""
    )
    private val boilerplateRegex = Regex(
        """请各位同学|各位同学|请同学们|同学们|请大家|各位|大家|所有人|全员|注意一下|请注意|注意|提醒一下|通知一下|温馨提示|重要通知|紧急通知|现通知|转发|关于|本次|原定|相关|有关|如下|以下|上述|以上|一下|""" +
            """请务必|务必|必须|需要|要求|及时|按时|尽快|提前|准时|记得|不要|不得|填写|填好|填完|提交|上交|交回|交给|发给|发至|发送到|发送|上传|报送|上报|登记|参加|参与|前往|举行|举办|召开|开展|开始|结束|完成|领取|查看|查收|核对|确认|留意|关注|扫码|扫描|点击|""" +
            """链接|地址|网址|二维码|邮箱|附件|群文件|文件|材料|信息|内容|补充说明|说明|补充|更正|另外|还有|此外|详见|见图|见附件|地点|场地|教室|时间|日期|截止时间|截止日期|截止|截至|最晚|之前|以前|逾期|""" +
            """延期至|延期到|延至|延后至|延后到|顺延至|顺延到|推迟到|推迟至|提前至|提前到|改期至|改期到|改到|改至|改为|变更为|调整至|调整为|取消|不再|""" +
            """班长|学委|团支书|辅导员|老师|助教|同学|负责|联系人|联系|统一|汇总|收集|电子版|纸质版|签字|盖章|命名|格式|问题|咨询|群里|本群|学院|通知|公告|安排|请|在|于|到|至|前|的|了|和|与|或|及|并|给|把|将"""
    )
    private val cjkRunRegex = Regex("""[\u4e00-\u9fa5]{2,}""")
    private val alnumRunRegex = Regex("""[A-Za-z0-9]{2,}""")
    private val domainAnchorRegex = Regex(
        """期末|期中|补考|缓考|考试|测验|讲座|报告会|论坛|班会|组会|例会|座谈会|答辩|面试|宣讲|竞赛|比赛|""" +
            """奖学金|助学金|评优|评奖|体测|体检|疫苗|选课|调课|补课|评教|实验课|实验报告|""" +
            """高数|高等数学|大物|大学物理|线代|线性代数|概率论|英语|四六级|数据结构|操作系统|""" +
            """作业|论文|毕设|毕业设计|毕业照|实习|志愿|招募|社会实践|报到|缴费|评选|立项|""" +
            """团日|团费|党课|党费|推优|入党|军训|运动会|心理测评|教材|校服|查寝|晚点名|大扫除|""" +
            """医保|助学贷款|勤工助学|招聘|双选会|保研|考研|出国"""
    )
    private val domainSynonyms = mapOf(
        "高数" to "高等数学",
        "大物" to "大学物理",
        "线代" to "线性代数",
        "毕设" to "毕业设计",
        "评奖" to "评优",
        "双选会" to "招聘"
    )
    private val midFollowupCue = Regex(
        """补充说明|补充通知|另附|附上|请见附件|见附件|详见|请携带|请带好|提交地点|地点[:：]|地点在|教室在|场地在|扫码|群文件|报名链接|问卷链接|表格在|附件见|请准时|记得带"""
    )
    private val genericTitlePrefix = Regex("""^【学院通知】""")
    private val unicodeSpaceRegex = Regex("""[\u00A0\u2005\u200B\u3000]""")
    private val leadingMentionRegex = Regex("""^(?:(?:\[|【)?@(?:全体成员|所有人|全体同学|全体)(?:\]|】)?[\s！!。,.，:：~～]*)+""")
    private val standaloneMentionRegex = Regex("""^(?:(?:\[|【)?@(?:全体成员|所有人|全体同学|全体)(?:\]|】)?[\s！!。,.，~～]*)+$""")
    private val extraChangeRegex = Regex(
        """改成|换成|换为|调整到|""" +
            """取消(?:今天|今日|明天|明日|后天|本周|下周|周[一二三四五六日天])?(?:上午|下午|中午|晚上|晚间)?的?(?:本次|原定|活动|讲座|考试|会议|答辩|安排|通知|报名|提交|实践|作业|班会|课程|课|比赛|宣讲|体测|体检|实验|面试|晚点名|团日)|""" +
            """(?:课|晚点名|团日|体测|体检|实验|面试|汇报)(?:已|临时|现|正式|因故)?取消|""" +
            """不再(?:进行|安排)|暂(?:停|缓)进行"""
    )
    private val leadingLocationCue = Regex(
        """^(?:(?:活动|会议|讲座|考试|集合|班会|答辩|提交|上课|报到)?(?:地点|教室|场地|地址|位置)(?:在|为|是|[:：\s]))"""
    )
    private val bareLocationRegex = Regex(
        """^(?:在|于)?(?:""" +
            """[教研实验图书学实][一二三四五六七八九十0-9]{1,3}(?:[-—–·\s]?[A-Za-z0-9]{1,6})?(?:教室|机房|实验室|报告厅|会议室|研讨室)?|""" +
            """[\u4e00-\u9fa5A-Za-z0-9_\-]{1,12}(?:大礼堂|礼堂|报告厅|学术厅|会议室|教室|机房|实验室|研讨室|活动中心|体育馆|图书馆|行政楼|学工办|学院楼|院楼|实训中心|教学楼|实验楼)[A-Za-z0-9_\-]{0,8}|""" +
            """[0-9A-Za-z]{1,4}号楼[0-9A-Za-z_\-]{0,8}|""" +
            """(?:线上[·\s]?)?(?:腾讯会议|雨课堂|钉钉|飞书会议)(?:号|ID|链接|密码)?(?:[:：\s]*[0-9A-Za-z\- ]{0,24})?""" +
            """)(?:召开|举行|开展|开始|集合|签到)?[！!。,.，~～]*$"""
    )
    private val attachmentRefRegex = Regex(
        """^(?:附件|表格|名单|材料|模板|文档|文件|PPT|PDF|链接|二维码|问卷|要求|备注|说明|注意|提醒|提示)(?:见|在|放|发|如下|[:：\s])""",
        RegexOption.IGNORE_CASE
    )
    private val shortInstructionRegex = Regex(
        """^(?:请)?(?:各位|大家|同学们|全员|全体|各位班委|班委)?(?:务必|一定|记得|别忘(?:了)?|不要|不得|无特殊情况不得|尽量)?""" +
            """(?:准时(?:参加|到场|出席|到达|集合)?|提前[一二三四五六七八九十两\d]{1,3}分钟(?:到场|签到|入场|到达|到)?|""" +
            """(?:自)?带(?:好|上)?(?:笔|本子|笔记本|电脑|学生证|一卡通|身份证|准考证|简历|材料|证件|水杯)(?:和(?:笔|本子|笔记本|电脑|学生证|证件))?|""" +
            """(?:到场|现场|扫码)?签到|不要迟到|别迟到|不得缺席|不要请假|不得请假|全员参加|""" +
            """互相转告(?:一下)?|转告一下|收到(?:请)?回复|看到(?:的同学)?回复一下)[！!。,.，~～]*$"""
    )
    private val standaloneEventCue = Regex(
        """领取|发放|办理|购买|退还|归还|打扫|大扫除|检查|查寝|接种|打疫苗|拍照|拍毕业照|采集|评教|选课|缴费|报到|开班会|开组会|开会|召开|举行|举办|考试|测验|答辩|面试|讲座|体检|体测|晚点名|团日"""
    )
    private val burstActionCue = Regex(
        """领取|发放|办理|召开|举行|举办|参加|报名|提交|上传|填写|完成|检查|打扫|接种|拍照|采集|评教|选课|缴费|报到|开班会|开组会|开会|考试|测验|答辩|面试|讲座|体检|体测|晚点名|团日"""
    )

    internal fun normalizeSpaces(text: String): String =
        unicodeSpaceRegex.replace(text, " ").trim()

    internal fun isMentionLine(text: String): Boolean {
        val norm = normalizeSpaces(text)
        return norm.isNotEmpty() && (NoticeAttachmentFilter.isMentionOnly(norm) || standaloneMentionRegex.matches(norm))
    }

    internal fun stripLeadingMentions(text: String): String =
        normalizeSpaces(text).replaceFirst(leadingMentionRegex, "").trim()

    internal fun isChangeOrCancel(text: String): Boolean {
        val norm = normalizeSpaces(text)
        if (norm.isEmpty()) return false
        return NoticeAttachmentFilter.change.containsMatchIn(norm) || extraChangeRegex.containsMatchIn(norm)
    }

    internal fun substantiveLines(raw: String): List<String> =
        raw.lines().mapNotNull { line ->
            val norm = normalizeSpaces(line)
            if (norm.isEmpty() || norm == "[图片]" ||
                isMentionLine(norm) ||
                NoticeAttachmentFilter.isLeadIn(norm) ||
                NoticeAttachmentFilter.isGroupFile(norm)
            ) {
                null
            } else {
                val stripped = stripLeadingMentions(norm)
                if (stripped.isEmpty() || stripped == "[图片]" ||
                    NoticeAttachmentFilter.isLeadIn(stripped) ||
                    NoticeAttachmentFilter.isGroupFile(stripped)
                ) {
                    null
                } else {
                    stripped
                }
            }
        }

    internal fun isNewTopicLine(text: String): Boolean {
        val stripped = stripLeadingMentions(text)
        if (stripped.isEmpty()) return false
        return NoticeAttachmentFilter.isNewTopicText(stripped)
    }

    internal fun isNewTopicText(text: String): Boolean {
        val sub = substantiveLines(text)
        return sub.isNotEmpty() && isNewTopicLine(sub.first())
    }

    private fun isShortContinuationClause(clause: String, existingDomains: Set<String>?): Boolean {
        val t = stripLeadingMentions(clause)
        if (t.isEmpty() || t.length > 90) return false
        if (NoticeAttachmentFilter.isAside(t) || NoticeAttachmentFilter.isLeadIn(t) ||
            isChangeOrCancel(t) || isNewTopicLine(t)
        ) return false
        if (NoticeAttachmentFilter.isFollowUp(t)) return true
        if (bareLocationRegex.matches(t)) return true
        val tDomains = domainAnchors(t)
        val domainsCompatible = tDomains.isEmpty() ||
            (existingDomains != null && existingDomains.isNotEmpty() && tDomains.all { it in existingDomains })
        if (leadingLocationCue.containsMatchIn(t) && t.length <= 45 &&
            !standaloneEventCue.containsMatchIn(t) && domainsCompatible
        ) return true
        if (attachmentRefRegex.containsMatchIn(t) && t.length <= 60 &&
            !standaloneEventCue.containsMatchIn(t) && domainsCompatible
        ) return true
        if (shortInstructionRegex.matches(t)) return true
        if (NoticeAttachmentFilter.isEllipticalContinuation(t) &&
            domainsCompatible &&
            !standaloneEventCue.containsMatchIn(t)
        ) return true
        return false
    }

    internal fun isShortContinuation(text: String): Boolean =
        isContextualContinuation("", text)

    internal fun isContextualContinuation(existingRaw: String, text: String): Boolean {
        val t = stripLeadingMentions(text)
        if (t.isEmpty() || t.length > 90) return false
        if (NoticeAttachmentFilter.isAside(t) || NoticeAttachmentFilter.isLeadIn(t) ||
            isChangeOrCancel(t) || isNewTopicLine(t)
        ) return false
        val existingDomains = if (existingRaw.isBlank()) null else domainAnchors(existingRaw)
        if (isShortContinuationClause(t, existingDomains)) return true
        val tDomains = domainAnchors(t)
        val domainsCompatible = tDomains.isEmpty() ||
            (existingDomains != null && existingDomains.isNotEmpty() && tDomains.all { it in existingDomains })
        if (t.length <= 64 && domainsCompatible && !standaloneEventCue.containsMatchIn(t)) {
            val clauses = t.split(Regex("""[，,；;。]+""")).map { it.trim() }.filter { it.isNotEmpty() }
            if (clauses.size in 2..3 && clauses.all { isShortContinuationClause(it, existingDomains) }) {
                return true
            }
        }
        return false
    }

    internal fun isDistinctBurstTopic(previousRaw: String, incomingBody: String): Boolean {
        val stripped = stripLeadingMentions(incomingBody)
        if (stripped.isEmpty()) return false
        if (NoticeAttachmentFilter.isAside(stripped) || NoticeAttachmentFilter.isGroupFile(stripped) ||
            stripped == "[图片]" || isMentionLine(stripped)
        ) return false
        if (isChangeOrCancel(stripped)) return true
        if (isNewTopicLine(stripped)) return true
        if (isContextualContinuation(previousRaw, stripped)) return false
        if (NoticeAttachmentFilter.isClearlyDistinctBurstTopic(previousRaw, stripped)) return true
        val sim = computeTopicSimilarity("", previousRaw, stripped)
        if (sim < 0) return true
        if (sim == 0) {
            val prevDomains = domainAnchors(previousRaw)
            val inDomains = domainAnchors(stripped)
            if (inDomains.isNotEmpty() && prevDomains.intersect(inDomains).isEmpty()) {
                return true
            }
            if (stripped.length >= 8 && timeRegex.containsMatchIn(stripped) &&
                burstActionCue.containsMatchIn(stripped)
            ) {
                return true
            }
        }
        return false
    }

    private fun isAsciiToken(s: String): Boolean =
        s.isNotEmpty() && s.all { it in 'a'..'z' || it in '0'..'9' }

    fun extractBracketTopic(text: String): String {
        for (line in text.lines()) {
            val m = bracketRegex.find(stripLeadingMentions(line)) ?: continue
            val label = (m.groupValues[1].ifEmpty { m.groupValues[2] }).trim()
            if (label.length >= 2 && label !in genericBrackets) return label
        }
        return ""
    }

    fun extractFileStems(text: String): List<String> =
        text.lines()
            .map { NoticeAttachmentFilter.extractFileStem(normalizeSpaces(it)) }
            .filter { it.length >= 2 }
            .distinct()

    fun domainAnchors(text: String): Set<String> =
        domainAnchorRegex.findAll(text).map { domainSynonyms[it.value] ?: it.value }.toSet()

    fun extractTerms(text: String): Set<String> {
        val cleaned = text
            .replace(urlRegex, " ")
            .replace(mentionToken, " ")
            .replace(tagWrapper, " ")
            .replace(extRegex, " ")
            .replace(timeRegex, " ")
            .replace(boilerplateRegex, " ")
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
        for (m in alnumRunRegex.findAll(cleaned)) {
            val token = m.value.lowercase(Locale.ROOT)
            if (token.any { it.isLetter() } || token.length >= 3) {
                terms.add(token)
            }
        }
        return terms
    }

    fun computeTopicSimilarity(existingTitle: String, existingRaw: String, incomingRaw: String): Int {
        val existFull = "$existingTitle\n$existingRaw"
        val existBracket = extractBracketTopic(existingRaw).ifEmpty { extractBracketTopic(existingTitle) }
        val inBracket = extractBracketTopic(incomingRaw)
        if (existBracket.isNotEmpty() && inBracket.isNotEmpty()) {
            val bracketAligned = existBracket == inBracket ||
                existBracket.contains(inBracket) ||
                inBracket.contains(existBracket) ||
                extractTerms(existBracket).intersect(extractTerms(inBracket)).isNotEmpty()
            if (!bracketAligned) return -100
        }

        var score = 0
        if (existBracket.isNotEmpty()) {
            if (inBracket.isNotEmpty() && (existBracket == inBracket || existBracket.contains(inBracket) || inBracket.contains(existBracket))) {
                score += 55
            } else if (incomingRaw.contains(existBracket)) {
                score += 50
            }
        }

        val inStems = extractFileStems(incomingRaw)
        val existStems = extractFileStems(existingRaw)
        val existTerms = extractTerms(existFull)
        val inTerms = extractTerms(incomingRaw)

        for (stem in inStems) {
            if (existingRaw.contains(stem, ignoreCase = true) || existingTitle.contains(stem, ignoreCase = true)) {
                score = maxOf(score, 62)
            } else {
                val stemTerms = extractTerms(stem)
                val sharedStem = stemTerms.intersect(existTerms)
                val sharedStem2 = sharedStem.count { it.length == 2 || isAsciiToken(it) }
                if (sharedStem2 >= 2) {
                    score = maxOf(score, 52)
                } else if (sharedStem2 == 1 && stem.length <= 4) {
                    score = maxOf(score, 36)
                }
            }
        }
        for (stem in existStems) {
            if (incomingRaw.contains(stem, ignoreCase = true)) {
                score = maxOf(score, 60)
            } else {
                val stemTerms = extractTerms(stem)
                val sharedStem2 = stemTerms.intersect(inTerms).count { it.length == 2 || isAsciiToken(it) }
                if (sharedStem2 >= 2) {
                    score = maxOf(score, 52)
                }
            }
        }

        val shared = existTerms.intersect(inTerms)
        if (shared.isNotEmpty()) {
            val shared2 = shared.count { it.length == 2 || isAsciiToken(it) }
            val shared3 = shared.count { it.length >= 3 && !isAsciiToken(it) }
            score += (shared2 * 14).coerceAtMost(45) + (shared3 * 12).coerceAtMost(25)
        }

        val existDomains = domainAnchors(existFull)
        val inDomains = domainAnchors(incomingRaw)
        if (score == 0 && existDomains.isNotEmpty() && inDomains.isNotEmpty()) {
            val sharedDomains = existDomains.intersect(inDomains)
            if (sharedDomains.isEmpty()) {
                return -50
            }
            score += 20
        }

        if (score > 0 && (NoticeAttachmentFilter.isFollowUp(incomingRaw) ||
                NoticeAttachmentFilter.isGroupFile(incomingRaw) ||
                NoticeAttachmentFilter.isEllipticalContinuation(incomingRaw) ||
                NoticeAttachmentFilter.refersToTopic(existingRaw, incomingRaw) ||
                isContextualContinuation(existingRaw, incomingRaw) ||
                midFollowupCue.containsMatchIn(incomingRaw))
        ) {
            score += 15
        }
        return score.coerceIn(-100, 100)
    }

    fun selectBestCandidate(candidates: List<TopicCandidate>, incoming: TopicIncoming): TopicMatch? {
        if (incoming.group.isBlank() || NoticeAttachmentFilter.isAside(incoming.raw)) return null
        val incomingNorm = incoming.raw.trim()
        val incomingLines = incomingNorm.lines().map { normalizeSpaces(it) }.filter { it.isNotEmpty() }
        val incomingSubstantive = substantiveLines(incomingNorm)
        val incomingIsChange = incoming.isChangeNotice || isChangeOrCancel(incomingNorm)
        val incomingOnlyMention = incomingLines.isNotEmpty() && incomingLines.all { isMentionLine(it) }
        val incomingOnlyLeadIn = incomingLines.isNotEmpty() &&
            incomingLines.all { NoticeAttachmentFilter.isLeadIn(it) || isMentionLine(it) } &&
            incomingLines.any { NoticeAttachmentFilter.isLeadIn(it) }
        val incomingStartsWithLeadIn = incomingLines.firstOrNull { !isMentionLine(it) }
            ?.let { NoticeAttachmentFilter.isLeadIn(it) } == true
        val incomingOnlyFiles = incomingLines.isNotEmpty() &&
            incomingLines.all { NoticeAttachmentFilter.isGroupFile(it) || isMentionLine(it) } &&
            incomingLines.any { NoticeAttachmentFilter.isGroupFile(it) }
        val incomingAllBareFiles = incomingOnlyFiles &&
            incomingLines.filter { NoticeAttachmentFilter.isGroupFile(it) }
                .all { NoticeAttachmentFilter.isBareGroupFile(it) }
        val incomingImageOnly = (incoming.textCount == 0 && incoming.imageCount > 0) ||
            (incomingNorm == "[图片]" && incoming.imageCount > 0)
        val incomingIsNewTopic = incomingSubstantive.isNotEmpty() && isNewTopicLine(incomingSubstantive.first())
        val incomingAllShortContinuation = incomingSubstantive.isNotEmpty() &&
            !incomingStartsWithLeadIn &&
            incomingSubstantive.all { isShortContinuation(it) }

        val sorted = candidates.sortedByDescending { it.updatedAt }
        val newestSameSenderId = sorted.firstOrNull {
            it.group.equals(incoming.group, ignoreCase = true) &&
                !it.archived &&
                !NoticeAttachmentFilter.isAside(it.raw) &&
                if (incoming.sender.isNotBlank()) {
                    it.sender == incoming.sender ||
                        (it.sender.isBlank() && it.raw.trim() == "[图片]" && it.imageCount > 0 && !it.active && !it.linked)
                } else {
                    it.sender.isBlank() || incomingNorm.isBlank() || incomingNorm == "[图片]"
                }
        }?.id

        var bestHigh: TopicMatch? = null
        var bestHighUpdated = Long.MIN_VALUE
        var bestRecent: TopicMatch? = null
        var bestRecentUpdated = Long.MIN_VALUE

        for (c in sorted) {
            if (!c.group.equals(incoming.group, ignoreCase = true)) continue
            if (c.archived || c.done || c.cancelled || c.resolved || c.manuallyArranged) continue
            if (NoticeAttachmentFilter.isAside(c.raw)) continue
            val sameNonBlankSender = c.sender.isNotBlank() && incoming.sender.isNotBlank() && c.sender == incoming.sender
            val compatibleSender = c.sender.isBlank() || incoming.sender.isBlank() || c.sender == incoming.sender
            if (!compatibleSender) continue
            if (c.sender.isBlank() != incoming.sender.isBlank() && incomingNorm.isNotBlank() && incomingNorm != "[图片]") continue
            if (c.sender.isBlank() && incoming.sender.isBlank() && !incomingImageOnly &&
                !incomingOnlyMention && !incomingAllShortContinuation && !incoming.supplementary
            ) continue

            val delta = incoming.firstTimestamp - c.updatedAt
            if (delta < 0L || delta > NoticeAttachmentFilter.TOPIC_MERGE_WINDOW_MS) continue
            if (c.raw.length + incoming.raw.length >= 32000) continue
            if (c.imageCount + incoming.imageCount > NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM) continue
            if (c.timelineCount + incoming.textCount.coerceAtLeast(1) > 64) continue

            val isNewestForSender = c.id == newestSameSenderId
            val cIsChange = c.isChangeNotice || isChangeOrCancel(c.raw)
            val cLines = c.raw.lines().map { normalizeSpaces(it) }.filter { it.isNotEmpty() }
            val cOnlyMention = cLines.isNotEmpty() && cLines.all { isMentionLine(it) }
            val cOnlyOpener = cLines.isNotEmpty() && cLines.all { NoticeAttachmentFilter.isLeadIn(it) || isMentionLine(it) }
            val cOnlyFilePlaceholder = !cOnlyOpener && cLines.isNotEmpty() &&
                cLines.all { NoticeAttachmentFilter.isGroupFile(it) || NoticeAttachmentFilter.isLeadIn(it) || isMentionLine(it) } &&
                cLines.any { NoticeAttachmentFilter.isGroupFile(it) }
            val cAllBareFiles = cOnlyFilePlaceholder &&
                cLines.filter { NoticeAttachmentFilter.isGroupFile(it) }
                    .all { NoticeAttachmentFilter.isBareGroupFile(it) }
            val cOnlyImage = c.raw.trim() == "[图片]" && c.imageCount > 0

            // A change/cancel notice must never merge into an existing substantive notice, file, or task;
            // only allow hydrating a standalone opener/mention immediately before it from the same sender.
            if (incomingIsChange) {
                if (!c.active && !c.linked && !cIsChange &&
                    sameNonBlankSender &&
                    cOnlyOpener &&
                    delta <= NoticeAttachmentFilter.CONTINUATION_MERGE_WINDOW_MS &&
                    isNewestForSender
                ) {
                    return TopicMatch(c.id, DelayedMergeMode.HYDRATE_OPENER, 92, highConfidenceTopicMatch = false)
                }
                continue
            }

            val sim = if (cOnlyOpener || cOnlyImage || cAllBareFiles ||
                incomingAllBareFiles || incomingOnlyMention || incomingOnlyLeadIn ||
                incomingNorm.isBlank() || incomingNorm == "[图片]"
            ) {
                0
            } else {
                computeTopicSimilarity(c.name, c.raw, incomingNorm)
            }

            // Do not merge substantive notices or unrelated files into an older change/cancel proposal.
            if (cIsChange) {
                val simpleAttachment = incomingOnlyMention || incomingImageOnly || (incomingOnlyFiles && sim >= 0)
                if (!simpleAttachment || delta > NoticeAttachmentFilter.DELAYED_MERGE_WINDOW_MS || !isNewestForSender) {
                    continue
                }
            }

            // 1. Hydration of opener / @全体成员 (forward only)
            if (cOnlyOpener && !c.active && !c.linked && sameNonBlankSender &&
                incomingNorm.isNotBlank() &&
                (!incomingOnlyLeadIn || cOnlyMention) &&
                !incomingOnlyMention &&
                delta <= NoticeAttachmentFilter.CONTINUATION_MERGE_WINDOW_MS &&
                isNewestForSender
            ) {
                val m = TopicMatch(c.id, DelayedMergeMode.HYDRATE_OPENER, 92, highConfidenceTopicMatch = false)
                if (bestRecent == null || m.confidence > bestRecent.confidence) {
                    bestRecent = m
                    bestRecentUpdated = c.updatedAt
                }
                continue
            }

            // A standalone lead-in starts a new topic; never merge backward onto a substantive notice.
            if (incomingOnlyLeadIn) continue

            // 2. Hydration of image placeholder
            if (cOnlyImage && !c.active && !c.linked && incoming.textCount > 0 &&
                isNewestForSender &&
                delta <= if (sameNonBlankSender) NoticeAttachmentFilter.CONTINUATION_MERGE_WINDOW_MS else NoticeAttachmentFilter.DELAYED_MERGE_WINDOW_MS
            ) {
                val m = TopicMatch(c.id, DelayedMergeMode.HYDRATE_IMAGE_PLACEHOLDER, 92, highConfidenceTopicMatch = false)
                if (bestRecent == null || m.confidence > bestRecent.confidence) {
                    bestRecent = m
                    bestRecentUpdated = c.updatedAt
                }
                continue
            }

            // 3. Hydration of group file placeholder (bare, named, or opener/mention + file)
            if (cOnlyFilePlaceholder && !c.active && !c.linked && sameNonBlankSender &&
                incomingNorm.isNotBlank() &&
                !incomingOnlyFiles &&
                !incomingOnlyMention &&
                !incomingImageOnly
            ) {
                if (sim >= 45 && delta <= NoticeAttachmentFilter.TOPIC_MERGE_WINDOW_MS) {
                    val m = TopicMatch(c.id, DelayedMergeMode.HYDRATE_GROUP_FILE, sim.coerceIn(85, 98), highConfidenceTopicMatch = true)
                    if (bestHigh == null || m.confidence > bestHigh.confidence ||
                        (m.confidence == bestHigh.confidence && c.updatedAt > bestHighUpdated)
                    ) {
                        bestHigh = m
                        bestHighUpdated = c.updatedAt
                    }
                    continue
                }
                if (sim >= 0 && delta <= NoticeAttachmentFilter.CONTINUATION_MERGE_WINDOW_MS && isNewestForSender) {
                    val m = TopicMatch(c.id, DelayedMergeMode.HYDRATE_GROUP_FILE, 88, highConfidenceTopicMatch = false)
                    if (bestRecent == null || m.confidence > bestRecent.confidence) {
                        bestRecent = m
                        bestRecentUpdated = c.updatedAt
                    }
                }
                continue
            }

            // Hard conflict: never merge unrelated topics even in short window
            if (sim < 0) continue

            val refers = incomingSubstantive.any { NoticeAttachmentFilter.refersToTopic(c.raw, it) }
            val contextualContinuation = incomingSubstantive.isNotEmpty() &&
                !incomingStartsWithLeadIn &&
                incomingSubstantive.all { isContextualContinuation(c.raw, it) }

            // 4. High-confidence same-topic followup across time & interleaved topics (same group + sender)
            val hasFollowupSignal = incomingOnlyFiles ||
                contextualContinuation ||
                refers ||
                incomingSubstantive.any { NoticeAttachmentFilter.isFollowUp(it) } ||
                incoming.supplementary
            if (sameNonBlankSender && !cIsChange && sim >= 55 &&
                (!incomingIsNewTopic || (hasFollowupSignal && sim >= 65))
            ) {
                val conf = sim.coerceIn(75, 98)
                val m = TopicMatch(c.id, DelayedMergeMode.APPEND_TO_EXISTING, conf, highConfidenceTopicMatch = true)
                if (bestHigh == null || m.confidence > bestHigh.confidence ||
                    (m.confidence == bestHigh.confidence && c.updatedAt > bestHighUpdated)
                ) {
                    bestHigh = m
                    bestHighUpdated = c.updatedAt
                }
                continue
            }

            // 5. Short-window continuation / mention / attachment (only attaches to newest topic of sender!)
            if (!isNewestForSender) continue

            if (sameNonBlankSender && incomingOnlyMention &&
                delta <= NoticeAttachmentFilter.CONTINUATION_MERGE_WINDOW_MS
            ) {
                val m = TopicMatch(c.id, DelayedMergeMode.APPEND_TO_EXISTING, 88, highConfidenceTopicMatch = false)
                if (bestRecent == null || m.confidence > bestRecent.confidence) {
                    bestRecent = m
                    bestRecentUpdated = c.updatedAt
                }
                continue
            }

            if (sameNonBlankSender && incomingOnlyFiles) {
                if (delta <= NoticeAttachmentFilter.CONTINUATION_MERGE_WINDOW_MS) {
                    val m = TopicMatch(c.id, DelayedMergeMode.APPEND_TO_EXISTING, 82, highConfidenceTopicMatch = sim >= 45)
                    if (bestRecent == null || m.confidence > bestRecent.confidence) {
                        bestRecent = m
                        bestRecentUpdated = c.updatedAt
                    }
                }
                continue
            }

            if (incomingImageOnly &&
                delta <= NoticeAttachmentFilter.DELAYED_MERGE_WINDOW_MS
            ) {
                val m = TopicMatch(c.id, DelayedMergeMode.APPEND_TO_EXISTING, 82, highConfidenceTopicMatch = false)
                if (bestRecent == null || m.confidence > bestRecent.confidence) {
                    bestRecent = m
                    bestRecentUpdated = c.updatedAt
                }
                continue
            }

            if (cIsChange) continue
            if (incomingStartsWithLeadIn) continue
            if (incomingIsNewTopic && !contextualContinuation) continue

            if (sameNonBlankSender && delta <= NoticeAttachmentFilter.CONTINUATION_MERGE_WINDOW_MS &&
                (contextualContinuation || refers)
            ) {
                val high = sim >= 55 || refers
                val conf = if (high) 85 else 78
                val m = TopicMatch(c.id, DelayedMergeMode.APPEND_TO_EXISTING, conf, highConfidenceTopicMatch = high)
                if (bestRecent == null || m.confidence > bestRecent.confidence) {
                    bestRecent = m
                    bestRecentUpdated = c.updatedAt
                }
                continue
            }

            if (incoming.supplementary && (incoming.imageCount > 0 || contextualContinuation) &&
                delta <= NoticeAttachmentFilter.DELAYED_MERGE_WINDOW_MS
            ) {
                val m = TopicMatch(c.id, DelayedMergeMode.APPEND_TO_EXISTING, 75, highConfidenceTopicMatch = false)
                if (bestRecent == null || m.confidence > bestRecent.confidence) {
                    bestRecent = m
                    bestRecentUpdated = c.updatedAt
                }
            }
        }

        return bestHigh ?: bestRecent
    }

    fun pickBestTitle(raw: String, currentTitle: String): String {
        val stripped = currentTitle.trim().replaceFirst(genericTitlePrefix, "").trim()
        val strippedMention = stripLeadingMentions(stripped)
        val needsBetter = stripped.isEmpty() ||
            stripped == "[图片]" ||
            stripped == "【图片通知】" ||
            NoticeAttachmentFilter.isOpenerOrMention(stripped) ||
            isMentionLine(stripped) ||
            NoticeAttachmentFilter.isGroupFile(stripped) ||
            strippedMention != stripped
        if (!needsBetter) return currentTitle
        for (line in raw.lines()) {
            val clean = stripLeadingMentions(line)
            if (clean.isEmpty() || clean == "[图片]" ||
                NoticeAttachmentFilter.isOpenerOrMention(clean) ||
                isMentionLine(clean) ||
                NoticeAttachmentFilter.isGroupFile(clean)
            ) continue
            val candidate = clean.take(30).trim().trimEnd('：', ':', ',', '，', '。')
            if (candidate.isNotEmpty()) return candidate
        }
        return strippedMention.ifEmpty { currentTitle }
    }

    fun selectBestLinkedStep(stepSummaries: List<Pair<String, String>>, incomingRaw: String): String? {
        if (stepSummaries.isEmpty()) return null
        if (stepSummaries.size == 1) {
            val sim = computeTopicSimilarity("", stepSummaries[0].second, incomingRaw)
            return if (sim >= 0) stepSummaries[0].first else null
        }
        val scored = stepSummaries
            .map { (id, text) -> id to computeTopicSimilarity("", text, incomingRaw) }
            .sortedByDescending { it.second }
        val top = scored[0]
        val second = scored[1]
        if (top.second >= 40 && top.second - second.second >= 15) {
            return top.first
        }
        return null
    }
}
