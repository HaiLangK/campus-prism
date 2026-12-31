package com.campus.campus_prism

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.media.ExifInterface
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

object PrismRender {

    private const val DEFAULT_ACCENT = 0xFF397BFF.toInt()
    private const val DEFAULT_OPACITY = 88
    private const val MAX_PHOTO_BYTES = 32L * 1024L * 1024L
    private const val MAX_PHOTO_PIXELS = 72_000
    private val WEEK_CHARS = charArrayOf('一', '二', '三', '四', '五', '六', '日')

    private val WIDE_ROWS = arrayOf(
        RowIds(
            row = R.id.widget_wide_row_0,
            div = 0,
            check = R.id.widget_wide_check_0,
            checkIcon = R.id.widget_wide_check_icon_0,
            tap = R.id.widget_wide_tap_0,
            tag = R.id.widget_wide_tag_0,
            title = R.id.widget_wide_title_0,
            metaBg = R.id.widget_wide_meta_bg_0,
            meta = R.id.widget_wide_meta_0
        ),
        RowIds(
            row = R.id.widget_wide_row_1,
            div = R.id.widget_wide_div_1,
            check = R.id.widget_wide_check_1,
            checkIcon = R.id.widget_wide_check_icon_1,
            tap = R.id.widget_wide_tap_1,
            tag = R.id.widget_wide_tag_1,
            title = R.id.widget_wide_title_1,
            metaBg = R.id.widget_wide_meta_bg_1,
            meta = R.id.widget_wide_meta_1
        ),
        RowIds(
            row = R.id.widget_wide_row_2,
            div = R.id.widget_wide_div_2,
            check = R.id.widget_wide_check_2,
            checkIcon = R.id.widget_wide_check_icon_2,
            tap = R.id.widget_wide_tap_2,
            tag = R.id.widget_wide_tag_2,
            title = R.id.widget_wide_title_2,
            metaBg = R.id.widget_wide_meta_bg_2,
            meta = R.id.widget_wide_meta_2
        )
    )

    private val LARGE_ROWS = arrayOf(
        RowIds(
            row = R.id.widget_large_row_0,
            div = 0,
            check = R.id.widget_large_check_0,
            checkIcon = R.id.widget_large_check_icon_0,
            tap = R.id.widget_large_tap_0,
            tag = R.id.widget_large_tag_0,
            title = R.id.widget_large_title_0,
            metaBg = R.id.widget_large_meta_bg_0,
            meta = R.id.widget_large_meta_0
        ),
        RowIds(
            row = R.id.widget_large_row_1,
            div = R.id.widget_large_div_1,
            check = R.id.widget_large_check_1,
            checkIcon = R.id.widget_large_check_icon_1,
            tap = R.id.widget_large_tap_1,
            tag = R.id.widget_large_tag_1,
            title = R.id.widget_large_title_1,
            metaBg = R.id.widget_large_meta_bg_1,
            meta = R.id.widget_large_meta_1
        ),
        RowIds(
            row = R.id.widget_large_row_2,
            div = R.id.widget_large_div_2,
            check = R.id.widget_large_check_2,
            checkIcon = R.id.widget_large_check_icon_2,
            tap = R.id.widget_large_tap_2,
            tag = R.id.widget_large_tag_2,
            title = R.id.widget_large_title_2,
            metaBg = R.id.widget_large_meta_bg_2,
            meta = R.id.widget_large_meta_2
        ),
        RowIds(
            row = R.id.widget_large_row_3,
            div = R.id.widget_large_div_3,
            check = R.id.widget_large_check_3,
            checkIcon = R.id.widget_large_check_icon_3,
            tap = R.id.widget_large_tap_3,
            tag = R.id.widget_large_tag_3,
            title = R.id.widget_large_title_3,
            metaBg = R.id.widget_large_meta_bg_3,
            meta = R.id.widget_large_meta_3
        ),
        RowIds(
            row = R.id.widget_large_row_4,
            div = R.id.widget_large_div_4,
            check = R.id.widget_large_check_4,
            checkIcon = R.id.widget_large_check_icon_4,
            tap = R.id.widget_large_tap_4,
            tag = R.id.widget_large_tag_4,
            title = R.id.widget_large_title_4,
            metaBg = R.id.widget_large_meta_bg_4,
            meta = R.id.widget_large_meta_4
        ),
        RowIds(
            row = R.id.widget_large_row_5,
            div = R.id.widget_large_div_5,
            check = R.id.widget_large_check_5,
            checkIcon = R.id.widget_large_check_icon_5,
            tap = R.id.widget_large_tap_5,
            tag = R.id.widget_large_tag_5,
            title = R.id.widget_large_title_5,
            metaBg = R.id.widget_large_meta_bg_5,
            meta = R.id.widget_large_meta_5
        )
    )

    private val DAY_COLS = arrayOf(
        DayIds(R.id.widget_day_bg_0, R.id.widget_day_dow_0, R.id.widget_day_num_0, intArrayOf(R.id.widget_day_dot_0_0, R.id.widget_day_dot_0_1, R.id.widget_day_dot_0_2)),
        DayIds(R.id.widget_day_bg_1, R.id.widget_day_dow_1, R.id.widget_day_num_1, intArrayOf(R.id.widget_day_dot_1_0, R.id.widget_day_dot_1_1, R.id.widget_day_dot_1_2)),
        DayIds(R.id.widget_day_bg_2, R.id.widget_day_dow_2, R.id.widget_day_num_2, intArrayOf(R.id.widget_day_dot_2_0, R.id.widget_day_dot_2_1, R.id.widget_day_dot_2_2)),
        DayIds(R.id.widget_day_bg_3, R.id.widget_day_dow_3, R.id.widget_day_num_3, intArrayOf(R.id.widget_day_dot_3_0, R.id.widget_day_dot_3_1, R.id.widget_day_dot_3_2)),
        DayIds(R.id.widget_day_bg_4, R.id.widget_day_dow_4, R.id.widget_day_num_4, intArrayOf(R.id.widget_day_dot_4_0, R.id.widget_day_dot_4_1, R.id.widget_day_dot_4_2)),
        DayIds(R.id.widget_day_bg_5, R.id.widget_day_dow_5, R.id.widget_day_num_5, intArrayOf(R.id.widget_day_dot_5_0, R.id.widget_day_dot_5_1, R.id.widget_day_dot_5_2)),
        DayIds(R.id.widget_day_bg_6, R.id.widget_day_dow_6, R.id.widget_day_num_6, intArrayOf(R.id.widget_day_dot_6_0, R.id.widget_day_dot_6_1, R.id.widget_day_dot_6_2))
    )

    private data class RowIds(
        val row: Int,
        val div: Int,
        val check: Int,
        val checkIcon: Int,
        val tap: Int,
        val tag: Int,
        val title: Int,
        val metaBg: Int,
        val meta: Int
    )

    private data class DayIds(
        val bg: Int,
        val dow: Int,
        val num: Int,
        val dots: IntArray
    )

    private data class WidgetConfig(
        val style: String,
        val opacity: Int,
        val dark: Boolean,
        val accent: Int,
        val photoPath: String
    )

    private data class SizeSpec(
        val wDp: Int,
        val hDp: Int,
        val fontScale: Float,
        val textScale: Float,
        val effH: Float,
        val compact: Boolean
    ) {
        val aspect: Float
            get() = (wDp.toFloat() / max(1, hDp).toFloat()).coerceIn(0.65f, 3.0f)
    }

    private data class Palette(
        val dark: Boolean,
        val accent: Int,
        val accentText: Int,
        val accentEnd: Int,
        val onAccent: Int,
        val accentPillBg: Int,
        val trackColor: Int,
        val ink: Int,
        val secondary: Int,
        val muted: Int,
        val panelBg: Int,
        val divider: Int,
        val checkRing: Int,
        val coral: Int,
        val coralBg: Int,
        val emerald: Int,
        val emeraldBg: Int
    )

