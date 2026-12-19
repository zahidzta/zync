package dev.zync.zync.media

import android.content.ComponentName
import android.content.Context
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.service.notification.NotificationListenerService

/**
 * System-bound NotificationListenerService required by Android to observe and
 * control external MediaSession controllers via MediaSessionManager.
 */
class ZyncMediaListenerService : NotificationListenerService() {
    private var sessionManager: MediaSessionManager? = null
    private val sessionsChangedListener =
        MediaSessionManager.OnActiveSessionsChangedListener { controllers ->
            ZyncAndroidMediaBridge.onActiveSessionsUpdated(
                applicationContext,
                controllers.orEmpty(),
            )
        }

    override fun onListenerConnected() {
        super.onListenerConnected()
        registerSessionListener()
    }

    override fun onListenerDisconnected() {
        unregisterSessionListener()
        ZyncAndroidMediaBridge.onActiveSessionsUpdated(applicationContext, emptyList())
        super.onListenerDisconnected()
    }

    override fun onDestroy() {
        unregisterSessionListener()
        super.onDestroy()
    }

    private fun registerSessionListener() {
        val manager = getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
            ?: return
        sessionManager = manager
        val component = ComponentName(this, ZyncMediaListenerService::class.java)
        try {
            manager.removeOnActiveSessionsChangedListener(sessionsChangedListener)
            manager.addOnActiveSessionsChangedListener(sessionsChangedListener, component)
            val current = manager.getActiveSessions(component)
            ZyncAndroidMediaBridge.onActiveSessionsUpdated(applicationContext, current)
        } catch (_: SecurityException) {
            // Notification access has not been granted by the user yet.
            ZyncAndroidMediaBridge.onActiveSessionsUpdated(applicationContext, emptyList())
        }
    }

    private fun unregisterSessionListener() {
        val manager = sessionManager ?: return
        try {
            manager.removeOnActiveSessionsChangedListener(sessionsChangedListener)
        } catch (_: Exception) {
            // Ignore cleanup errors during service teardown.
        }
        sessionManager = null
    }
}
