package com.example.gyaanai

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "gyaanai/native",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "nativeLibraryDir" -> {
                    val dir = applicationInfo.nativeLibraryDir
                    result.success(dir)
                }
                "preloadLiteRt" -> {
                    val dir = applicationInfo.nativeLibraryDir
                    GyaanAiApplication.preloadLiteRtChain(dir)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
