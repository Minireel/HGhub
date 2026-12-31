package com.hghub.hghub

import android.app.UiModeManager
import android.content.Context
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private external fun initializeHpp(application: Context): Boolean

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val prefs = getSharedPreferences("appearance", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hghub/window")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "dataDirectory" -> result.success(filesDir.absolutePath)
                    "openHpp" -> {
                        System.loadLibrary("hpp_flutter")
                        check(initializeHpp(applicationContext)) { "Cannot initialize the HPP Android context" }
                        result.success(filesDir.resolve("hpp").absolutePath)
                    }
                    "accent" -> result.success(
                        if (Build.VERSION.SDK_INT >= 31)
                            getColor(android.R.color.system_accent1_600).toLong() and 0xffffffffL
                        else null
                    )
                    "readDark" -> result.success(prefs.getBoolean("dark", false))
                    "dark" -> {
                        val dark = call.arguments as Boolean?
                        if (dark != null) prefs.edit().putBoolean("dark", dark).apply()
                        if (Build.VERSION.SDK_INT >= 31) {
                            getSystemService(UiModeManager::class.java).setApplicationNightMode(
                                when (dark) {
                                    true -> UiModeManager.MODE_NIGHT_YES
                                    false -> UiModeManager.MODE_NIGHT_NO
                                    null -> UiModeManager.MODE_NIGHT_AUTO
                                }
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