    private data class TodoItem(
        val raw: JSONObject,
        val id: String,
        val name: String,
        val place: String,
        val tag: String,
        val timeKind: String,
        val atMillis: Long,
        val timed: Boolean,
        val periodLabel: String,
        val done: Boolean,
        val date: LocalDate?,
        val dayOffset: Int,
        val hm: String,
        val ongoing: Boolean,
        val isOverdue: Boolean
    )

    private data class DayDensity(
        var pending: Int = 0,
        var overdue: Int = 0,
        var done: Int = 0
    ) {
        val level: Int
            get() = when {
                pending == 0 -> if (done > 0) 1 else 0
                pending == 1 -> 1
                pending <= 3 -> 2
                else -> 3
            }
    }

    fun render(
        c: Context,
        id: Int,
        kind: String,
        options: Bundle,
        items: List<JSONObject>
    ): RemoteViews {
        val normalizedKind = when (kind.trim().lowercase(Locale.ROOT)) {
            "wide" -> "wide"
            "large" -> "large"
            else -> "small"
        }
        val cfg = readConfig(c)
        val size = resolveSize(c, normalizedKind, options)
        val nowMillis = System.currentTimeMillis()
        val zone = ZoneId.systemDefault()
        val today = Instant.ofEpochMilli(nowMillis).atZone(zone).toLocalDate()
        if (kind == "study") return renderStudy(c,id,cfg,resolveSize(c,"wide",options),today,nowMillis)
        val active = prepareItems(items, nowMillis, today, zone)

        return when (normalizedKind) {
            "wide" -> renderWide(c, id, cfg, size, today, active)
            "large" -> renderLarge(c, id, cfg, size, today, active)
            else -> renderSmall(c, id, cfg, size, today, active)
        }
    }

