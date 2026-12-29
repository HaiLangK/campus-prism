package com.campus.campus_prism

import android.app.Notification
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import com.campus.noticetodo.service.ImageMetrics
import com.campus.noticetodo.service.NoticeAttachmentFilter
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

internal data class SavedNoticeImage(val path: String, val hash: String)

internal object NoticeMediaStore {
    private const val DIR_NAME = "notice_images"
    private const val MAX_DECODE_BYTES = 12 * 1024 * 1024
    private const val MAX_EDGE_PX = 1920
    private const val JPEG_QUALITY = 85

    fun imageDir(context: Context): File =
        File(context.applicationContext.filesDir, DIR_NAME).apply {
            if (!exists()) mkdirs()
        }

    fun isManagedPath(context: Context, path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        return try {
            val base = imageDir(context).canonicalPath
            val target = File(path).canonicalPath
            target.startsWith(base + File.separator)
        } catch (_: Exception) {
            false
        }
    }

    fun hasCandidatePicture(notification: Notification): Boolean {
        val extras = notification.extras ?: return false
        if (extras.containsKey(Notification.EXTRA_PICTURE)) return true
        if (Build.VERSION.SDK_INT >= 31 && extras.containsKey(Notification.EXTRA_PICTURE_ICON)) return true
        val messages = readParcelableArray(extras, Notification.EXTRA_MESSAGES)
        if (messages != null) {
            for (i in messages.indices.reversed()) {
                val bundle = messages[i] as? Bundle ?: continue
                val mime = bundle.getString("type").orEmpty()
                if (mime.startsWith("image/", ignoreCase = true) && readParcelable<Uri>(bundle, "uri") != null) {
                    return true
                }
            }
        }
        return false
    }

    fun extractAndSave(context: Context, notification: Notification): SavedNoticeImage? {
        val extras = notification.extras ?: return null
        val (largeIcon, ownsLargeIcon) = extractLargeIcon(context, notification, extras)
        try {
            val candidate = extractCandidateBitmap(context, extras) ?: return null
            val (rawBitmap, ownsCandidate) = candidate
            var safeBitmap: Bitmap? = null
            try {
                safeBitmap = ensureSoftwareBitmap(rawBitmap) ?: return null
                val metrics = ImageMetrics(
                    width = safeBitmap.width,
                    height = safeBitmap.height,
                    cornersTransparent = hasTransparentCorners(safeBitmap),
                    sameAsLargeIcon = isVisuallySimilar(safeBitmap, largeIcon)
                )
                if (!NoticeAttachmentFilter.isAcceptableImage(metrics)) return null
                return compressAndSave(context, safeBitmap)
            } finally {
                if (safeBitmap != null && safeBitmap !== rawBitmap) safeBitmap.recycle()
                if (ownsCandidate) rawBitmap.recycle()
            }
        } finally {
            if (ownsLargeIcon && largeIcon != null) largeIcon.recycle()
        }
    }

    fun deleteFileSafely(context: Context, path: String?): Boolean {
        if (!isManagedPath(context, path)) return false
        return try {
            val f = File(path!!)
            f.exists() && f.delete()
        } catch (_: Exception) {
            false
        }
    }

    fun deleteUnreferenced(
        context: Context,
        candidatePaths: Collection<String>,
        referencedPaths: Set<String>
    ): Int {
        var removed = 0
        for (path in candidatePaths.distinct()) {
            if (path !in referencedPaths && deleteFileSafely(context, path)) {
                removed++
            }
        }
        return removed
    }

    fun cleanupOrphans(
        context: Context,
        referencedPaths: Set<String>,
        pendingPaths: Set<String>,
        minAgeMs: Long = 120_000L
    ): Int {
        val dir = imageDir(context)
        val files = dir.listFiles() ?: return 0
        val cutoff = System.currentTimeMillis() - minAgeMs
        var removed = 0
        for (file in files) {
            if (!file.isFile) continue
            val path = file.absolutePath
            if (path in referencedPaths || path in pendingPaths) continue
            if (file.lastModified() > cutoff) continue
            if (deleteFileSafely(context, path)) removed++
        }
        return removed
    }

