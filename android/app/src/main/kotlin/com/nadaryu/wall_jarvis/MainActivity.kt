package com.nadaryu.wall_jarvis

import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 点灯時刻に画面が点いたとき、スワイプ式のロック画面の上にこの画面をそのまま出すため。
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Dart側（KeepAwakeController）から次の点灯時刻を予約・取り消すためのチャンネル。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ScreenWake.CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        val at = call.argument<Number>("epochMillis")?.toLong()
                        if (at == null) {
                            result.error("bad_args", "epochMillis is required", null)
                        } else {
                            ScreenWake.schedule(this, at)
                            result.success(null)
                        }
                    }
                    "cancel" -> {
                        ScreenWake.cancel(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
