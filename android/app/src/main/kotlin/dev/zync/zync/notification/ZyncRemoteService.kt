package dev.zync.zync.notification

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.media.app.NotificationCompat.MediaStyle
import dev.zync.zync.MainActivity
import dev.zync.zync.R

class ZyncRemoteService : Service() {
    companion object {
        const val ACTION_UPDATE = "dev.zync.zync.action.UPDATE"
        const val ACTION_STOP = "dev.zync.zync.action.STOP"
        const val ACTION_COMMAND = "dev.zync.zync.action.COMMAND"

        private const val EXTRA_COMMAND = "extra_command"
        private const val EXTRA_DEVICE_ID = "extra_device_id"

        private const val CHANNEL_ID = "zync_media_remote"
        private const val NOTIFICATION_ID_BASE = 2001
        private const val MAX_VARIANT_C_NOTIFICATIONS = 10

        private const val CUSTOM_VOLUME_DOWN = "dev.zync.zync.custom.VOLUME_DOWN"
        private const val CUSTOM_VOLUME_UP = "dev.zync.zync.custom.VOLUME_UP"
        private const val CUSTOM_DISMISS_REVOKE = "dev.zync.zync.custom.DISMISS_REVOKE"
    }

    private val handler = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private lateinit var powerManager: PowerManager

    private var variantBSession: MediaSessionCompat? = null
    private val variantCSessions = ArrayList<MediaSessionCompat>()
    private var cachedVariantBArtworkKey: String? = null
    private var cachedVariantBArtwork: Bitmap? = null

