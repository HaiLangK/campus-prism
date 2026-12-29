package com.campus.noticetodo.service

internal data class IncomingNotice(val group: String, val sender: String, val body: String)

object NoticeTargetMatcher {
    private val splitRegex = Regex("""[\n\r,，;；、]+""")

    fun parseKeywords(rawTarget: String?): List<String> {
        if (rawTarget.isNullOrBlank()) return emptyList()
        val seen = LinkedHashSet<String>()
        val result = mutableListOf<String>()
        for (part in rawTarget.split(splitRegex)) {
            val clean = part.trim()
            if (clean.isEmpty()) continue
            val key = clean.lowercase()
            if (seen.add(key)) result.add(clean)
        }
        return result
    }

    fun matchesAny(groupName: String?, rawTarget: String?): Boolean {
        if (groupName.isNullOrBlank()) return false
        val keywords = parseKeywords(rawTarget)
        if (keywords.isEmpty()) return false
        return keywords.any { groupName.contains(it, ignoreCase = true) }
    }

    fun matchedKeyword(groupName: String?, rawTarget: String?): String? {
        if (groupName.isNullOrBlank()) return null
        return parseKeywords(rawTarget).firstOrNull { groupName.contains(it, ignoreCase = true) }
    }
}

internal object NoticeParser {
    private val count = Regex("""[（(]\s*\d+\s*(?:条(?:新?消息)?)?\s*[）)]$""")
    private val special = Regex("""^(?:(?:\[|【)(?:特别关心|有人@我|@全体成员|@所有人)(?:\]|】)\s*)+""")
    private val prefix = Regex("""^([^:：\n【】\[\]]{1,24})[:：](?!//)""")
    private val field = Regex("""(?:.*(?:时间|地点|通知|截止|日期|链接|附件|报名|提醒|补充|更正|说明|同学们?)|.*\d{1,2})$""")

    fun parse(title: String, sub: String, content: String, target: String): IncomingNotice? {
        val group = listOf(sub, title).map { it.trim().replace(count, "").trim() }
            .firstOrNull { it.isNotBlank() && NoticeTargetMatcher.matchesAny(it, target) } ?: return null
        val clean = content.trimStart().replaceFirst(special, "")
        val match = prefix.find(clean)
        val name = match?.groupValues?.get(1)?.trim().orEmpty()
        val body = clean.drop(match?.value?.length ?: 0).trim()
        return if (name.isEmpty() || field.matches(name) || body.isEmpty()) {
            IncomingNotice(group, "", content)
        } else IncomingNotice(group, name, body)
    }
}

internal data class NoticePart(val sender: String, val body: String, val received: Long, val image: String?)

internal data class NoticeBatch(
    val groupName: String,
    val senderName: String,
    val textSnippets: List<String>,
    val imagePaths: List<String>,
    val firstTimestamp: Long,
    val lastTimestamp: Long,
    val imageHashes: List<String> = emptyList(),
    val parts: List<NoticePart> = emptyList()
) {
    val supplementary: Boolean
        get() {
            if (textSnippets.isEmpty()) return imagePaths.isNotEmpty()
            val lines = textSnippets.map { TopicMatcher.normalizeSpaces(it) }.filter { it.isNotEmpty() }
            if (lines.isEmpty()) return imagePaths.isNotEmpty()
            if (lines.all {
                    TopicMatcher.isMentionLine(it) ||
                        NoticeAttachmentFilter.isGroupFile(it) ||
                        it == "[图片]"
                }
            ) {
                return true
            }
            val substantive = TopicMatcher.substantiveLines(lines.joinToString("\n"))
            if (substantive.isEmpty()) return false
            if (substantive.any { TopicMatcher.isChangeOrCancel(it) || TopicMatcher.isNewTopicLine(it) }) {
                return false
            }
            return substantive.all { TopicMatcher.isShortContinuation(it) }
        }
}

// 调用方串行访问。每次更新都替换快照，过期定时器无法取走新消息。
internal class NoticeInbox {
    private val pending = mutableMapOf<String, NoticeBatch>()

    fun accept(message: IncomingNotice, image: String?, now: Long, emit: (NoticeBatch) -> Unit): NoticeBatch =
        accept(message, image, null, now, emit)