    private fun extractCandidateBitmap(context: Context, extras: Bundle): Pair<Bitmap, Boolean>? {
        val extraPicture = readParcelable<Bitmap>(extras, Notification.EXTRA_PICTURE)
        if (extraPicture != null) return extraPicture to false

        if (Build.VERSION.SDK_INT >= 31) {
            val pictureIcon = readParcelable<Icon>(extras, Notification.EXTRA_PICTURE_ICON)
            if (pictureIcon != null) {
                iconToBitmap(context, pictureIcon)?.let { return it }
            }
        }

        val messages = readParcelableArray(extras, Notification.EXTRA_MESSAGES)
        if (messages != null) {
            for (i in messages.indices.reversed()) {
                val bundle = messages[i] as? Bundle ?: continue
                val mime = bundle.getString("type").orEmpty()
                if (!mime.startsWith("image/", ignoreCase = true)) continue
                val uri = readParcelable<Uri>(bundle, "uri") ?: continue
                decodeUriBitmap(context, uri)?.let { return it to true }
            }
        }
        return null
    }

    private fun extractLargeIcon(
        context: Context,
        notification: Notification,
        extras: Bundle
    ): Pair<Bitmap?, Boolean> {
        val icon = notification.getLargeIcon()
        if (icon != null) {
            iconToBitmap(context, icon)?.let { return it }
        }
        val legacy = readParcelable<Bitmap>(extras, Notification.EXTRA_LARGE_ICON)
        if (legacy != null) return legacy to false
        return null to false
    }

    private fun iconToBitmap(context: Context, icon: Icon): Pair<Bitmap, Boolean>? {
        return try {
            val drawable = icon.loadDrawable(context) ?: return null
            drawableToBitmap(drawable)
        } catch (_: Exception) {
            null
        }
    }

