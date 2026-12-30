package com.campus.campus_prism

import android.app.Notification
import android.os.Bundle

internal object NotificationBody {
    const val MAX_CHARS = 32000
    private val sender = Regex("""^[^:：\n【】\[\]]{1,64}[:：](?!//)\s*""")
    private val spaces = Regex("""\s+""")

    @Suppress("DEPRECATION")
    fun read(n: Notification): String {
        val extras = n.extras ?: return ""
        fun field(key: String) = extras.getCharSequence(key)?.toString()?.trim().orEmpty()
        // MessagingStyle and InboxStyle may include earlier messages. Never concatenate history.
        val latest = runCatching {
            (extras.getParcelableArray(Notification.EXTRA_MESSAGES)?.lastOrNull() as? Bundle)
                ?.getCharSequence("text")?.toString()?.trim()
        }.getOrNull().orEmpty()
        val line = runCatching {
            extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.lastOrNull()?.toString()?.trim()
        }.getOrNull().orEmpty()
        val big = field(Notification.EXTRA_BIG_TEXT)
        val text = field(Notification.EXTRA_TEXT)
        val ticker = n.tickerText?.toString()?.trim().orEmpty()
        return listOf(big, text, latest, line, ticker).fold("") { current, next ->
            extend(current, next)
        }.take(MAX_CHARS).trimEnd { it.isHighSurrogate() }
    }

    private fun extend(current: String, next: String): String {
        if (current.isBlank()) return next
        if (next.isBlank()) return current
        fun normalized(s: String) = s.replace(spaces, " ").trim()
        fun expands(short: String, long: String): Boolean {
            val prefix = normalized(short).removeSuffix("…").removeSuffix("...").trimEnd()
            val full = normalized(long)
            return prefix.isNotEmpty() && full.length > prefix.length && full.startsWith(prefix)
        }
        if (expands(current, next)) return next
        // QQ can keep the sender only in the compact preview, including names ending in digits.
        val header = sender.find(current)?.value.orEmpty()
        val otherHeader = sender.find(next)?.value.orEmpty()
        if (header.isNotEmpty() && expands(current.drop(header.length), next)) return header + next
        if (header.isEmpty() && otherHeader.isNotEmpty() &&
            expands(current, next.drop(otherHeader.length))) return next
        return current
    }
}
