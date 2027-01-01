package org.snonux.bg_tutor

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bg_tutor/lesson")
        LessonService.onStopRequested = { channel.invokeMethod("stop", null) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> requestStart(result)
                "stop" -> {
                    stopService(Intent(this, LessonService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun requestStart(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            permissionResult = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 807)
        } else {
            startLesson(result)
        }
    }

    private fun startLesson(result: MethodChannel.Result) {
        val intent = Intent(this, LessonService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
            result.success(true)
        } catch (_: RuntimeException) {
            result.success(false)
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != 807) return
        val pending = permissionResult ?: return
        permissionResult = null
        if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) startLesson(pending)
        else pending.success(false)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        LessonService.onStopRequested = null
        stopService(Intent(this, LessonService::class.java))
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