    private fun drawableToBitmap(drawable: Drawable): Pair<Bitmap, Boolean>? {
        if (drawable is BitmapDrawable && drawable.bitmap != null) {
            return drawable.bitmap to false
        }
        val w = drawable.intrinsicWidth.takeIf { it > 0 } ?: 128
        val h = drawable.intrinsicHeight.takeIf { it > 0 } ?: 128
        val cappedW = w.coerceAtMost(MAX_EDGE_PX)
        val cappedH = h.coerceAtMost(MAX_EDGE_PX)
        val bmp = Bitmap.createBitmap(cappedW, cappedH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        drawable.setBounds(0, 0, cappedW, cappedH)
        drawable.draw(canvas)
        return bmp to true
    }

    private fun decodeUriBitmap(context: Context, uri: Uri): Bitmap? {
        return try {
            val bytes = context.contentResolver.openInputStream(uri)?.use { input ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(16 * 1024)
                var total = 0
                while (true) {
                    val read = input.read(buf)
                    if (read <= 0) break
                    total += read
                    if (total > MAX_DECODE_BYTES) return null
                    out.write(buf, 0, read)
                }
                out.toByteArray()
            } ?: return null

            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

            var sample = 1
            val longest = max(bounds.outWidth, bounds.outHeight)
            while (longest / sample > MAX_EDGE_PX * 2) sample *= 2

            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        } catch (_: Exception) {
            null
        }
    }

    private fun ensureSoftwareBitmap(src: Bitmap): Bitmap? {
        if (src.isRecycled) return null
        if (Build.VERSION.SDK_INT >= 26 && src.config == Bitmap.Config.HARDWARE) {
            return src.copy(Bitmap.Config.ARGB_8888, false)
        }
        return src
    }

    private fun hasTransparentCorners(bitmap: Bitmap): Boolean {
        if (!bitmap.hasAlpha() || bitmap.width < 8 || bitmap.height < 8) return false
        val w = bitmap.width
        val h = bitmap.height
        val corners = listOf(
            bitmap.getPixel(0, 0),
            bitmap.getPixel(w - 1, 0),
            bitmap.getPixel(0, h - 1),
            bitmap.getPixel(w - 1, h - 1)
        )
        val allCornersTransparent = corners.all { Color.alpha(it) < 16 }
        if (!allCornersTransparent) return false
        val center = bitmap.getPixel(w / 2, h / 2)
        return Color.alpha(center) >= 200
    }

    private fun isVisuallySimilar(candidate: Bitmap, largeIcon: Bitmap?): Boolean {
        if (largeIcon == null || largeIcon.isRecycled) return false
        if (candidate === largeIcon) return true
        var safeLarge: Bitmap? = null
        var smallA: Bitmap? = null
        var smallB: Bitmap? = null
        return try {
            safeLarge = ensureSoftwareBitmap(largeIcon) ?: return false
            smallA = Bitmap.createScaledBitmap(candidate, 8, 8, true)
            smallB = Bitmap.createScaledBitmap(safeLarge, 8, 8, true)
            var totalDiff = 0L
            for (y in 0 until 8) {
                for (x in 0 until 8) {
                    val pa = smallA.getPixel(x, y)
                    val pb = smallB.getPixel(x, y)
                    totalDiff += abs(Color.red(pa) - Color.red(pb)) +
                        abs(Color.green(pa) - Color.green(pb)) +
                        abs(Color.blue(pa) - Color.blue(pb))
                }
            }
            val avgChannelDiff = totalDiff.toDouble() / (64 * 3)
            avgChannelDiff < 8.0
        } catch (_: Exception) {
            false
        } finally {
            if (smallA != null && smallA !== candidate) smallA.recycle()
            if (smallB != null && smallB !== safeLarge) smallB.recycle()
            if (safeLarge != null && safeLarge !== largeIcon) safeLarge.recycle()
        }
    }

    private fun compressAndSave(context: Context, src: Bitmap): SavedNoticeImage? {
        val longest = max(src.width, src.height)
        val targetW: Int
        val targetH: Int
        if (longest > MAX_EDGE_PX) {
            val scale = MAX_EDGE_PX.toFloat() / longest.toFloat()
            targetW = max(1, (src.width * scale).roundToInt())
            targetH = max(1, (src.height * scale).roundToInt())
        } else {
            targetW = src.width
            targetH = src.height
        }

        val prepared = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
        var scaled: Bitmap? = null
        return try {
            val canvas = Canvas(prepared)
            canvas.drawColor(Color.WHITE)
            val toDraw = if (targetW != src.width || targetH != src.height) {
                Bitmap.createScaledBitmap(src, targetW, targetH, true).also { scaled = it }
            } else {
                src
            }
            canvas.drawBitmap(toDraw, 0f, 0f, null)

            val out = ByteArrayOutputStream()
            if (!prepared.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)) return null
            val bytes = out.toByteArray()
            if (bytes.isEmpty()) return null

            val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
                .joinToString("") { "%02x".format(it) }
            val file = File(imageDir(context), "img_${UUID.randomUUID().toString().replace("-", "")}.jpg")
            file.writeBytes(bytes)
            SavedNoticeImage(file.absolutePath, digest)
        } catch (_: Exception) {
            null
        } finally {
            if (scaled != null && scaled !== src) scaled?.recycle()
            prepared.recycle()
        }
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T : Parcelable> readParcelable(bundle: Bundle, key: String): T? =
        runCatching {
            if (Build.VERSION.SDK_INT >= 33) {
                bundle.getParcelable(key, T::class.java)
            } else {
                bundle.getParcelable<T>(key) as? T
            }
        }.getOrNull()

    @Suppress("DEPRECATION")
    private fun readParcelableArray(bundle: Bundle, key: String): Array<out Parcelable>? =
        if (Build.VERSION.SDK_INT >= 33) {
            bundle.getParcelableArray(key, Parcelable::class.java)
        } else {
            bundle.getParcelableArray(key)
        }
}