    private fun readConfig(c: Context): WidgetConfig {
        val prefs = Store.prefs(c)
        val rawStyle = prefs.getString("widgetStyle", "glass")?.trim()?.lowercase(Locale.ROOT).orEmpty()
        val style = when (rawStyle) {
            "glass", "solid", "clear", "photo" -> rawStyle
            else -> "glass"
        }
        val opacity = prefs.getInt("widgetOpacity", DEFAULT_OPACITY).coerceIn(0, 100)
        val theme = prefs.getString("widgetTheme", "system")?.trim()?.lowercase(Locale.ROOT).orEmpty()
        val dark = when (theme) {
            "dark" -> true
            "light" -> false
            else -> (c.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
        val rawAccent = prefs.getInt("widgetAccent", DEFAULT_ACCENT)
        val accent = if (rawAccent == 0) {
            DEFAULT_ACCENT
        } else {
            (rawAccent and 0x00FFFFFF) or 0xFF000000.toInt()
        }
        val photoPath = prefs.getString("widgetPhoto", "")?.trim().orEmpty()
        return WidgetConfig(
            style = style,
            opacity = opacity,
            dark = dark,
            accent = accent,
            photoPath = photoPath
        )
    }

    private fun resolveSize(c: Context, kind: String, options: Bundle): SizeSpec {
        val defaultW = if (kind == "small") 110 else 300
        val defaultH = if (kind == "large") 250 else 110
        val isLandscape = c.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 0)
        val minH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
        val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        val wDp = (if (isLandscape && maxW > 0) maxW else minW).takeIf { it > 0 } ?: defaultW
        val hDp = (if (isLandscape && minH > 0) minH else maxH.takeIf { it > 0 } ?: minH)
            .takeIf { it > 0 } ?: defaultH
        val fontScale = c.resources.configuration.fontScale.coerceIn(0.85f, 1.50f)
        val textScale = fontScale.coerceIn(0.90f, 1.14f)
        val effH = hDp.toFloat() / max(1.0f, fontScale)
        val compact = when (kind) {
            "small" -> wDp < 136 || effH < 128f
            "wide" -> effH < 126f
            else -> effH < 272f
        }
        return SizeSpec(
            wDp = wDp,
            hDp = hDp,
            fontScale = fontScale,
            textScale = textScale,
            effH = effH,
            compact = compact
        )
    }

    private fun prepareItems(
        items: List<JSONObject>,
        nowMillis: Long,
        today: LocalDate,
        zone: ZoneId
    ): List<TodoItem> {
        val out = ArrayList<TodoItem>(items.size)
        for (raw in items) {
            val id = raw.optString("id").trim()
            if (id.isEmpty()) continue
            if (!raw.optBoolean("active", false) || raw.optBoolean("cancelled", false)) continue
            val atMillis = raw.optLong("at", 0L).takeIf { it > 0L } ?: 0L
            val timed = raw.optBoolean("timed", false) && atMillis > 0L
            val done = raw.optBoolean("done", false)
            val zdt = if (atMillis > 0L) Instant.ofEpochMilli(atMillis).atZone(zone) else null
            val date = zdt?.toLocalDate()
            val dayOffset = if (date != null) {
                ChronoUnit.DAYS.between(today, date).toInt()
            } else {
                Int.MAX_VALUE / 2
            }
            val hm = if (timed && zdt != null) {
                "${zdt.hour.toString().padStart(2, '0')}:${zdt.minute.toString().padStart(2, '0')}"
            } else {
                ""
            }
            val due = PrismWidgets.dueAt(raw)
            val ongoing = !done && timed && due > atMillis && nowMillis in atMillis..due
            val rangeLabel = if (due > atMillis) {
                val until = Instant.ofEpochMilli(due).atZone(zone)
                val endDay = when {
                    until.toLocalDate() == today && ongoing -> ""
                    until.toLocalDate() == date && nowMillis <= due -> ""
                    until.toLocalDate() == today.plusDays(1) && ongoing -> "明天 "
                    else -> "${until.monthValue}/${until.dayOfMonth} "
                }
                val end = "$endDay${until.hour.toString().padStart(2, '0')}:${until.minute.toString().padStart(2, '0')}"
                if (ongoing || nowMillis > due) end else "$hm–$end"
            } else hm
            val periodRaw = raw.optString("period").trim()
            val periodLabel = if (periodRaw.isNotEmpty()) periodRaw else "全天"
            val isOverdue = !done && atMillis > 0L && (if (timed) due < nowMillis else dayOffset < 0)
            val name = raw.optString("name").trim().ifEmpty { "未命名待办" }
            val placeRaw = raw.optString("place").trim()
            val place = if (placeRaw == "未指定地点") "" else placeRaw
            out.add(
                TodoItem(
                    raw = raw,
                    id = id,
                    name = name,
                    place = place,
                    tag = raw.optString("tag").trim(),
                    timeKind = raw.optString("timeKind", "unknown").trim(),
                    atMillis = atMillis,
                    timed = timed,
                    periodLabel = periodLabel,
                    done = done,
                    date = date,
                    dayOffset = dayOffset,
                    hm = rangeLabel,
                    ongoing = ongoing,
                    isOverdue = isOverdue
                )
            )
        }
        out.sortWith { a, b ->
            if (a.done != b.done) return@sortWith if (a.done) 1 else -1
            if (a.isOverdue != b.isOverdue) return@sortWith if (a.isOverdue) -1 else 1
            val aOrder = a.date?.let { it.year * 10000 + it.monthValue * 100 + it.dayOfMonth } ?: Int.MAX_VALUE
            val bOrder = b.date?.let { it.year * 10000 + it.monthValue * 100 + it.dayOfMonth } ?: Int.MAX_VALUE
            if (aOrder != bOrder) return@sortWith aOrder.compareTo(bOrder)
            if (a.timed != b.timed) return@sortWith if (a.timed) -1 else 1
            if (a.atMillis != b.atMillis) return@sortWith a.atMillis.compareTo(b.atMillis)
            val aDead = a.timeKind == "deadline"
            val bDead = b.timeKind == "deadline"
            if (aDead != bDead) return@sortWith if (aDead) -1 else 1
            a.name.compareTo(b.name)
        }
        return out
    }

    private fun buildPalette(cfg: WidgetConfig, usedPhoto: Boolean): Palette {
        val dark = cfg.dark
        val accent = cfg.accent
        val accentText = if (dark) ensureReadableDark(accent) else ensureReadableLight(accent)
        val accentEnd = shiftLuminance(accent, if (dark) 0.14f else 0.10f)
        val onAccent = if (luminance(accent) > 0.62f) 0xFF111827.toInt() else 0xFFFFFFFF.toInt()
        val isClear = cfg.style == "clear"
        val accentPillAlpha = when {
            usedPhoto -> if (dark) 62 else 44
            dark -> 48
            else -> 32
        }
        val panelBg = when {
            usedPhoto -> if (dark) withAlpha(0xFF0B101A.toInt(), 92) else withAlpha(0xFFFFFFFF.toInt(), 148)
            isClear -> if (dark) withAlpha(0xFF0D121D.toInt(), 86) else withAlpha(0xFFFFFFFF.toInt(), 126)
            dark -> withAlpha(0xFFFFFFFF.toInt(), 20)
            else -> withAlpha(0xFF0F172A.toInt(), 13)
        }
        return Palette(
            dark = dark,
            accent = accent,
            accentText = accentText,
            accentEnd = accentEnd,
            onAccent = onAccent,
            accentPillBg = withAlpha(accentText, accentPillAlpha),
            trackColor = if (dark) withAlpha(0xFFFFFFFF.toInt(), 36) else withAlpha(accent, 34),
            ink = if (dark) 0xFFF4F7FB.toInt() else 0xFF111827.toInt(),
            secondary = if (dark) 0xFFB8C4D8.toInt() else 0xFF4F5D73.toInt(),
            muted = if (dark) 0xFF8C9BB2.toInt() else 0xFF748297.toInt(),
            panelBg = panelBg,
            divider = if (dark) withAlpha(0xFFFFFFFF.toInt(), 26) else withAlpha(0xFF0F172A.toInt(), 20),
            checkRing = if (dark) 0xFF8A99B0.toInt() else 0xFF94A3B8.toInt(),
            coral = if (dark) 0xFFFF6B70.toInt() else 0xFFDF3E42.toInt(),
            coralBg = withAlpha(if (dark) 0xFFFF6B70.toInt() else 0xFFDF3E42.toInt(), if (dark) 52 else 32),
            emerald = if (dark) 0xFF34D399.toInt() else 0xFF0F9D6E.toInt(),
            emeraldBg = withAlpha(if (dark) 0xFF34D399.toInt() else 0xFF0F9D6E.toInt(), if (dark) 48 else 30)
        )
    }

    private fun applySurface(
        rv: RemoteViews,
        cfg: WidgetConfig,
        size: SizeSpec
    ): Boolean {
        val photoBmp = if (cfg.style == "photo") loadBoundedPhoto(cfg.photoPath, size) else null
        if (photoBmp != null) {
            rv.setViewVisibility(R.id.widget_bg_border, View.VISIBLE)
            rv.setViewVisibility(R.id.widget_bg_surface, View.GONE)
            rv.setViewVisibility(R.id.widget_bg_photo, View.VISIBLE)
            rv.setImageViewBitmap(R.id.widget_bg_photo, photoBmp)
            rv.setInt(R.id.widget_bg_photo,"setImageAlpha",cfg.opacity*255/100)
            rv.setInt(R.id.widget_bg_scrim,"setImageAlpha",cfg.opacity*255/100)
            rv.setViewVisibility(R.id.widget_bg_scrim, View.VISIBLE)
            rv.setImageViewBitmap(R.id.widget_bg_scrim, createPhotoScrimBitmap(cfg.dark, cfg.opacity))
            rv.setImageViewResource(R.id.widget_bg_border, R.drawable.widget_rim_photo)
            return true
        }
        val effectiveStyle = if (cfg.style == "photo") "glass" else cfg.style
        rv.setViewVisibility(R.id.widget_bg_border, if (cfg.opacity == 0 || effectiveStyle=="clear") View.GONE else View.VISIBLE)
        rv.setViewVisibility(R.id.widget_bg_photo, View.GONE)
        rv.setViewVisibility(R.id.widget_bg_scrim, View.GONE)
        rv.setViewVisibility(R.id.widget_bg_surface, View.VISIBLE)
        rv.setImageViewBitmap(
            R.id.widget_bg_surface,
            createSurfaceBitmap(effectiveStyle, cfg.dark, cfg.opacity, cfg.accent)
        )
        val rimRes = when (effectiveStyle) {
            "solid" -> if (cfg.dark) R.drawable.widget_rim_solid_dark else R.drawable.widget_rim_solid_light
            "clear" -> if (cfg.dark) R.drawable.widget_rim_clear_dark else R.drawable.widget_rim_clear_light
            else -> if (cfg.dark) R.drawable.widget_rim_glass_dark else R.drawable.widget_rim_glass_light
        }
        rv.setInt(R.id.widget_bg_surface,"setImageAlpha",(cfg.opacity*255/88).coerceIn(0,255))
        rv.setImageViewResource(R.id.widget_bg_border, rimRes)
        return false
    }

    // =========================================================================
    // Small Widget (2x2 今日概览)
    // =========================================================================

    private fun renderSmall(
        c: Context,
        id: Int,
        cfg: WidgetConfig,
        size: SizeSpec,
        today: LocalDate,
        active: List<TodoItem>
    ): RemoteViews {
        val rv = RemoteViews(c.packageName, R.layout.widget_small)
        val usedPhoto = applySurface(rv, cfg, size)
        val p = buildPalette(cfg, usedPhoto)

        rv.setOnClickPendingIntent(android.R.id.background, PrismWidgets.launch(c, id, "home"))

        val padPx = dpToPx(c, if (size.hDp < 127) 7 else if (size.compact) 10 else 13)
        rv.setViewPadding(R.id.widget_root_content, padPx, padPx, padPx, padPx)

        val dowChar = WEEK_CHARS[today.dayOfWeek.value - 1]
        val dateText = if (size.wDp < 126) {
            "${today.monthValue}/${today.dayOfMonth}"
        } else {
            "${today.monthValue}月${today.dayOfMonth}日 · 周$dowChar"
        }
        rv.setTextViewText(R.id.widget_small_date, dateText)
        rv.setTextColor(R.id.widget_small_date, p.secondary)
        setSp(rv, R.id.widget_small_date, if (size.compact) 10.5f else 11.5f, size.textScale)

        val pending = active.filter { !it.done }
        val overdue = pending.filter { it.isOverdue }
        val todayAll = active.filter { it.ongoing || (it.atMillis > 0L && it.dayOffset == 0) }
        val todayPending = todayAll.filter { !it.done }
        val todayDone = todayAll.filter { it.done }
        val doneAll = active.count { it.done }

        val heroCount: Int
        val heroLabel: String
        val heroColor: Int
        val ratio: Float
        val progressText: String
        val useEmeraldBar: Boolean

        when {
            todayPending.isNotEmpty() -> {
                heroCount = todayPending.size
                heroLabel = "今日待办"
                heroColor = p.ink
                ratio = if (todayAll.isNotEmpty()) todayDone.size.toFloat() / todayAll.size.toFloat() else 0f
                progressText = "${todayDone.size}/${todayAll.size}"
                useEmeraldBar = false
            }
            overdue.isNotEmpty() -> {
                heroCount = overdue.size
                heroLabel = "逾期待办"
                heroColor = p.coral
                val denom = todayDone.size + overdue.size
                ratio = if (denom > 0) todayDone.size.toFloat() / denom.toFloat() else 0f
                progressText = if (todayDone.isNotEmpty()) "${todayDone.size}/$denom" else "待处理"
                useEmeraldBar = false
            }
            todayDone.isNotEmpty() -> {
                heroCount = 0
                heroLabel = "今日已清"
                heroColor = p.emerald
                ratio = 1f
                progressText = "${todayDone.size}/${todayAll.size}"
                useEmeraldBar = true
            }
            pending.isNotEmpty() -> {
                val soonCount = pending.count { it.dayOffset in 0..7 }
                heroCount = if (soonCount > 0) soonCount else pending.size
                heroLabel = if (soonCount > 0) "近期待办" else "全部待办"
                heroColor = p.ink
                ratio = if (active.isNotEmpty()) doneAll.toFloat() / active.size.toFloat() else 0f
                progressText = "${(ratio * 100f).roundToInt()}%"
                useEmeraldBar = false
            }
            else -> {
                heroCount = 0
                heroLabel = "暂无待办"
                heroColor = p.ink
                ratio = if (doneAll > 0) 1f else 0f
                progressText = if (doneAll > 0) "已完成 $doneAll" else ""
                useEmeraldBar = doneAll > 0
            }
        }

        // Top-right badge: overdue priority, otherwise completion badge if all today done
        when {
            overdue.isNotEmpty() -> {
                rv.setViewVisibility(R.id.widget_small_badge_wrap, View.VISIBLE)
                tintImage(rv, R.id.widget_small_badge_bg, p.coralBg)
                rv.setTextViewText(R.id.widget_small_badge, "${overdue.size} 逾期")
                rv.setTextColor(R.id.widget_small_badge, p.coral)
                setSp(rv, R.id.widget_small_badge, 9.5f, size.textScale)
            }
            todayAll.isNotEmpty() && todayPending.isEmpty() -> {
                rv.setViewVisibility(R.id.widget_small_badge_wrap, View.VISIBLE)
                tintImage(rv, R.id.widget_small_badge_bg, p.emeraldBg)
                rv.setTextViewText(R.id.widget_small_badge, "已完成")
                rv.setTextColor(R.id.widget_small_badge, p.emerald)
                setSp(rv, R.id.widget_small_badge, 9.5f, size.textScale)
            }
            else -> {
                rv.setViewVisibility(R.id.widget_small_badge_wrap, View.GONE)
            }
        }

        rv.setTextViewText(R.id.widget_small_count, heroCount.toString())
        rv.setTextColor(R.id.widget_small_count, heroColor)
        setSp(rv, R.id.widget_small_count, if (size.hDp < 127) 20f else if (size.compact) 25f else 31f, size.textScale)

        rv.setTextViewText(R.id.widget_small_count_label, heroLabel)
        rv.setTextColor(R.id.widget_small_count_label, p.secondary)
        setSp(rv, R.id.widget_small_count_label, if (size.compact) 10.5f else 11.5f, size.textScale)

        if (progressText.isNotEmpty() && size.wDp >= 132) {
            rv.setViewVisibility(R.id.widget_small_progress_text, View.VISIBLE)
            rv.setTextViewText(R.id.widget_small_progress_text, progressText)
            rv.setTextColor(
                R.id.widget_small_progress_text,
                when {
                    useEmeraldBar -> p.emerald
                    overdue.isNotEmpty() && todayPending.isEmpty() -> p.coral
                    else -> p.accentText
                }
            )
            setSp(rv, R.id.widget_small_progress_text, 10.5f, size.textScale)
        } else {
            rv.setViewVisibility(R.id.widget_small_progress_text, View.GONE)
        }

        val barStart = if (useEmeraldBar) p.emerald else p.accent
        val barEnd = if (useEmeraldBar) shiftLuminance(p.emerald, 0.10f) else p.accentEnd
        rv.setImageViewBitmap(
            R.id.widget_progress_bar,
            createProgressBitmap(ratio, p.trackColor, barStart, barEnd)
        )

        val next = pending.firstOrNull { it.ongoing } ?: pending.firstOrNull()
        if (next != null) {
            rv.setViewVisibility(R.id.widget_small_next_wrap, View.VISIBLE)
            rv.setViewVisibility(R.id.widget_small_empty_wrap, View.GONE)
            tintImage(rv, R.id.widget_small_next_bg, p.panelBg)
            val dotColor = if (next.isOverdue) p.coral else tagColor(next.tag, p)
            tintImage(rv, R.id.widget_small_next_dot, dotColor)
            rv.setTextViewText(R.id.widget_small_next_title, next.name)
            rv.setTextColor(R.id.widget_small_next_title, p.ink)
            setSp(rv, R.id.widget_small_next_title, if (size.compact) 11f else 11.5f, size.textScale)

            val meta = formatSmallNextMeta(next)
            rv.setTextViewText(R.id.widget_small_next_meta, meta)
            rv.setTextColor(R.id.widget_small_next_meta, if (next.isOverdue) p.coral else p.muted)
            setSp(rv, R.id.widget_small_next_meta, 9.5f, size.textScale)

            if(size.hDp < 128) rv.setViewVisibility(R.id.widget_small_next_meta, View.GONE)
            val nextPadH = dpToPx(c, if (size.compact) 7 else 8)
            val nextPadV = dpToPx(c, if (size.hDp < 127) 3 else if (size.compact) 5 else 6)
            rv.setViewPadding(R.id.widget_small_next_body, nextPadH, nextPadV, nextPadH, nextPadV)

            rv.setOnClickPendingIntent(
                R.id.widget_small_next_wrap,
                PrismWidgets.launch(c, id, "home", next.id)
            )
            rv.setContentDescription(R.id.widget_small_next_wrap, "${next.name}，$meta")
        } else {
            rv.setViewVisibility(R.id.widget_small_next_wrap, View.GONE)
            rv.setViewVisibility(R.id.widget_small_empty_wrap, View.VISIBLE)
            tintImage(rv, R.id.widget_small_empty_bg, p.panelBg)
            tintImage(rv, R.id.widget_small_empty_icon, if (todayDone.isNotEmpty() || doneAll > 0) p.emerald else p.accentText)
            val emptyTitle = if (todayDone.isNotEmpty()) "今日全部完成" else c.getString(R.string.widget_empty_small_title)
            val emptySub = if (todayDone.isNotEmpty()) {
                "共完成 ${todayDone.size} 项安排"
            } else {
                c.getString(R.string.widget_empty_small_sub)
            }
            rv.setTextViewText(R.id.widget_small_empty_title, emptyTitle)
            rv.setTextColor(R.id.widget_small_empty_title, p.ink)
            setSp(rv, R.id.widget_small_empty_title, if (size.compact) 11f else 11.5f, size.textScale)
            rv.setTextViewText(R.id.widget_small_empty_sub, emptySub)
            rv.setTextColor(R.id.widget_small_empty_sub, p.muted)
            setSp(rv, R.id.widget_small_empty_sub, 9.5f, size.textScale)
            rv.setOnClickPendingIntent(R.id.widget_small_empty_wrap, PrismWidgets.launch(c, id, "home"))
        }

        return rv
    }

    // =========================================================================
    // Wide Widget (4x2 近期待办)
    // =========================================================================

    private fun renderStudy(c: Context, id: Int, cfg: WidgetConfig, size: SizeSpec,
                            today: LocalDate, now: Long): RemoteViews {
        val rv = RemoteViews(c.packageName,R.layout.widget_study)
        val colors = buildPalette(cfg,applySurface(rv,cfg,size))
        val term = CourseSchedule.selected(c)
        val todayRows = term?.let { CourseSchedule.lessons(it,today) }.orEmpty()
        val remaining = todayRows.filter { it.end > now }
        val next = remaining.firstOrNull()
        val week = term?.let { CourseSchedule.week(it,today) }
        val heading = when {
            term == null -> "今日课表"
            week == null || week !in 1..term.getInt("weeks") -> "今日课表 · 学期外"
            else -> "第 $week 周  ·  周${WEEK_CHARS[today.dayOfWeek.value-1]}  ·  还剩 ${remaining.size} 节"
        }
        val title = when {
            term == null -> "点此新建学期"
            next == null -> if (todayRows.isEmpty()) "今天没有课" else "今天的课程已结束"
            next.start <= now -> "上课中 · ${next.name}"
            else -> "下一节 · ${next.name}"
        }
        val detail = if (next == null) "打开完整课表  ›" else buildString {
            append("${next.from}–${next.to}  ${next.place}")
            remaining.getOrNull(1)?.let { append("\n${it.from}  ${it.name}  ${it.place}") }
        }
        rv.setTextViewText(R.id.study_header,heading)
        rv.setTextViewText(R.id.study_next,title)
        rv.setTextViewText(R.id.study_detail,detail)
        rv.setTextColor(R.id.study_header,colors.accentText)
        rv.setTextColor(R.id.study_next,colors.ink)
        rv.setTextColor(R.id.study_detail,colors.secondary)
        rv.setInt(R.id.study_detail,"setMaxLines",if(size.effH < 119) 1 else 2)
        rv.setOnClickPendingIntent(android.R.id.background,PrismWidgets.launch(c,id,"study"))
        return rv
    }

    private fun renderWide(
        c: Context,
        id: Int,
        cfg: WidgetConfig,
        size: SizeSpec,
        today: LocalDate,
        active: List<TodoItem>
    ): RemoteViews {
        val rv = RemoteViews(c.packageName, R.layout.widget_wide)
        val usedPhoto = applySurface(rv, cfg, size)
        val p = buildPalette(cfg, usedPhoto)

        rv.setOnClickPendingIntent(android.R.id.background, PrismWidgets.launch(c, id, "home"))

        val padH = dpToPx(c, if (size.compact) 11 else 14)
        val padV = dpToPx(c, if (size.compact) 8 else 11)
        rv.setViewPadding(R.id.widget_root_content, padH, padV, padH, padV)

        tintImage(rv, R.id.widget_wide_accent_bar, p.accent)
        rv.setTextColor(R.id.widget_wide_title, p.ink)
        setSp(rv, R.id.widget_wide_title, if (size.compact) 13f else 14f, size.textScale)

        // Add button
        tintImage(rv, R.id.widget_add_bg, p.accentPillBg)
        tintImage(rv, R.id.widget_add_icon, p.accentText)
        rv.setOnClickPendingIntent(R.id.widget_add_btn, PrismWidgets.launch(c, id, "add"))

        val pending = active.filter { !it.done }
        val overdueCount = pending.count { it.isOverdue }
        val todayDoneCount = active.count { it.done && it.atMillis > 0L && it.dayOffset == 0 }
        val dowChar = WEEK_CHARS[today.dayOfWeek.value - 1]

        val summary = when {
            overdueCount > 0 -> "$overdueCount 逾期 · 共 ${pending.size} 项"
            pending.isNotEmpty() -> "${today.monthValue}月${today.dayOfMonth}日 周$dowChar · 共 ${pending.size} 项"
            todayDoneCount > 0 -> "今日已完成 $todayDoneCount 项"
            else -> "${today.monthValue}月${today.dayOfMonth}日 周$dowChar"
        }
        rv.setTextViewText(R.id.widget_wide_summary, summary)
        rv.setTextColor(R.id.widget_wide_summary, if (overdueCount > 0) p.coral else p.secondary)
        setSp(rv, R.id.widget_wide_summary, 10.5f, size.textScale)

        if (pending.isEmpty()) {
            rv.setViewVisibility(R.id.widget_wide_list, View.GONE)
            rv.setViewVisibility(R.id.widget_wide_empty_wrap, View.VISIBLE)
            tintImage(rv, R.id.widget_wide_empty_bg, p.panelBg)
            tintImage(rv, R.id.widget_wide_empty_icon, if (todayDoneCount > 0) p.emerald else p.accentText)
            val emptyTitle = if (todayDoneCount > 0) "今日安排已全部完成" else c.getString(R.string.widget_empty_wide_title)
            val emptySub = if (todayDoneCount > 0) {
                "已完成 $todayDoneCount 项 · 点右上角 + 添加新待办"
            } else {
                c.getString(R.string.widget_empty_wide_sub)
            }
            rv.setTextViewText(R.id.widget_wide_empty_title, emptyTitle)
            rv.setTextColor(R.id.widget_wide_empty_title, p.ink)
            setSp(rv, R.id.widget_wide_empty_title, 12.5f, size.textScale)
            rv.setTextViewText(R.id.widget_wide_empty_sub, emptySub)
            rv.setTextColor(R.id.widget_wide_empty_sub, p.muted)
            setSp(rv, R.id.widget_wide_empty_sub, 10.5f, size.textScale)
        } else {
            rv.setViewVisibility(R.id.widget_wide_list, View.VISIBLE)
            rv.setViewVisibility(R.id.widget_wide_empty_wrap, View.GONE)
            bindTaskRows(
                c = c,
                id = id,
                rv = rv,
                slots = WIDE_ROWS,
                tasks = pending,
                maxRows = 3,
                p = p,
                size = size,
                rowPadV = 0
            )
        }

        return rv
    }

    // =========================================================================
    // Large Widget (4x4 校园日程)
    // =========================================================================

    private fun renderLarge(
        c: Context,
        id: Int,
        cfg: WidgetConfig,
        size: SizeSpec,
        today: LocalDate,
        active: List<TodoItem>
    ): RemoteViews {
        val rv = RemoteViews(c.packageName, R.layout.widget_large)
        val usedPhoto = applySurface(rv, cfg, size)
        val p = buildPalette(cfg, usedPhoto)

        rv.setOnClickPendingIntent(android.R.id.background, PrismWidgets.launch(c, id, "home"))

        val padH = dpToPx(c, if (size.compact) 12 else 14)
        val padV = dpToPx(c, if (size.hDp < 260) 7 else if (size.compact) 9 else 12)
        rv.setViewPadding(R.id.widget_root_content, padH, padV, padH, padV)

        // Header
        tintImage(rv, R.id.widget_large_accent_bar, p.accent)
        rv.setTextColor(R.id.widget_large_title, p.ink)
        setSp(rv, R.id.widget_large_title, if (size.compact) 13.5f else 14.5f, size.textScale)

        val dowChar = WEEK_CHARS[today.dayOfWeek.value - 1]
        rv.setTextViewText(R.id.widget_large_date, "${today.monthValue}月${today.dayOfMonth}日 周$dowChar")
        rv.setTextColor(R.id.widget_large_date, p.secondary)
        setSp(rv, R.id.widget_large_date, 10.5f, size.textScale)

        // Add button
        tintImage(rv, R.id.widget_add_bg, p.accentPillBg)
        tintImage(rv, R.id.widget_add_icon, p.accentText)
        rv.setOnClickPendingIntent(R.id.widget_add_btn, PrismWidgets.launch(c, id, "add"))

        // Progress metrics
        val pending = active.filter { !it.done }
        val overdueCount = pending.count { it.isOverdue }
        val todayAll = active.filter { it.ongoing || (it.atMillis > 0L && it.dayOffset == 0) }
        val todayDone = todayAll.count { it.done }
        val monday = today.with(DayOfWeek.MONDAY)
        val sunday = monday.plusDays(6)
        val weekAll = active.filter { it.ongoing || (it.date != null && !it.date.isBefore(monday) && !it.date.isAfter(sunday)) }
        val weekDone = weekAll.count { it.done }
        val doneAll = active.count { it.done }

        val progText: String
        val progRatio: Float
        val progColor: Int
        val progBg: Int
        val barStart: Int
        val barEnd: Int

        when {
            todayAll.isNotEmpty() -> {
                progRatio = todayDone.toFloat() / todayAll.size.toFloat()
                val allTodayDone = todayDone == todayAll.size
                progText = if (overdueCount > 0 && allTodayDone) {
                    "$overdueCount 逾期"
                } else {
                    "今日 $todayDone/${todayAll.size}"
                }
                progColor = when {
                    overdueCount > 0 && allTodayDone -> p.coral
                    allTodayDone -> p.emerald
                    else -> p.accentText
                }
                progBg = when {
                    overdueCount > 0 && allTodayDone -> p.coralBg
                    allTodayDone -> p.emeraldBg
                    else -> p.accentPillBg
                }
                barStart = if (allTodayDone) p.emerald else p.accent
                barEnd = if (allTodayDone) shiftLuminance(p.emerald, 0.10f) else p.accentEnd
            }
            weekAll.isNotEmpty() -> {
                progRatio = weekDone.toFloat() / weekAll.size.toFloat()
                val allWeekDone = weekDone == weekAll.size
                progText = "本周 $weekDone/${weekAll.size}"
                progColor = if (allWeekDone) p.emerald else p.accentText
                progBg = if (allWeekDone) p.emeraldBg else p.accentPillBg
                barStart = if (allWeekDone) p.emerald else p.accent
                barEnd = if (allWeekDone) shiftLuminance(p.emerald, 0.10f) else p.accentEnd
            }
            active.isNotEmpty() -> {
                progRatio = doneAll.toFloat() / active.size.toFloat()
                progText = "${(progRatio * 100f).roundToInt()}%"
                progColor = if (doneAll == active.size) p.emerald else p.accentText
                progBg = if (doneAll == active.size) p.emeraldBg else p.accentPillBg
                barStart = if (doneAll == active.size) p.emerald else p.accent
                barEnd = if (doneAll == active.size) shiftLuminance(p.emerald, 0.10f) else p.accentEnd
            }
            else -> {
                progRatio = 0f
                progText = "空闲"
                progColor = p.muted
                progBg = p.panelBg
                barStart = p.accent
                barEnd = p.accentEnd
            }
        }

        tintImage(rv, R.id.widget_large_prog_bg, progBg)
        rv.setTextViewText(R.id.widget_large_prog_text, progText)
        rv.setTextColor(R.id.widget_large_prog_text, progColor)
        setSp(rv, R.id.widget_large_prog_text, 10f, size.textScale)

        rv.setImageViewBitmap(
            R.id.widget_progress_bar,
            createProgressBitmap(progRatio, p.trackColor, barStart, barEnd)
        )

        // Compact 7-day week strip (Monday..Sunday) with density dots & today marker
        tintImage(rv, R.id.widget_week_bg, p.panelBg)
        val densities = Array(7) { DayDensity() }
        for (item in active) {
            val d = item.date ?: continue
            val idx = ChronoUnit.DAYS.between(monday, d).toInt()
            if (idx !in 0..6) continue
            val cell = densities[idx]
            if (item.done) {
                cell.done++
            } else {
                cell.pending++
                if (item.isOverdue) cell.overdue++
            }
        }

        for (i in 0 until 7) {
            val dayDate = monday.plusDays(i.toLong())
            val isToday = dayDate == today
            val col = DAY_COLS[i]
            val density = densities[i]

            if (isToday) {
                rv.setViewVisibility(col.bg, View.VISIBLE)
                tintImage(rv, col.bg, p.accent)
            } else {
                rv.setViewVisibility(col.bg, View.INVISIBLE)
            }

            rv.setTextViewText(col.dow, if (isToday) "今" else WEEK_CHARS[i].toString())
            rv.setTextColor(col.dow, if (isToday) p.onAccent else p.muted)
            setSp(rv, col.dow, 9.5f, size.textScale)

            rv.setTextViewText(col.num, dayDate.dayOfMonth.toString())
            rv.setTextColor(col.num, if (isToday) p.onAccent else p.ink)
            setSp(rv, col.num, if (size.compact) 11.5f else 12.5f, size.textScale)

            val level = density.level
            val dotColor = when {
                isToday -> withAlpha(p.onAccent, if (density.pending > 0) 240 else 165)
                density.overdue > 0 -> p.coral
                density.pending > 0 -> p.accentText
                else -> p.emerald
            }
            for (dIdx in 0 until 3) {
                val dotId = col.dots[dIdx]
                if (dIdx < level) {
                    rv.setViewVisibility(dotId, View.VISIBLE)
                    tintImage(rv, dotId, dotColor)
                } else {
                    rv.setViewVisibility(dotId, View.GONE)
                }
            }
        }

        // Responsive row limit (4..6 upcoming rows)
        val rowLimit = when {
            size.hDp >= 350 -> 6
            size.hDp >= 293 -> 5
            size.hDp >= 245 -> 4
            size.hDp >= 215 -> 3
            else -> 2
        }

        // Section caption
        val secLabel = if (overdueCount > 0) "近期安排 · $overdueCount 项逾期" else "近期安排"
        rv.setTextViewText(R.id.widget_large_sec_label, secLabel)
        rv.setTextColor(R.id.widget_large_sec_label, if (overdueCount > 0) p.coral else p.secondary)
        setSp(rv, R.id.widget_large_sec_label, 10.5f, size.textScale)

        if (pending.size > rowLimit) {
            rv.setViewVisibility(R.id.widget_large_sec_more, View.VISIBLE)
            rv.setTextViewText(R.id.widget_large_sec_more, "还有 ${pending.size - rowLimit} 项")
            rv.setTextColor(R.id.widget_large_sec_more, p.muted)
            setSp(rv, R.id.widget_large_sec_more, 10f, size.textScale)
        } else if (pending.isNotEmpty()) {
            rv.setViewVisibility(R.id.widget_large_sec_more, View.VISIBLE)
            rv.setTextViewText(R.id.widget_large_sec_more, "共 ${pending.size} 项")
            rv.setTextColor(R.id.widget_large_sec_more, p.muted)
            setSp(rv, R.id.widget_large_sec_more, 10f, size.textScale)
        } else {
            rv.setViewVisibility(R.id.widget_large_sec_more, View.GONE)
        }

        if (pending.isEmpty()) {
            rv.setViewVisibility(R.id.widget_large_list, View.GONE)
            rv.setViewVisibility(R.id.widget_large_empty_wrap, View.VISIBLE)
            tintImage(rv, R.id.widget_large_empty_bg, p.panelBg)
            tintImage(rv, R.id.widget_large_empty_icon, if (doneAll > 0) p.emerald else p.accentText)
            val emptyTitle = if (todayDone > 0) "今日日程已全部完成" else c.getString(R.string.widget_empty_large_title)
            val emptySub = if (todayDone > 0) {
                "今日完成 $todayDone 项 · 点右上角 + 记录新安排"
            } else {
                c.getString(R.string.widget_empty_large_sub)
            }
            rv.setTextViewText(R.id.widget_large_empty_title, emptyTitle)
            rv.setTextColor(R.id.widget_large_empty_title, p.ink)
            setSp(rv, R.id.widget_large_empty_title, 13f, size.textScale)
            rv.setTextViewText(R.id.widget_large_empty_sub, emptySub)
            rv.setTextColor(R.id.widget_large_empty_sub, p.muted)
            setSp(rv, R.id.widget_large_empty_sub, 11f, size.textScale)
        } else {
            rv.setViewVisibility(R.id.widget_large_list, View.VISIBLE)
            rv.setViewVisibility(R.id.widget_large_empty_wrap, View.GONE)
            val rowPadV = dpToPx(c, if (size.hDp < 280) 1 else 2)
            bindTaskRows(
                c = c,
                id = id,
                rv = rv,
                slots = LARGE_ROWS,
                tasks = pending,
                maxRows = rowLimit,
                p = p,
                size = size,
                rowPadV = rowPadV
            )
        }

        return rv
    }

    // =========================================================================
    // Shared Actionable Row Binding
    // =========================================================================

    private fun bindTaskRows(
        c: Context,
        id: Int,
        rv: RemoteViews,
        slots: Array<RowIds>,
        tasks: List<TodoItem>,
        maxRows: Int,
        p: Palette,
        size: SizeSpec,
        rowPadV: Int
    ) {
        val visibleCount = min(min(slots.size, maxRows), tasks.size)
        val titleSizeSp = if (size.compact) 11.8f else if (size.hDp >= 175) 14f else 12.5f
        val metaSizeSp = if (size.compact) 9.8f else if (size.hDp >= 175) 11.5f else 10.5f

        for (i in slots.indices) {
            val slot = slots[i]
            if (i >= visibleCount) {
                rv.setViewVisibility(slot.row, View.GONE)
                if (slot.div != 0) rv.setViewVisibility(slot.div, View.GONE)
                continue
            }
            val task = tasks[i]
            rv.setViewVisibility(slot.row, View.VISIBLE)
            if (rowPadV > 0) {
                rv.setViewPadding(slot.row, 0, rowPadV, 0, rowPadV)
            }
            if (slot.div != 0) {
                rv.setViewVisibility(slot.div, View.VISIBLE)
                tintImage(rv, slot.div, p.divider)
            }

            // Completion button ONLY for unchecked items
            if (!task.done) {
                rv.setViewVisibility(slot.check, View.VISIBLE)
                tintImage(rv, slot.checkIcon, if (task.isOverdue) p.coral else p.checkRing)
                rv.setOnClickPendingIntent(slot.check, PrismWidgets.complete(c, id, task.raw))
                rv.setContentDescription(slot.check, "完成：${task.name}")
            } else {
                rv.setViewVisibility(slot.check, View.INVISIBLE)
            }

            // Tag accent bar
            tintImage(rv, slot.tag, tagColor(task.tag, p))

            // Title -> opens task detail
            rv.setTextViewText(slot.title, task.name)
            rv.setTextColor(slot.title, p.ink)
            setSp(rv, slot.title, titleSizeSp, size.textScale)
            rv.setOnClickPendingIntent(slot.tap, PrismWidgets.launch(c, id, "home", task.id))

            // Date / Overdue badge
            val metaText = formatRowMeta(task)
            rv.setTextViewText(slot.meta, metaText)
            setSp(rv, slot.meta, metaSizeSp, size.textScale)
            val pillPadH = dpToPx(c, 6)
            val pillPadV = dpToPx(c, 2)
            when {
                task.isOverdue -> {
                    rv.setViewVisibility(slot.metaBg, View.VISIBLE)
                    tintImage(rv, slot.metaBg, p.coralBg)
                    rv.setTextColor(slot.meta, p.coral)
                    rv.setViewPadding(slot.meta, pillPadH, pillPadV, pillPadH, pillPadV)
                }
                task.ongoing || task.dayOffset == 0 -> {
                    rv.setViewVisibility(slot.metaBg, View.VISIBLE)
                    tintImage(rv, slot.metaBg, p.accentPillBg)
                    rv.setTextColor(slot.meta, p.accentText)
                    rv.setViewPadding(slot.meta, pillPadH, pillPadV, pillPadH, pillPadV)
                }
                else -> {
                    rv.setViewVisibility(slot.metaBg, View.GONE)
                    rv.setTextColor(slot.meta, p.muted)
                    rv.setViewPadding(slot.meta, 0, 0, 0, 0)
                }
            }
        }
    }

    // =========================================================================
    // Date / Time & Tag Formatting
    // =========================================================================

    private fun formatRowMeta(task: TodoItem): String {
        val date = task.date ?: return "待定"
        if (task.ongoing) return "进行中 · ${task.hm} 结束"
        if (task.isOverdue) {
            if (PrismWidgets.dueAt(task.raw)>task.atMillis) return "逾期 · ${task.hm}"
            return when {
                task.dayOffset == 0 && task.hm.isNotEmpty() -> "逾期 ${task.hm}"
                task.dayOffset == -1 -> "逾期 · 昨日"
                else -> "逾期 · ${date.monthValue}/${date.dayOfMonth}"
            }
        }
        return when {
            task.dayOffset == 0 -> if (task.timed) "今天 ${task.hm}" else "今天 ${task.periodLabel}"
            task.dayOffset == 1 -> if (task.timed) "明天 ${task.hm}" else "明天"
            task.dayOffset == 2 -> if (task.timed) "后天 ${task.hm}" else "后天"
            task.dayOffset in 3..6 -> {
                val w = "周${WEEK_CHARS[date.dayOfWeek.value - 1]}"
                if (task.timed) "$w ${task.hm}" else w
            }
            else -> {
                val md = "${date.monthValue}/${date.dayOfMonth}"
                if (task.timed) "$md ${task.hm}" else md
            }
        }
    }

    private fun formatSmallNextMeta(task: TodoItem): String {
        val base = formatRowMeta(task)
        return if (task.place.isNotEmpty()) "$base · ${task.place}" else base
    }

    private fun tagColor(tag: String, p: Palette): Int = when (tag) {
        "事务通知" -> if (p.dark) 0xFF2CC4A0.toInt() else 0xFF008869.toInt()
        "学院讲座" -> if (p.dark) 0xFF8C89FF.toInt() else 0xFF5754CC.toInt()
        "课程考试" -> if (p.dark) 0xFFFF7A66.toInt() else 0xFFD8503C.toInt()
        "活动竞赛" -> if (p.dark) 0xFFF0A944.toInt() else 0xFFB06A0C.toInt()
        "评奖评优" -> if (p.dark) 0xFFD484DF.toInt() else 0xFFA14CAC.toInt()
        else -> p.accentText
    }

    // =========================================================================
    // Graphics: Bounded Photo, Restrained Glass Surface, Scrim, Progress Pill
    // =========================================================================

    private fun loadBoundedPhoto(path: String, size: SizeSpec): Bitmap? {
        if (path.isBlank()) return null
        return runCatching {
            val file = File(path)
            if (!file.isFile || !file.canRead()) return null
            val len = file.length()
            if (len <= 0L || len > MAX_PHOTO_BYTES) return null

            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            val rawW = bounds.outWidth
            val rawH = bounds.outHeight
            if (rawW !in 1..40000 || rawH !in 1..40000) return null

            val rotation = runCatching {
                when (ExifInterface(path).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL
                )) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                    else -> 0f
                }
            }.getOrDefault(0f)

            val aspect = size.aspect
            val targetW = sqrt(MAX_PHOTO_PIXELS.toFloat() * aspect).roundToInt().coerceIn(140, 360)
            val targetH = (targetW.toFloat() / aspect).roundToInt().coerceIn(110, 320)

            val rotated = rotation == 90f || rotation == 270f
            val orientW = if (rotated) rawH else rawW
            val orientH = if (rotated) rawW else rawH

            var sample = 1
            while ((orientW / (sample * 2)) >= targetW && (orientH / (sample * 2)) >= targetH) {
                sample *= 2
            }

            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            val decoded = BitmapFactory.decodeFile(path, decodeOpts) ?: return null
            try {
                val out = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.RGB_565)
                val canvas = Canvas(out)
                val srcW = decoded.width.toFloat()
                val srcH = decoded.height.toFloat()
                val effW = if (rotated) srcH else srcW
                val effH = if (rotated) srcW else srcH
                val scale = max(targetW.toFloat() / max(1f, effW), targetH.toFloat() / max(1f, effH))

                val matrix = Matrix().apply {
                    postTranslate(-srcW * 0.5f, -srcH * 0.5f)
                    if (rotation != 0f) postRotate(rotation)
                    postScale(scale, scale)
                    postTranslate(targetW * 0.5f, targetH * 0.5f)
                }
                val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                canvas.drawBitmap(decoded, matrix, paint)
                out
            } finally {
                decoded.recycle()
            }
        }.getOrNull()
    }

    private fun createSurfaceBitmap(
        style: String,
        dark: Boolean,
        opacity: Int,
        accent: Int
    ): Bitmap {
        val w = 96
        val h = 96
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val t = opacity.coerceIn(0, 100) / 100f

        when (style) {
            "solid" -> {
                val alpha = lerpInt(115, 255, t)
                val cStart = if (dark) {
                    blendColor(0xFF1A202D.toInt(), accent, 0.03f)
                } else {
                    blendColor(0xFFFFFFFF.toInt(), accent, 0.015f)
                }
                val cEnd = if (dark) {
                    blendColor(0xFF121620.toInt(), accent, 0.02f)
                } else {
                    blendColor(0xFFF3F6FC.toInt(), accent, 0.035f)
                }
                paint.shader = LinearGradient(
                    0f, 0f, 0f, h.toFloat(),
                    withAlpha(cStart, alpha),
                    withAlpha(cEnd, alpha),
                    Shader.TileMode.CLAMP
                )
                canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), paint)
            }
            "clear" -> return bmp
            else -> {
                // Restrained HyperOS-inspired layered translucent glass surface
                val baseAlpha = if (dark) lerpInt(72, 240, t) else lerpInt(62, 240, t)
                val cStart = if (dark) {
                    blendColor(0xFF21293B.toInt(), accent, 0.08f)
                } else {
                    blendColor(0xFFFFFFFF.toInt(), accent, 0.04f)
                }
                val cEnd = if (dark) {
                    blendColor(0xFF111623.toInt(), accent, 0.04f)
                } else {
                    blendColor(0xFFECF2FC.toInt(), accent, 0.08f)
                }
                paint.shader = LinearGradient(
                    0f, 0f, w.toFloat(), h.toFloat(),
                    withAlpha(cStart, baseAlpha),
                    withAlpha(cEnd, min(255, (baseAlpha * 1.03f).roundToInt())),
                    Shader.TileMode.CLAMP
                )
                canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), paint)

                // Restrained top-left ambient accent wash
                val glowAlpha = if (dark) lerpInt(16, 40, t) else lerpInt(10, 26, t)
                paint.shader = RadialGradient(
                    w * 0.14f, h * 0.12f, w * 0.78f,
                    withAlpha(accent, glowAlpha),
                    withAlpha(accent, 0),
                    Shader.TileMode.CLAMP
                )
                canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), paint)

                // Subtle top specular highlight sheen
                val sheenAlpha = if (dark) lerpInt(14, 30, t) else lerpInt(40, 84, t)
                paint.shader = LinearGradient(
                    0f, 0f, 0f, h * 0.28f,
                    withAlpha(0xFFFFFFFF.toInt(), sheenAlpha),
                    0x00FFFFFF,
                    Shader.TileMode.CLAMP
                )
                canvas.drawRect(0f, 0f, w.toFloat(), h * 0.28f, paint)
            }
        }
        return bmp
    }

    private fun createPhotoScrimBitmap(dark: Boolean, opacity: Int): Bitmap {
        val w = 16
        val h = 96
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val t = opacity.coerceIn(0, 100) / 100f
        val baseColor = if (dark) 0xFF0A0F19.toInt() else 0xFFF8FAFC.toInt()
        val topA = if (dark) lerpInt(96, 178, t) else lerpInt(130, 162, t)
        val midA = if (dark) lerpInt(124, 202, t) else lerpInt(145, 184, t)
        val botA = if (dark) lerpInt(156, 226, t) else lerpInt(166, 201, t)
        paint.shader = LinearGradient(
            0f, 0f, 0f, h.toFloat(),
            intArrayOf(
                withAlpha(baseColor, topA),
                withAlpha(baseColor, midA),
                withAlpha(baseColor, botA)
            ),
            floatArrayOf(0f, 0.52f, 1f),
            Shader.TileMode.CLAMP
        )
        canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), paint)
        return bmp
    }

    private fun createProgressBitmap(
        ratio: Float,
        trackColor: Int,
        startColor: Int,
        endColor: Int
    ): Bitmap {
        val w = 180
        val h = 10
        val r = h * 0.5f
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        paint.color = trackColor
        canvas.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), r, r, paint)

        val clamped = ratio.coerceIn(0f, 1f)
        if (clamped > 0.001f) {
            val fillW = max(h.toFloat(), w * clamped)
            paint.shader = LinearGradient(
                0f, 0f, fillW, 0f,
                startColor,
                endColor,
                Shader.TileMode.CLAMP
            )
            canvas.drawRoundRect(RectF(0f, 0f, fillW, h.toFloat()), r, r, paint)
        }
        return bmp
    }

    // =========================================================================
    // Color & RemoteViews Helpers
    // =========================================================================

    private fun tintImage(rv: RemoteViews, viewId: Int, argb: Int) {
        rv.setInt(viewId, "setColorFilter", (argb and 0x00FFFFFF) or 0xFF000000.toInt())
        rv.setInt(viewId, "setImageAlpha", Color.alpha(argb))
    }

    private fun setSp(rv: RemoteViews, viewId: Int, baseSp: Float, textScale: Float) {
        rv.setTextViewTextSize(viewId, TypedValue.COMPLEX_UNIT_DIP, baseSp * textScale)
    }

    private fun dpToPx(c: Context, dp: Int): Int =
        (dp * c.resources.displayMetrics.density).roundToInt()

    private fun withAlpha(color: Int, alpha: Int): Int =
        (color and 0x00FFFFFF) or (alpha.coerceIn(0, 255) shl 24)

    private fun lerpInt(a: Int, b: Int, t: Float): Int =
        (a + (b - a) * t.coerceIn(0f, 1f)).roundToInt().coerceIn(0, 255)

    private fun blendColor(base: Int, overlay: Int, amount: Float): Int {
        val f = amount.coerceIn(0f, 1f)
        val inv = 1f - f
        val r = (Color.red(base) * inv + Color.red(overlay) * f).roundToInt().coerceIn(0, 255)
        val g = (Color.green(base) * inv + Color.green(overlay) * f).roundToInt().coerceIn(0, 255)
        val b = (Color.blue(base) * inv + Color.blue(overlay) * f).roundToInt().coerceIn(0, 255)
        return Color.argb(255, r, g, b)
    }

    private fun luminance(color: Int): Float =
        (0.299f * Color.red(color) + 0.587f * Color.green(color) + 0.114f * Color.blue(color)) / 255f

    private fun shiftLuminance(color: Int, delta: Float): Int {
        val hsv = FloatArray(3)
        Color.colorToHSV(color, hsv)
        hsv[2] = (hsv[2] + delta).coerceIn(0.15f, 1f)
        return Color.HSVToColor(255, hsv)
    }

    private fun ensureReadableDark(accent: Int): Int {
        val lum = luminance(accent)
        return if (lum < 0.36f) blendColor(accent, 0xFFFFFFFF.toInt(), 0.34f) else accent
    }

    private fun ensureReadableLight(accent: Int): Int {
        val lum = luminance(accent)
        return if (lum > 0.62f) blendColor(accent, 0xFF0F172A.toInt(), 0.36f) else accent
    }
}
