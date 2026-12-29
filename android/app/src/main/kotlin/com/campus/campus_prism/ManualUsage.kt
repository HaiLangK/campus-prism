package com.campus.campus_prism

import android.content.Context
import java.time.LocalDate
import org.json.JSONObject

// Called exclusively on Store.worker. Count every attempted request, including retries.
internal object ManualUsage {
    fun state(c: Context, today: String = LocalDate.now().toString()): JSONObject {
        val p = Store.prefs(c)
        val count = if (p.getString("manualDay", "") == today) p.getInt("manualCount", 0) else 0
        return JSONObject().put("count", count).put("limit", p.getInt("manualLimit", 0))
    }

    fun reserve(c: Context): JSONObject {
        val today = LocalDate.now().toString()
        val info = state(c, today)
        val limit = info.getInt("limit")
        val count = info.getInt("count")
        if (limit > 0 && count >= limit) return info.put("allowed", false)
        check(Store.prefs(c).edit().putString("manualDay", today)
            .putInt("manualCount", count + 1).commit())
        return info.put("count", count + 1).put("allowed", true)
    }
}