    private val progressTickRunnable = object : Runnable {
        override fun run() {
            if (ZyncAndroidBridge.currentVariant != NotificationVariantMode.B) {
                return
            }
            val devices = ZyncAndroidBridge.currentDevices
            if (devices.isEmpty()) {
                return
            }
            val activeIndex = ZyncAndroidBridge.currentActiveIndex.coerceIn(0, devices.lastIndex)
            val active = devices[activeIndex]
            if (!active.isPlaying || active.durationMs <= 0L) {
                return
            }
            if (powerManager.isInteractive) {
                renderVariantB(devices, activeIndex, isForegroundStart = false)
            } else {
                handler.postDelayed(this, 2_500L)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        ensureChannel()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannel()
        when (intent?.action) {
            ACTION_STOP -> {
                stopProgressTicker()
                clearVariantBArtworkCache()
                releaseAllSessions()
                cancelExtraNotifications(keepCount = 0)
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_COMMAND -> {
                acquireActionWakeLock()
                val command = intent.getStringExtra(EXTRA_COMMAND)
                val deviceId = intent.getStringExtra(EXTRA_DEVICE_ID)
                if (command == "dismissAndRevoke") {
                    handleDismissAndRevoke(deviceId)
                    return START_NOT_STICKY
                }
                if (!command.isNullOrEmpty()) {
                    ZyncAndroidBridge.emitAction(command, deviceId)
                }
                return START_STICKY
            }

            else -> {
                renderCurrentState()
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        stopProgressTicker()
        clearVariantBArtworkCache()
        releaseAllSessions()
        releaseWakeLock()
        super.onDestroy()
    }

    private fun handleDismissAndRevoke(deviceId: String?) {
        stopProgressTicker()
        clearVariantBArtworkCache()
        ZyncAndroidBridge.emitAction("dismissAndRevoke", deviceId)
        releaseAllSessions()
        cancelExtraNotifications(keepCount = 0)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) {
            return
        }
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Zync Media Remote",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Controls remote media playback across local devices"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun renderCurrentState() {
        val variant = ZyncAndroidBridge.currentVariant
        val devices = ZyncAndroidBridge.currentDevices
        val activeIndex = if (devices.isEmpty()) {
            0
        } else {
            ZyncAndroidBridge.currentActiveIndex.coerceIn(0, devices.lastIndex)
        }

        if (devices.isEmpty()) {
            stopProgressTicker()
            clearVariantBArtworkCache()
            releaseAllSessions()
            cancelExtraNotifications(keepCount = 1)
            val fallback = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_zync_notification)
                .setContentTitle("Zync Remote")
                .setContentText("Waiting for connected devices")
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(createOpenAppPendingIntent())
                .build()
            startForegroundWithMediaType(NOTIFICATION_ID_BASE, fallback)
            return
        }

        when (variant) {
            NotificationVariantMode.B -> {
                releaseVariantCSessions()
                cancelExtraNotifications(keepCount = 1)
                renderVariantB(devices, activeIndex)
            }

            NotificationVariantMode.C -> {
                stopProgressTicker()
                clearVariantBArtworkCache()
                releaseVariantBSession()
                renderVariantC(devices)
            }
        }
    }

    private fun renderVariantB(
        devices: List<RemoteDevicePayload>,
        activeIndex: Int,
        isForegroundStart: Boolean = true,
    ) {
        stopProgressTicker()
        releaseVariantBSession()

        val active = devices[activeIndex]
        val showArrows = devices.size > 1
        val arrowVisibility = if (showArrows) View.VISIBLE else View.GONE
        val artwork = resolveCachedVariantBArtwork(active)
        val hasProgress = active.durationMs > 0L
        val estimatedPosMs = if (hasProgress) active.estimatedPositionMs() else 0L
        val progressPermille = if (hasProgress) {
            ((estimatedPosMs * 1000L) / active.durationMs).toInt().coerceIn(0, 1000)
        } else {
            0
        }
        val playPauseIcon = if (active.isPlaying) {
            R.drawable.ic_media_pause
        } else {
            R.drawable.ic_media_play
        }
        val deviceHeader = if (showArrows) {
            "${active.deviceName} (${activeIndex + 1}/${devices.size})"
        } else {
            active.deviceName
        }

        val prevDeviceIntent = createActionPendingIntent(301, "devicePrev", null)
        val prevTrackIntent = createActionPendingIntent(302, "previous", active.deviceId)
        val playPauseIntent = createActionPendingIntent(303, "togglePlayPause", active.deviceId)
        val nextTrackIntent = createActionPendingIntent(304, "next", active.deviceId)
        val nextDeviceIntent = createActionPendingIntent(305, "deviceNext", null)
        val volDownIntent = createActionPendingIntent(306, "volumeDown", active.deviceId)
        val volUpIntent = createActionPendingIntent(307, "volumeUp", active.deviceId)

        val collapsedViews = RemoteViews(packageName, R.layout.notification_remote_collapsed).apply {
            setImageViewBitmap(R.id.notif_artwork, artwork)
            setTextViewText(R.id.notif_title, active.title)
            setTextViewText(R.id.notif_subtitle, "${active.deviceName} · ${active.artistWithVolume()}")
            setImageViewResource(R.id.notif_btn_play_pause, playPauseIcon)
            setOnClickPendingIntent(R.id.notif_btn_play_pause, playPauseIntent)
            setViewVisibility(R.id.notif_btn_device_prev, arrowVisibility)
            setViewVisibility(R.id.notif_btn_device_next, arrowVisibility)
            if (showArrows) {
                setOnClickPendingIntent(R.id.notif_btn_device_prev, prevDeviceIntent)
                setOnClickPendingIntent(R.id.notif_btn_device_next, nextDeviceIntent)
            }
            if (hasProgress) {
                setViewVisibility(R.id.notif_progress_bar, View.VISIBLE)
                setProgressBar(R.id.notif_progress_bar, 1000, progressPermille, false)
            } else {
                setViewVisibility(R.id.notif_progress_bar, View.GONE)
            }
        }

        val expandedViews = RemoteViews(packageName, R.layout.notification_remote_expanded).apply {
            setImageViewBitmap(R.id.notif_artwork, artwork)
            setTextViewText(R.id.notif_device_name, deviceHeader)
            setTextViewText(R.id.notif_title, active.title)
            setTextViewText(R.id.notif_artist, active.artist)
            setTextViewText(R.id.notif_volume_label, active.volumeLabel())
            setViewVisibility(R.id.notif_btn_device_prev, arrowVisibility)
            setViewVisibility(R.id.notif_btn_device_next, arrowVisibility)
            if (showArrows) {
                setOnClickPendingIntent(R.id.notif_btn_device_prev, prevDeviceIntent)
                setOnClickPendingIntent(R.id.notif_btn_device_next, nextDeviceIntent)
            }
            if (hasProgress) {
                setViewVisibility(R.id.notif_progress_row, View.VISIBLE)
                setProgressBar(R.id.notif_progress_bar, 1000, progressPermille, false)
                setTextViewText(R.id.notif_time_elapsed, active.formatDuration(estimatedPosMs))
                setTextViewText(R.id.notif_time_duration, active.formatDuration(active.durationMs))
            } else {
                setViewVisibility(R.id.notif_progress_row, View.GONE)
            }
            setOnClickPendingIntent(R.id.notif_btn_prev, prevTrackIntent)
            setImageViewResource(R.id.notif_btn_play_pause, playPauseIcon)
            setOnClickPendingIntent(R.id.notif_btn_play_pause, playPauseIntent)
            setOnClickPendingIntent(R.id.notif_btn_next, nextTrackIntent)
            setOnClickPendingIntent(R.id.notif_btn_vol_down, volDownIntent)
            setOnClickPendingIntent(R.id.notif_btn_vol_up, volUpIntent)
        }

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_zync_notification)
            .setContentTitle(active.title)
            .setContentText(active.artistWithVolume())
            .setSubText(active.deviceName)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(createOpenAppPendingIntent())
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(collapsedViews)
            .setCustomBigContentView(expandedViews)
            .build()

        if (isForegroundStart) {
            startForegroundWithMediaType(NOTIFICATION_ID_BASE, notification)
        } else {
            notifySecondary(NOTIFICATION_ID_BASE, notification)
        }

        if (active.isPlaying && hasProgress) {
            handler.postDelayed(progressTickRunnable, 1_000L)
        }
    }

    private fun resolveCachedVariantBArtwork(active: RemoteDevicePayload): Bitmap {
        val key = "${active.deviceId}|${active.deviceName}|${active.artworkBytes?.size ?: -1}|${active.artworkBytes?.contentHashCode() ?: 0}"
        val cached = cachedVariantBArtwork
        if (key == cachedVariantBArtworkKey && cached != null && !cached.isRecycled) {
            return cached
        }
        val decoded = active.resolveArtworkBitmap(192)
        cachedVariantBArtworkKey = key
        cachedVariantBArtwork = decoded
        return decoded
    }

    private fun clearVariantBArtworkCache() {
        cachedVariantBArtworkKey = null
        cachedVariantBArtwork = null
    }

    private fun stopProgressTicker() {
        handler.removeCallbacks(progressTickRunnable)
    }

    private fun renderVariantC(devices: List<RemoteDevicePayload>) {
        val visibleDevices = devices.take(MAX_VARIANT_C_NOTIFICATIONS)
        while (variantCSessions.size > visibleDevices.size) {
            val removed = variantCSessions.removeAt(variantCSessions.lastIndex)
            removed.isActive = false
            removed.release()
        }
        while (variantCSessions.size < visibleDevices.size) {
            val index = variantCSessions.size
            val session = MediaSessionCompat(this, "ZyncRemoteC_$index").apply {
                isActive = true
            }
            variantCSessions.add(session)
        }

        visibleDevices.forEachIndexed { index, device ->
            val session = variantCSessions[index]
            session.setCallback(
                object : MediaSessionCompat.Callback() {
                    override fun onPlay() {
                        acquireActionWakeLock()
                        ZyncAndroidBridge.emitAction("play", device.deviceId)
                    }

                    override fun onPause() {
                        acquireActionWakeLock()
                        ZyncAndroidBridge.emitAction("pause", device.deviceId)
                    }

                    override fun onSkipToNext() {
                        acquireActionWakeLock()
                        ZyncAndroidBridge.emitAction("next", device.deviceId)
                    }

                    override fun onSkipToPrevious() {
                        acquireActionWakeLock()
                        ZyncAndroidBridge.emitAction("previous", device.deviceId)
                    }

                    override fun onSeekTo(pos: Long) {
                        acquireActionWakeLock()
                        ZyncAndroidBridge.emitAction("seek", device.deviceId, pos)
                    }

                    override fun onCustomAction(action: String?, extras: Bundle?) {
                        acquireActionWakeLock()
                        when (action) {
                            CUSTOM_VOLUME_DOWN -> ZyncAndroidBridge.emitAction("volumeDown", device.deviceId)
                            CUSTOM_VOLUME_UP -> ZyncAndroidBridge.emitAction("volumeUp", device.deviceId)
                            CUSTOM_DISMISS_REVOKE -> handleDismissAndRevoke(device.deviceId)
                        }
                    }
                },
                handler,
            )

            updateSessionMetadata(session, device)
            updateSessionPlaybackState(session, device)

            val requestBase = 400 + index * 10
            val dismissIntent = createActionPendingIntent(
                requestBase + 4,
                "dismissAndRevoke",
                device.deviceId,
            )
            val notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_zync_notification)
                .setContentTitle(device.title)
                .setContentText(device.artistWithVolume())
                .setSubText(device.deviceName)
                .setLargeIcon(device.resolveArtworkBitmap())
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setGroup("zync_variant_c_$index")
                .setContentIntent(createOpenAppPendingIntent())
                .addAction(
                    R.drawable.ic_volume_down,
                    "Volume down",
                    createActionPendingIntent(requestBase + 5, "volumeDown", device.deviceId),
                )
                .addAction(
                    R.drawable.ic_media_previous,
                    "Previous",
                    createActionPendingIntent(requestBase + 1, "previous", device.deviceId),
                )
                .addAction(
                    if (device.isPlaying) R.drawable.ic_media_pause else R.drawable.ic_media_play,
                    if (device.isPlaying) "Pause" else "Play",
                    createActionPendingIntent(requestBase + 2, "togglePlayPause", device.deviceId),
                )
                .addAction(
                    R.drawable.ic_media_next,
                    "Next",
                    createActionPendingIntent(requestBase + 3, "next", device.deviceId),
                )
                .addAction(
                    R.drawable.ic_volume_up,
                    "Volume up",
                    createActionPendingIntent(requestBase + 6, "volumeUp", device.deviceId),
                )
                .setStyle(
                    MediaStyle()
                        .setMediaSession(session.sessionToken)
                        .setShowActionsInCompactView(1, 2, 3)
                        .setShowCancelButton(true)
                        .setCancelButtonIntent(dismissIntent),
                )
                .build()

            val notificationId = NOTIFICATION_ID_BASE + index
            if (index == 0) {
                startForegroundWithMediaType(notificationId, notification)
            } else {
                notifySecondary(notificationId, notification)
            }
        }

        cancelExtraNotifications(keepCount = visibleDevices.size)
    }

    private fun updateSessionMetadata(
        session: MediaSessionCompat,
        device: RemoteDevicePayload,
    ) {
        val metadata = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, device.title)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, device.artistWithVolume())
            .putString(MediaMetadataCompat.METADATA_KEY_ALBUM, device.deviceName)
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, device.durationMs)
            .putBitmap(
                MediaMetadataCompat.METADATA_KEY_ALBUM_ART,
                device.resolveArtworkBitmap(),
            )
            .build()
        session.setMetadata(metadata)
    }

    private fun updateSessionPlaybackState(
        session: MediaSessionCompat,
        device: RemoteDevicePayload,
    ) {
        val stateCode = when (device.status) {
            "playing" -> PlaybackStateCompat.STATE_PLAYING
            "paused" -> PlaybackStateCompat.STATE_PAUSED
            "buffering" -> PlaybackStateCompat.STATE_BUFFERING
            else -> PlaybackStateCompat.STATE_STOPPED
        }
        val speed = if (device.isPlaying) 1.0f else 0.0f
        var actions = PlaybackStateCompat.ACTION_PLAY_PAUSE
        if (device.canPlay) actions = actions or PlaybackStateCompat.ACTION_PLAY
        if (device.canPause) actions = actions or PlaybackStateCompat.ACTION_PAUSE
        if (device.canSkipNext) actions = actions or PlaybackStateCompat.ACTION_SKIP_TO_NEXT
        if (device.canSkipPrevious) actions = actions or PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS
        if (device.canSeek) actions = actions or PlaybackStateCompat.ACTION_SEEK_TO

        val builder = PlaybackStateCompat.Builder()
            .setActions(actions)
            .setState(stateCode, device.estimatedPositionMs(), speed)

        builder.addCustomAction(
            PlaybackStateCompat.CustomAction.Builder(
                CUSTOM_VOLUME_DOWN,
                "Volume down",
                R.drawable.ic_volume_down,
            ).build(),
        )
        builder.addCustomAction(
            PlaybackStateCompat.CustomAction.Builder(
                CUSTOM_VOLUME_UP,
                "Volume up",
                R.drawable.ic_volume_up,
            ).build(),
        )
        builder.addCustomAction(
            PlaybackStateCompat.CustomAction.Builder(
                CUSTOM_DISMISS_REVOKE,
                "Disconnect",
                R.drawable.ic_close,
            ).build(),
        )

        session.setPlaybackState(builder.build())
    }

    private fun startForegroundWithMediaType(id: Int, notification: Notification) {
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        } else {
            0
        }
        ServiceCompat.startForeground(this, id, notification, type)
    }

    private fun notifySecondary(id: Int, notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        try {
            NotificationManagerCompat.from(this).notify(id, notification)
        } catch (_: SecurityException) {
        }
    }

    private fun cancelExtraNotifications(keepCount: Int) {
        val manager = NotificationManagerCompat.from(this)
        for (offset in keepCount until MAX_VARIANT_C_NOTIFICATIONS) {
            manager.cancel(NOTIFICATION_ID_BASE + offset)
        }
    }

    private fun releaseAllSessions() {
        releaseVariantBSession()
        releaseVariantCSessions()
    }

    private fun releaseVariantBSession() {
        variantBSession?.let {
            it.isActive = false
            it.release()
        }
        variantBSession = null
    }

    private fun releaseVariantCSessions() {
        for (session in variantCSessions) {
            session.isActive = false
            session.release()
        }
        variantCSessions.clear()
    }

    private fun createActionPendingIntent(
        requestCode: Int,
        command: String,
        deviceId: String?,
    ): PendingIntent {
        val intent = Intent(this, ZyncRemoteService::class.java).apply {
            action = ACTION_COMMAND
            putExtra(EXTRA_COMMAND, command)
            if (deviceId != null) {
                putExtra(EXTRA_DEVICE_ID, deviceId)
            }
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            PendingIntent.getForegroundService(this, requestCode, intent, flags)
        } else {
            PendingIntent.getService(this, requestCode, intent, flags)
        }
    }

    private fun createOpenAppPendingIntent(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getActivity(this, 100, intent, flags)
    }

    private fun acquireActionWakeLock() {
        val lock = wakeLock ?: powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "zync:notification_action",
        ).apply {
            setReferenceCounted(false)
            wakeLock = this
        }
        if (!lock.isHeld) {
            lock.acquire(5_000L)
        }
    }

    private fun releaseWakeLock() {
        wakeLock?.let {
            if (it.isHeld) {
                it.release()
            }
        }
        wakeLock = null
    }
}
