package dev.zync.zync.media

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Bridges external Android MediaSession playback state and transport controls
 * to Flutter over MethodChannel and EventChannel, ignoring Zync's own sessions.
 */
object ZyncAndroidMediaBridge : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private const val METHOD_CHANNEL_NAME = "dev.zync.zync/android_media"
    private const val EVENT_CHANNEL_NAME = "dev.zync.zync/android_media_events"
    private const val MAX_ARTWORK_DIM_PX = 320
    private const val MAX_ARTWORK_BYTES = 262_144

    private val mainHandler = Handler(Looper.getMainLooper())
    private val lock = Any()

    private var appContext: Context? = null
    private var attachedEngine: FlutterEngine? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null

    private val trackedControllers = mutableListOf<TrackedController>()
    private var activeController: MediaController? = null
    private var lastStateMap: Map<String, Any?> = emptyStateMap()
    private var lastArtworkKey: String? = null
    private var lastArtworkBytes: ByteArray? = null
    private var volumeReceiverRegistered = false
    private val volumeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            recomputeAndEmit()
        }
    }

    private class TrackedController(
        val controller: MediaController,
        val callback: MediaController.Callback,
    )

    @Synchronized
    fun attach(context: Context, engine: FlutterEngine) {
        appContext = context.applicationContext
        if (attachedEngine === engine && methodChannel != null) {
            return
        }
        attachedEngine = engine
        methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL_NAME)
            .apply {
                setMethodCallHandler(this@ZyncAndroidMediaBridge)
            }
        eventChannel = EventChannel(engine.dartExecutor.binaryMessenger, EVENT_CHANNEL_NAME)
            .apply {
                setStreamHandler(this@ZyncAndroidMediaBridge)
            }
        registerVolumeReceiver(context.applicationContext)
        refreshSessionsFromManager(context.applicationContext)
    }

    private fun registerVolumeReceiver(context: Context) {
        if (volumeReceiverRegistered) {
            return
        }
        try {
            val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION")
            ContextCompat.registerReceiver(
                context,
                volumeReceiver,
                filter,
                ContextCompat.RECEIVER_EXPORTED,
            )
            volumeReceiverRegistered = true
        } catch (_: Exception) {
            // Ignore registration failures on restricted devices.
        }
    }

    fun isNotificationAccessGranted(context: Context): Boolean {
        val enabledPackages = NotificationManagerCompat.getEnabledListenerPackages(context)
        return enabledPackages.contains(context.packageName)
    }

    fun refreshSessionsFromManager(context: Context) {
        if (!isNotificationAccessGranted(context)) {
            onActiveSessionsUpdated(context, emptyList())
            return
        }
        val manager = context.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
            ?: return
        val component = ComponentName(context, ZyncMediaListenerService::class.java)
        try {
            val controllers = manager.getActiveSessions(component)
            onActiveSessionsUpdated(context, controllers)
        } catch (_: SecurityException) {
            onActiveSessionsUpdated(context, emptyList())
        }
    }

    fun onActiveSessionsUpdated(context: Context, controllers: List<MediaController>) {
        appContext = context.applicationContext
        val ownPackage = context.packageName
        // Always ignore Zync's own MediaSessionCompat notifications to prevent control loops.
        val external = controllers.filter { it.packageName != ownPackage }

        synchronized(lock) {
            for (tracked in trackedControllers) {
                try {
                    tracked.controller.unregisterCallback(tracked.callback)
                } catch (_: Exception) {
                    // Ignore already-destroyed sessions.
                }
            }
            trackedControllers.clear()

            for (controller in external) {
                val callback = object : MediaController.Callback() {
                    override fun onPlaybackStateChanged(state: PlaybackState?) {
                        recomputeAndEmit()
                    }

                    override fun onMetadataChanged(metadata: MediaMetadata?) {
                        recomputeAndEmit()
                    }

                    override fun onSessionDestroyed() {
                        appContext?.let { refreshSessionsFromManager(it) } ?: recomputeAndEmit()
                    }
                }
                try {
                    controller.registerCallback(callback, mainHandler)
                    trackedControllers.add(TrackedController(controller, callback))
                } catch (_: Exception) {
                    // Skip sessions that became invalid during registration.
                }
            }
        }
        recomputeAndEmit()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        synchronized(lock) {
            eventSink = events
        }
        appContext?.let { refreshSessionsFromManager(it) }
        val snapshot = synchronized(lock) { lastStateMap }
        mainHandler.post {
            eventSink?.success(snapshot)
        }
    }

    override fun onCancel(arguments: Any?) {
        synchronized(lock) {
            eventSink = null
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = appContext
        if (context == null) {
            result.error("no_context", "Application context unavailable.", null)
            return
        }

        when (call.method) {
            "getState" -> {
                refreshSessionsFromManager(context)
                val snapshot = synchronized(lock) { lastStateMap }
                result.success(snapshot)
            }

            "isNotificationAccessGranted" -> {
                result.success(isNotificationAccessGranted(context))
            }

            "openNotificationAccessSettings" -> {
                val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                result.success(true)
            }

            "play" -> {
                result.success(dispatchTransportCommand(context) { it.play() })
            }

            "pause" -> {
                result.success(dispatchTransportCommand(context) { it.pause() })
            }

            "next" -> {
                result.success(dispatchTransportCommand(context) { it.skipToNext() })
            }

            "previous" -> {
                result.success(dispatchTransportCommand(context) { it.skipToPrevious() })
            }

            "seek" -> {
                val rawPos = call.argument<Number>("positionMs")?.toLong() ?: 0L
                val clamped = max(0L, rawPos)
                result.success(dispatchTransportCommand(context) { it.seekTo(clamped) })
            }

            "volumeUp" -> {
                result.success(adjustMusicVolume(context, AudioManager.ADJUST_RAISE))
            }

            "volumeDown" -> {
                result.success(adjustMusicVolume(context, AudioManager.ADJUST_LOWER))
            }

            else -> result.notImplemented()
        }
    }

    private fun readMusicVolumePercent(context: Context?): Int? {
        if (context == null) {
            return null
        }
        return try {
            val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                ?: return null
            val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            if (maxVol <= 0) {
                return null
            }
            val currentVol = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
            ((currentVol * 100.0) / maxVol.toDouble()).roundToInt().coerceIn(0, 100)
        } catch (_: Exception) {
            null
        }
    }

    private fun adjustMusicVolume(context: Context, direction: Int): Boolean {
        acquireBriefWakeLock(context)
        return try {
            val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                ?: return false
            audioManager.adjustStreamVolume(AudioManager.STREAM_MUSIC, direction, 0)
            recomputeAndEmit()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun dispatchTransportCommand(
        context: Context,
        action: (MediaController.TransportControls) -> Unit,
    ): Boolean {
        val controller = synchronized(lock) {
            activeController ?: selectPreferredController(trackedControllers.map { it.controller })
        } ?: return false

        acquireBriefWakeLock(context)
        return try {
            action(controller.transportControls)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun acquireBriefWakeLock(context: Context) {
        try {
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
                ?: return
            val wakeLock = powerManager.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "zync:android_media_command",
            )
            wakeLock.setReferenceCounted(false)
            wakeLock.acquire(3_000L)
        } catch (_: Exception) {
            // Best-effort wake lock; proceed with transport control regardless.
        }
    }

    private fun recomputeAndEmit() {
        val nextMap: Map<String, Any?>
        val changed: Boolean
        synchronized(lock) {
            val controllers = trackedControllers.map { it.controller }
            val chosen = selectPreferredController(controllers)
            activeController = chosen
            nextMap = if (chosen == null) {
                lastArtworkKey = null
                lastArtworkBytes = null
                emptyStateMap()
            } else {
                buildStateMap(chosen)
            }
            changed = !mapsEqual(lastStateMap, nextMap)
            lastStateMap = nextMap
        }
        if (changed) {
            mainHandler.post {
                eventSink?.success(nextMap)
            }
        }
    }

    private fun selectPreferredController(controllers: List<MediaController>): MediaController? {
        if (controllers.isEmpty()) {
            return null
        }
        // 1. Prefer an actively playing or buffering session.
        controllers.firstOrNull { controller ->
            val state = controller.playbackState?.state
            state == PlaybackState.STATE_PLAYING || state == PlaybackState.STATE_BUFFERING
        }?.let { return it }

        // 2. Otherwise prefer a paused session or one with track metadata.
        controllers.firstOrNull { controller ->
            val state = controller.playbackState?.state
            val title = extractTitle(controller.metadata)
            state == PlaybackState.STATE_PAUSED || !title.isNullOrBlank()
        }?.let { return it }

        return controllers.first()
    }

    private fun buildStateMap(controller: MediaController): Map<String, Any?> {
        val metadata = controller.metadata
        val playback = controller.playbackState

        val title = extractTitle(metadata)
        val artist = extractArtist(metadata)
        val durationMs = max(0L, metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L)

        val statusString = when (playback?.state) {
            PlaybackState.STATE_PLAYING -> "playing"
            PlaybackState.STATE_PAUSED -> "paused"
            PlaybackState.STATE_BUFFERING,
            PlaybackState.STATE_CONNECTING,
            PlaybackState.STATE_FAST_FORWARDING,
            PlaybackState.STATE_REWINDING -> "buffering"
            else -> "stopped"
        }

        val rawPositionMs = max(0L, playback?.position ?: 0L)
        val clampedPositionMs = if (durationMs > 0L) min(rawPositionMs, durationMs) else rawPositionMs

        val nowEpochMs = System.currentTimeMillis()
        val lastUpdateElapsed = playback?.lastPositionUpdateTime ?: 0L
        val updatedAtEpochMs = if (lastUpdateElapsed > 0L) {
            val delta = max(0L, SystemClock.elapsedRealtime() - lastUpdateElapsed)
            max(0L, nowEpochMs - delta)
        } else {
            nowEpochMs
        }

        val actions = playback?.actions ?: 0L
        val canPlay = (actions and (PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PLAY_PAUSE)) != 0L
        val canPause = (actions and (PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE)) != 0L
        val canNext = (actions and PlaybackState.ACTION_SKIP_TO_NEXT) != 0L
        val canPrev = (actions and PlaybackState.ACTION_SKIP_TO_PREVIOUS) != 0L
        val canSeek = (actions and PlaybackState.ACTION_SEEK_TO) != 0L && durationMs > 0L

        val artworkBytes = extractArtworkBytes(metadata, title, artist)

        return mapOf(
            "title" to title,
            "artist" to artist,
            "status" to statusString,
            "positionMs" to clampedPositionMs,
            "durationMs" to durationMs,
            "updatedAtEpochMs" to updatedAtEpochMs,
            "artworkBytes" to artworkBytes,
            "volumePercent" to readMusicVolumePercent(appContext),
            "capabilities" to mapOf(
                "canPlay" to canPlay,
                "canPause" to canPause,
                "canSkipNext" to canNext,
                "canSkipPrevious" to canPrev,
                "canSeek" to canSeek,
            ),
        )
    }

    private fun extractTitle(metadata: MediaMetadata?): String? {
        if (metadata == null) return null
        val displayTitle = metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
        if (!displayTitle.isNullOrBlank()) return displayTitle
        val title = metadata.getString(MediaMetadata.METADATA_KEY_TITLE)
        return title?.takeIf { it.isNotBlank() }
    }

    private fun extractArtist(metadata: MediaMetadata?): String? {
        if (metadata == null) return null
        val artist = metadata.getString(MediaMetadata.METADATA_KEY_ARTIST)
        if (!artist.isNullOrBlank()) return artist
        val albumArtist = metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
        if (!albumArtist.isNullOrBlank()) return albumArtist
        val subtitle = metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
        return subtitle?.takeIf { it.isNotBlank() }
    }

    private fun extractArtworkBytes(
        metadata: MediaMetadata?,
        title: String?,
        artist: String?,
    ): ByteArray? {
        if (metadata == null) {
            lastArtworkKey = null
            lastArtworkBytes = null
            return null
        }
        val bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
            ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_ART)
            ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
        if (bitmap == null || bitmap.isRecycled) {
            lastArtworkKey = null
            lastArtworkBytes = null
            return null
        }

        val cacheKey = "${title.orEmpty()}|${artist.orEmpty()}|${bitmap.width}x${bitmap.height}|${bitmap.generationId}"
        if (cacheKey == lastArtworkKey && lastArtworkBytes != null) {
            return lastArtworkBytes
        }

        val encoded = compressBitmap(bitmap)
        lastArtworkKey = cacheKey
        lastArtworkBytes = encoded
        return encoded
    }

    private fun compressBitmap(source: Bitmap): ByteArray? {
        return try {
            val maxDim = max(source.width, source.height)
            val target = if (maxDim > MAX_ARTWORK_DIM_PX && maxDim > 0) {
                val scale = MAX_ARTWORK_DIM_PX.toFloat() / maxDim.toFloat()
                val w = max(1, (source.width * scale).toInt())
                val h = max(1, (source.height * scale).toInt())
                Bitmap.createScaledBitmap(source, w, h, true)
            } else {
                source
            }
            val output = ByteArrayOutputStream()
            target.compress(Bitmap.CompressFormat.JPEG, 80, output)
            if (target !== source) {
                target.recycle()
            }
            val bytes = output.toByteArray()
            if (bytes.size <= MAX_ARTWORK_BYTES) bytes else null
        } catch (_: Exception) {
            null
        }
    }

    private fun emptyStateMap(): Map<String, Any?> = mapOf(
        "title" to null,
        "artist" to null,
        "status" to "stopped",
        "positionMs" to 0L,
        "durationMs" to 0L,
        "updatedAtEpochMs" to null,
        "artworkBytes" to null,
        "volumePercent" to readMusicVolumePercent(appContext),
        "capabilities" to mapOf(
            "canPlay" to false,
            "canPause" to false,
            "canSkipNext" to false,
            "canSkipPrevious" to false,
            "canSeek" to false,
        ),
    )

    private fun mapsEqual(a: Map<String, Any?>, b: Map<String, Any?>): Boolean {
        if (a.size != b.size) return false
        for ((key, valueA) in a) {
            val valueB = b[key]
            when {
                valueA is ByteArray && valueB is ByteArray -> {
                    if (!valueA.contentEquals(valueB)) return false
                }
                valueA != valueB -> return false
            }
        }
        return true
    }
}
