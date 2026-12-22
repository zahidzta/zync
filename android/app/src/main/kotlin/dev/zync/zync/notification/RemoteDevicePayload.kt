package dev.zync.zync.notification

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import kotlin.math.abs

enum class NotificationVariantMode(val code: String) {
    B("B"),
    C("C");

    companion object {
        fun fromCode(code: String?): NotificationVariantMode {
            return entries.firstOrNull { it.code == code } ?: B
        }
    }
}

data class RemoteDevicePayload(
    val deviceId: String,
    val deviceName: String,
    val title: String,
    val artist: String,
    val status: String,
    val positionMs: Long,
    val durationMs: Long,
    val updatedAtEpochMs: Long,
    val canPlay: Boolean,
    val canPause: Boolean,
    val canSkipNext: Boolean,
    val canSkipPrevious: Boolean,
    val canSeek: Boolean,
    val isSimulated: Boolean,
    val artworkBytes: ByteArray?,
    val volumePercent: Int? = null,
) {
    val isPlaying: Boolean
        get() = status == "playing"

    fun artistWithVolume(): String {
        val vol = volumePercent ?: return artist
        return if (artist.isNotBlank()) "$artist · Vol $vol%" else "Vol $vol%"
    }

    fun volumeLabel(): String = volumePercent?.let { "Vol $it%" } ?: "Vol --"

    fun estimatedPositionMs(nowEpochMs: Long = System.currentTimeMillis()): Long {
        if (!isPlaying || updatedAtEpochMs <= 0L) {
            return positionMs.coerceAtLeast(0L)
        }
        val elapsed = (nowEpochMs - updatedAtEpochMs).coerceAtLeast(0L)
        val raw = positionMs.coerceAtLeast(0L) + elapsed
        return if (durationMs > 0L) raw.coerceAtMost(durationMs) else raw
    }

    fun formatDuration(ms: Long): String {
        val totalSeconds = ms.coerceAtLeast(0L) / 1000L
        val hours = totalSeconds / 3600L
        val minutes = (totalSeconds % 3600L) / 60L
        val seconds = totalSeconds % 60L
        return if (hours > 0L) {
            "%d:%02d:%02d".format(hours, minutes, seconds)
        } else {
            "%d:%02d".format(minutes, seconds)
        }
    }

    fun resolveArtworkBitmap(maxDim: Int = 192): Bitmap {
        val bytes = artworkBytes
        if (bytes != null && bytes.isNotEmpty()) {
            try {
                val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (decoded != null) {
                    if (decoded.width > maxDim || decoded.height > maxDim) {
                        val scale = maxDim.toFloat() / maxOf(decoded.width, decoded.height)
                        val targetWidth = (decoded.width * scale).toInt().coerceAtLeast(1)
                        val targetHeight = (decoded.height * scale).toInt().coerceAtLeast(1)
                        val scaled = Bitmap.createScaledBitmap(decoded, targetWidth, targetHeight, true)
                        if (scaled !== decoded) {
                            decoded.recycle()
                        }
                        return scaled
                    }
                    return decoded
                }
            } catch (_: Exception) {
            }
        }
        return DeviceArtworkGenerator.artworkFor(deviceId, deviceName)
    }

    companion object {
        fun fromMap(map: Map<*, *>): RemoteDevicePayload {
            val deviceId = (map["deviceId"] as? String).orEmpty().ifBlank { "unknown" }
            val deviceName = (map["deviceName"] as? String).orEmpty().ifBlank { "Remote Device" }
            val title = (map["title"] as? String).orEmpty().ifBlank { "No active media" }
            val artist = (map["artist"] as? String).orEmpty().ifBlank { deviceName }
            val status = (map["status"] as? String).orEmpty().ifBlank { "stopped" }
            val positionMs = (map["positionMs"] as? Number)?.toLong() ?: 0L
            val durationMs = (map["durationMs"] as? Number)?.toLong() ?: 0L
            val updatedAtEpochMs = (map["updatedAtEpochMs"] as? Number)?.toLong() ?: 0L
            val canPlay = map["canPlay"] as? Boolean ?: true
            val canPause = map["canPause"] as? Boolean ?: true
            val canSkipNext = map["canSkipNext"] as? Boolean ?: true
            val canSkipPrevious = map["canSkipPrevious"] as? Boolean ?: true
            val canSeek = map["canSeek"] as? Boolean ?: false
            val isSimulated = map["isSimulated"] as? Boolean ?: false
            val artworkBytes = map["artworkBytes"] as? ByteArray
            val volumePercent = (map["volumePercent"] as? Number)?.toInt()?.coerceIn(0, 100)

            return RemoteDevicePayload(
                deviceId = deviceId,
                deviceName = deviceName,
                title = title,
                artist = artist,
                status = status,
                positionMs = positionMs,
                durationMs = durationMs,
                updatedAtEpochMs = updatedAtEpochMs,
                canPlay = canPlay,
                canPause = canPause,
                canSkipNext = canSkipNext,
                canSkipPrevious = canSkipPrevious,
                canSeek = canSeek,
                isSimulated = isSimulated,
                artworkBytes = artworkBytes,
                volumePercent = volumePercent,
            )
        }
    }
}

object DeviceArtworkGenerator {
    private val palette = intArrayOf(
        0xFF00668B.toInt(),
        0xFF2E7D32.toInt(),
        0xFF6A1B9A.toInt(),
        0xFFC62828.toInt(),
        0xFFEF6C00.toInt(),
    )

    private val cache = HashMap<String, Bitmap>()

    @Synchronized
    fun artworkFor(deviceId: String, deviceName: String): Bitmap {
        val key = "$deviceId::$deviceName"
        cache[key]?.let { return it }

        val size = 192
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val bgColor = palette[abs(deviceId.hashCode()) % palette.size]

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = bgColor
            style = Paint.Style.FILL
        }
        canvas.drawRoundRect(RectF(0f, 0f, size.toFloat(), size.toFloat()), 28f, 28f, bgPaint)

        val label = deviceName.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "Z"
        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt()
            textSize = 84f
            textAlign = Paint.Align.CENTER
            typeface = Typeface.DEFAULT_BOLD
        }
        val textY = (size / 2f) - ((textPaint.descent() + textPaint.ascent()) / 2f)
        canvas.drawText(label, size / 2f, textY, textPaint)

        cache[key] = bitmap
        return bitmap
    }
}