    fun accept(
        message: IncomingNotice,
        image: String?,
        imageHash: String?,
        now: Long,
        emit: (NoticeBatch) -> Unit
    ): NoticeBatch {
        val (group, sender, body) = message
        val normBody = TopicMatcher.normalizeSpaces(body)
        val previous = pending[group]
        val sameSender = previous != null && (previous.senderName == sender || sender.isBlank() || previous.senderName.isBlank())
        if (previous != null && sameSender && now - previous.lastTimestamp in 0..6000L) {
            val prevLastNorm = TopicMatcher.normalizeSpaces(previous.textSnippets.lastOrNull().orEmpty())
            if (image == null && previous.senderName == sender &&
                (previous.textSnippets.lastOrNull() == body || (normBody.isNotEmpty() && prevLastNorm == normBody))
            ) {
                return previous
            }
            if (image != null && imageHash != null && imageHash in previous.imageHashes &&
                (normBody.isBlank() || normBody == "[图片]" || previous.textSnippets.lastOrNull() == body)
            ) {
                return previous
            }
        }
        val changeMsg = TopicMatcher.isChangeOrCancel(normBody)
        val leadInMsg = NoticeAttachmentFilter.isLeadIn(normBody)
        val mentionMsg = TopicMatcher.isMentionLine(normBody)
        val fileMsg = NoticeAttachmentFilter.isGroupFile(normBody)
        val imagePlaceholderMsg = normBody.isBlank() || normBody == "[图片]"
        val newTopic = TopicMatcher.isNewTopicText(normBody) || changeMsg
        val current = previous?.takeIf {
            val prevRaw = it.textSnippets.joinToString("\n")
            val prevIsChange = TopicMatcher.isChangeOrCancel(prevRaw)
            val sameNonBlankSender = sender.isNotBlank() && sender == it.senderName
            val prevOnlyImage = it.textSnippets.isEmpty()
            val prevOnlyOpenerOrMention = it.textSnippets.isNotEmpty() &&
                sameNonBlankSender &&
                it.textSnippets.all { line ->
                    val n = TopicMatcher.normalizeSpaces(line)
                    NoticeAttachmentFilter.isLeadIn(n) || TopicMatcher.isMentionLine(n)
                }
            val prevOnlyAttachmentOrOpener = prevOnlyImage ||
                (sameNonBlankSender &&
                    it.textSnippets.all { line ->
                        val n = TopicMatcher.normalizeSpaces(line)
                        NoticeAttachmentFilter.isGroupFile(n) ||
                            NoticeAttachmentFilter.isLeadIn(n) ||
                            TopicMatcher.isMentionLine(n)
                    })
            val prevHasNamedFile = it.textSnippets.any { line ->
                val n = TopicMatcher.normalizeSpaces(line)
                NoticeAttachmentFilter.isGroupFile(n) && !NoticeAttachmentFilter.isBareGroupFile(n)
            }
            val prevSubstantive = !prevOnlyAttachmentOrOpener
            val bothBlankSender = sender.isBlank() && it.senderName.isBlank()
            val senderAllowed = when {
                sameNonBlankSender -> true
                imagePlaceholderMsg || prevOnlyImage -> sameSender
                bothBlankSender -> mentionMsg || TopicMatcher.isContextualContinuation(prevRaw, normBody) ||
                    NoticeAttachmentFilter.isFollowUp(normBody)
                else -> false
            }
            val allowChangeMerge = if (changeMsg) {
                !prevIsChange && prevOnlyOpenerOrMention
            } else if (prevIsChange) {
                mentionMsg || imagePlaceholderMsg || fileMsg
            } else {
                true
            }
            val fileTopicConflict = if (
                (fileMsg && prevSubstantive) ||
                (prevHasNamedFile && !fileMsg && !mentionMsg && !imagePlaceholderMsg && !leadInMsg)
            ) {
                TopicMatcher.computeTopicSimilarity("", prevRaw, normBody) < 0
            } else {
                false
            }
            !NoticeAttachmentFilter.isAside(normBody) &&
                !NoticeAttachmentFilter.isAside(it.textSnippets.firstOrNull().orEmpty()) &&
                !(leadInMsg && prevSubstantive) &&
                it.parts.size < 64 &&
                it.textSnippets.sumOf { line -> line.length + 1 } + body.length < 32000 &&
                (image == null || it.imagePaths.size < NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM) &&
                allowChangeMerge &&
                (!newTopic || prevOnlyAttachmentOrOpener) &&
                !fileTopicConflict &&
                !(prevSubstantive && !mentionMsg && !fileMsg && !imagePlaceholderMsg &&
                    TopicMatcher.isDistinctBurstTopic(prevRaw, normBody)) &&
                now - it.lastTimestamp in 0..6000L &&
                now - it.firstTimestamp in 0..45000L &&
                senderAllowed
        }
        if (previous != null && current == null) emit(previous)
        val texts = current?.textSnippets.orEmpty()
        val images = current?.imagePaths.orEmpty()
        val hashes = current?.imageHashes.orEmpty()
        val text = body.takeUnless { it.isBlank() || (it == "[图片]" && image != null) }
        val shouldAddImage = image != null &&
            image !in images &&
            images.size < NoticeAttachmentFilter.MAX_IMAGES_PER_ITEM &&
            (imageHash == null || imageHash !in hashes)
        return NoticeBatch(
            groupName = group,
            senderName = current?.senderName.orEmpty().ifBlank { sender },
            textSnippets = if (text != null && text !in texts) texts + text else texts,
            imagePaths = if (shouldAddImage) images + image else images,
            firstTimestamp = current?.firstTimestamp ?: now,
            lastTimestamp = now,
            imageHashes = if (shouldAddImage && imageHash != null) hashes + imageHash else hashes,
            parts = current?.parts.orEmpty() + NoticePart(sender, body, now, image.takeIf { shouldAddImage })
        ).also { pending[group] = it }
    }

    fun claim(batch: NoticeBatch): Boolean {
        if (pending[batch.groupName] !== batch) return false
        pending.remove(batch.groupName)
        return true
    }

    fun drainAll(): List<NoticeBatch> {
        if (pending.isEmpty()) return emptyList()
        val out = pending.values.toList()
        pending.clear()
        return out
    }

    fun pendingImagePaths(): Set<String> =
        pending.values.flatMapTo(mutableSetOf()) { it.imagePaths }
}
