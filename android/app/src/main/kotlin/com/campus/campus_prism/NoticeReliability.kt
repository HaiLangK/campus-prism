package com.campus.noticetodo.service

import java.security.MessageDigest
import java.util.Locale

data class ListenerHealthSnapshot(
    val target: String,
    val permissionGranted: Boolean,
    val serviceConnected: Boolean,
    val notificationsEnabled: Boolean,
    val ignoringBatteryOptimizations: Boolean,
    val pendingQueueCount: Int,
    val lastConnectedAt: Long,
    val lastDisconnectedAt: Long,
    val lastNotificationAt: Long,
    val reconnectCount: Int
) {
    val statusCode: String
        get() = when {
            NoticeTargetMatcher.parseKeywords(target).isEmpty() -> "NO_TARGET"
            !permissionGranted -> "NO_PERMISSION"
            !serviceConnected -> "DISCONNECTED"
            else -> "CONNECTED"
        }

    val statusLabel: String
        get() = when (statusCode) {
            "NO_TARGET" -> "未设置监听群"
            "NO_PERMISSION" -> "未授予通知使用权"
            "DISCONNECTED" -> "已授权但服务待重连"
            else -> "监听运行中"
        }
}

/**
 * 通知可靠性核心（纯 JVM 可测）：
 * - 持久化去重指纹（防系统重投/解锁重发/进程重启重复建待办）
 * - 状态栏恢复窗口过滤（仅补收断连后的新通知，绝不读取历史消息）
 * - 监听状态诊断与 HyperOS 兼容检查
 */
object NoticeReliability {
    const val DEDUP_WINDOW_MS = 12 * 60 * 60 * 1000L
    const val QUEUE_FLUSH_DELAY_MS = 6_100L
    const val MAX_RECOVERY_LOOKBACK_MS = 30 * 60 * 1000L

    fun normalizeBodyForDedup(raw: String): String =
        raw.trim()
            .replace(Regex("""\s+"""), " ")
            .lowercase(Locale.ROOT)

    /**
     * 基于群名、正文与附图哈希生成稳定去重指纹（同一通知系统重投时保持一致）。
     */
    fun contentFingerprint(
        groupName: String,
        senderName: String,
        rawBody: String,
        imageHashes: List<String> = emptyList()
    ): String {
        val normGroup = groupName.trim().lowercase(Locale.ROOT)
        val normSender = senderName.trim().lowercase(Locale.ROOT)
        val normBody = normalizeBodyForDedup(rawBody)
        val normImgs = imageHashes.map { it.trim().lowercase(Locale.ROOT) }.filter { it.isNotEmpty() }.sorted().joinToString(",")
        val payload = "$normGroup|$normSender|$normBody|$normImgs"
        val digest = MessageDigest.getInstance("SHA-256").digest(payload.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    /**
     * 事件级指纹（含通知键与发布时间），用于过滤锁屏/重连时的同一状态栏通知重投。
     */
    fun eventFingerprint(
        packageName: String,
        notificationKey: String,
        postTime: Long,
        groupName: String,
        rawBody: String
    ): String {
        val payload = "${packageName.trim()}|${notificationKey.trim()}|$postTime|${groupName.trim().lowercase(Locale.ROOT)}|${normalizeBodyForDedup(rawBody)}"
        val digest = MessageDigest.getInstance("SHA-256").digest(payload.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    fun isDuplicateWithinWindow(lastSeenAt: Long?, nowMillis: Long, windowMs: Long = DEDUP_WINDOW_MS): Boolean {
        if (lastSeenAt == null || lastSeenAt <= 0L) return false
        val delta = nowMillis - lastSeenAt
        return delta in 0L..windowMs
    }

    /**
     * 判断重连时是否应补收某条仍在状态栏的匹配通知：
     * 必须严格晚于「设置关键词时间」和「上次断连时间（最多回看 30 分钟）」，绝不读取旧历史消息。
     */
    fun shouldRecoverActiveNotification(
        postTime: Long,
        nowMillis: Long,
        targetSetAt: Long,
        lastDisconnectedAt: Long,
        lastNotificationAt: Long
    ): Boolean {
        if (postTime <= 0L || postTime > nowMillis + 60_000L) return false
        if (targetSetAt <= 0L || postTime < targetSetAt) return false
        val floor = maxOf(
            targetSetAt,
            lastDisconnectedAt.takeIf { it > 0L } ?: lastNotificationAt,
            nowMillis - MAX_RECOVERY_LOOKBACK_MS
        )
        return postTime >= floor
    }

    fun isEnabledListenerListContaining(enabledListeners: String?, packageName: String, serviceClassName: String): Boolean {
        if (enabledListeners.isNullOrBlank()) return false
        val fullName = "$packageName/$serviceClassName"
        val shortName = if (serviceClassName.startsWith(packageName)) {
            "$packageName/${serviceClassName.removePrefix(packageName)}"
        } else {
            "$packageName/.${serviceClassName.substringAfterLast('.')}"
        }
        return enabledListeners.split(':').any { entry ->
            val trimmed = entry.trim()
            trimmed.equals(fullName, ignoreCase = true) || trimmed.equals(shortName, ignoreCase = true)
        }
    }

    fun isHyperOsOrMiui(manufacturer: String?, brand: String?, display: String? = null): Boolean {
        val combined = "${manufacturer.orEmpty()} ${brand.orEmpty()} ${display.orEmpty()}".lowercase(Locale.ROOT)
        return combined.contains("xiaomi") || combined.contains("redmi") ||
            combined.contains("poco") || combined.contains("hyperos") || combined.contains("miui")
    }
}
