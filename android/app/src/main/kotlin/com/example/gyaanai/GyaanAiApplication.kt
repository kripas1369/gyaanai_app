package com.example.gyaanai

import android.app.Application
import android.os.Build
import android.util.Log
import java.io.File

/**
 * Preload LiteRT-LM JNI libraries before Dart FFI runs.
 *
 * flutter_gemma's FFI client calls `dlopen("libLiteRtLm.so", RTLD_GLOBAL)` by basename.
 * On Android, basename dlopen does not search the app's nativeLibraryDir from arbitrary
 * threads, so the call returns NULL with the opaque error
 *   "Failed to load libLiteRtLm.so with RTLD_GLOBAL"
 * unless the lib is already in the process address space when Dart runs.
 *
 * We force-load the libs from absolute paths via [System.load] (more reliable than
 * [System.loadLibrary] — bypasses any classloader/namespace nuance) so the subsequent
 * Dart FFI dlopen finds the existing handle.
 */
class GyaanAiApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        preloadLiteRtChain(applicationInfo.nativeLibraryDir)
    }

    companion object {
        private const val TAG = "GyaanAiLiteRt"

        @JvmStatic
        fun preloadLiteRtChain(nativeDir: String) {
            Log.i(TAG, "SUPPORTED_ABIS = ${Build.SUPPORTED_ABIS?.joinToString()}")
            Log.i(TAG, "nativeLibraryDir = $nativeDir")
            File(nativeDir).listFiles()?.forEach {
                Log.i(TAG, "  found: ${it.name} (${it.length()} bytes)")
            } ?: Log.e(TAG, "  nativeLibraryDir is empty or unreadable!")

            // Order matters: dependencies first.
            // libLiteRtLm.so → NEEDED libGemmaModelConstraintProvider.so
            // GPU accelerators are dlopen'd by LiteRtLm at runtime, so preloading
            // them puts their symbols in RTLD_DEFAULT for that lookup.
            val required = listOf(
                "libc++_shared.so",
                "libGemmaModelConstraintProvider.so",
                "libStreamProxy.so",
                "libLiteRtLm.so",
            )
            val optional = listOf(
                "libLiteRtGpuAccelerator.so",
                "libLiteRtOpenClAccelerator.so",
                "libLiteRtTopKOpenClSampler.so",
                "libLiteRtWebGpuAccelerator.so",
                "libLiteRtTopKWebGpuSampler.so",
            )

            for (name in required) {
                val path = "$nativeDir/$name"
                if (!File(path).exists()) {
                    Log.e(TAG, "REQUIRED lib missing on disk: $path — JNI extraction failed")
                    continue
                }
                try {
                    System.load(path)
                    Log.i(TAG, "preloaded (required) $name from $path")
                } catch (t: Throwable) {
                    // Catching Throwable instead of just UnsatisfiedLinkError so we
                    // see SecurityException / IOException / anything else — the old
                    // catch swallowed only one exception type and left the rest as
                    // silent crashes that surfaced later as the dlopen NULL.
                    Log.e(TAG, "REQUIRED preload failed: $name", t)
                }
            }

            for (name in optional) {
                val path = "$nativeDir/$name"
                if (!File(path).exists()) {
                    Log.w(TAG, "optional lib missing on disk: $path")
                    continue
                }
                try {
                    System.load(path)
                    Log.i(TAG, "preloaded (optional) $name")
                } catch (t: Throwable) {
                    Log.w(TAG, "optional preload failed: $name — ${t.message}")
                }
            }
        }
    }
}
