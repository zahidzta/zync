package dev.zync.zync.notification

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

object ZyncAndroidBridge : MethodChannel.MethodCallHandler {
    private const val CHANNEL_NAME = "dev.zync.zync/android_notification"
    private const val REQUEST_POST_NOTIFICATIONS = 4102

    private val mainHandler = Handler(Looper.getMainLooper())

    private var appContext: Context? = null
    private var attachedEngine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var activityRef: WeakReference<Activity>? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    @Volatile
    var currentVariant: NotificationVariantMode = NotificationVariantMode.B
        private set

    @Volatile
    var currentActiveIndex: Int = 0
        private set

    @Volatile
    var currentDevices: List<RemoteDevicePayload> = emptyList()
        private set

    @Synchronized
    fun attach(context: Context, engine: FlutterEngine) {
        appContext = context.applicationContext
        if (attachedEngine === engine && channel != null) {
            return
        }
        attachedEngine = engine
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL_NAME).apply {
            setMethodCallHandler(this@ZyncAndroidBridge)
        }
    }

    fun setActivity(activity: Activity?) {
        activityRef = if (activity != null) WeakReference(activity) else null
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_POST_NOTIFICATIONS) {
            return false
        }
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val pending = pendingPermissionResult
        pendingPermissionResult = null
        pending?.success(granted)
        return true
    }

    fun emitAction(
        action: String,
        deviceId: String? = null,
        positionMs: Long? = null,
    ) {
        val args = HashMap<String, Any?>().apply {
            put("action", action)
            if (deviceId != null) {
                put("deviceId", deviceId)
            }
            if (positionMs != null) {
                put("positionMs", positionMs)
            }
        }
        mainHandler.post {
            channel?.invokeMethod("onNotificationAction", args)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = appContext
        if (context == null) {
            result.error("no_context", "Application context unavailable.", null)
            return
        }

        when (call.method) {
            "startOrUpdateNotification" -> {
                val variant = NotificationVariantMode.fromCode(call.argument<String>("variant"))
                val activeIndex = call.argument<Int>("activeIndex") ?: 0
                val rawDevices = call.argument<List<*>>("devices").orEmpty()
                val parsedDevices = rawDevices.mapNotNull { item ->
                    (item as? Map<*, *>)?.let { RemoteDevicePayload.fromMap(it) }
                }

                currentVariant = variant
                currentDevices = parsedDevices
                currentActiveIndex = if (parsedDevices.isEmpty()) {
                    0
                } else {
                    ((activeIndex % parsedDevices.size) + parsedDevices.size) % parsedDevices.size
                }

                val intent = Intent(context, ZyncRemoteService::class.java).apply {
                    action = ZyncRemoteService.ACTION_UPDATE
                }
                ContextCompat.startForegroundService(context, intent)
                result.success(true)
            }

            "stopNotification" -> {
                val intent = Intent(context, ZyncRemoteService::class.java).apply {
                    action = ZyncRemoteService.ACTION_STOP
                }
                context.startService(intent)
                result.success(true)
            }

            "getNotificationStatus" -> {
                result.success(buildStatusMap(context))
            }

            "requestNotificationPermission" -> {
                handleRequestNotificationPermission(context, result)
            }

            "openBatteryOptimizationSettings" -> {
                openBatterySettings(context)
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun buildStatusMap(context: Context): Map<String, Any> {
        val notificationsEnabled = NotificationManagerCompat.from(context).areNotificationsEnabled()
        val postNotificationsGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val ignoringBatteryOptimizations =
            powerManager.isIgnoringBatteryOptimizations(context.packageName)

        return mapOf(
            "notificationsEnabled" to notificationsEnabled,
            "postNotificationsGranted" to postNotificationsGranted,
            "ignoringBatteryOptimizations" to ignoringBatteryOptimizations,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    private fun handleRequestNotificationPermission(
        context: Context,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val alreadyGranted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (alreadyGranted) {
            result.success(true)
            return
        }
        val activity = activityRef?.get()
        if (activity == null) {
            result.success(false)
            return
        }
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_POST_NOTIFICATIONS,
        )
    }

    private fun openBatterySettings(context: Context) {
        val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            context.startActivity(intent)
        } catch (_: Exception) {
            val fallback = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", context.packageName, null),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(fallback)
        }
    }
}
