package dev.zync.zync

import android.content.Context
import android.os.Bundle
import dev.zync.zync.media.ZyncAndroidMediaBridge
import dev.zync.zync.notification.ZyncAndroidBridge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache

class MainActivity : FlutterActivity() {
    companion object {
        private const val ENGINE_ID = "zync_main_engine"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ZyncAndroidBridge.setActivity(this)
    }

    override fun onDestroy() {
        ZyncAndroidBridge.setActivity(null)
        super.onDestroy()
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        return FlutterEngineCache.getInstance().get(ENGINE_ID)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        val cache = FlutterEngineCache.getInstance()
        if (!cache.contains(ENGINE_ID)) {
            cache.put(ENGINE_ID, flutterEngine)
            super.configureFlutterEngine(flutterEngine)
        }
        ZyncAndroidBridge.attach(applicationContext, flutterEngine)
        ZyncAndroidMediaBridge.attach(applicationContext, flutterEngine)
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (ZyncAndroidBridge.onRequestPermissionsResult(requestCode, grantResults)) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
