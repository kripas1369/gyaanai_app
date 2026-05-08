package com.example.gyaanai

import android.app.Application
import android.util.Log

/**
 * Loads LiteRT-LM JNI libraries before Dart FFI runs.
 *
 * flutter_gemma calls stream_proxy_load_global("libLiteRtLm.so") with a basename-only path.
 * That often fails on-device because the linker does not resolve that string against the
 * app's nativeLibraryDir. flutter_gemma preloads with absolute paths on Linux but not on
 * Android. Loading the dependency chain via [System.loadLibrary] registers the modules so
 * the later RTLD_GLOBAL dlopen can succeed.
 */
class GyaanAiApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        preloadLiteRtChain()
    }

    companion object {
        private const val TAG = "GyaanAiLiteRt"

        @JvmStatic
        fun preloadLiteRtChain() {
            fun loadOptional(name: String) {
                try {
                    System.loadLibrary(name)
                    Log.i(TAG, "preloaded (optional) $name")
                } catch (e: UnsatisfiedLinkError) {
                    Log.w(TAG, "optional native lib $name: ${e.message}")
                }
            }

            fun loadRequired(name: String) {
                System.loadLibrary(name)
                Log.i(TAG, "preloaded (required) $name")
            }

            try {
                loadRequired("GemmaModelConstraintProvider")
                loadOptional("LiteRtWebGpuAccelerator")
                loadOptional("LiteRtGpuAccelerator")
                loadOptional("LiteRtOpenClAccelerator")
                loadRequired("LiteRtLm")
            } catch (e: UnsatisfiedLinkError) {
                Log.e(TAG, "LiteRT preload failed — .litertlm FFI may not work", e)
            }
        }
    }
}
