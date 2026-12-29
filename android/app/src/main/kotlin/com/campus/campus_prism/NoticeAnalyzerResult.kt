package com.campus.noticetodo.analyzer

/**
 * 学院通知智能分析结果结构（v0.4.0 扩展，向后兼容旧构造参数）
 */
data class NoticeAnalyzerResult(
    val title: String,
    val summary: String,
    val location: String = "",
    val startTimeMillis: Long = 0L,
    val endTimeMillis: Long = 0L,
    val timeDisplay: String = "",
    val suggestedCategory: String = "事务通知",
    val isActionable: Boolean = true,
    val parseSource: String = "AI", // "AI" 或 "Rule"
    val timeKind: String = "unknown", // "deadline" | "event" | "unknown"
    val deadlineMillis: Long = 0L,
    val eventStartMillis: Long = 0L,
    val registrationInfo: String = "",
    val confidence: Int = 80,
    val needsConfirmation: Boolean = false,
    val confirmReason: String = "",
    val isChitchat: Boolean = false,
    val hasClock: Boolean = false
)
