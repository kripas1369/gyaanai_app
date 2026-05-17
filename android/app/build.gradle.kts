plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.io.File

android {
    namespace = "com.example.gyaanai"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    // LiteRT-LM loads via Dart FFI (dlopen / RTLD_GLOBAL). Extracting JNI libs from the APK
    // avoids "library not found" when the loader does not map them from the zip directly.
    packaging {
        jniLibs {
            useLegacyPackaging = true
            // GyaanAi uses LiteRT-LM (.litertlm) only — not plugin RAG / vision / MediaPipe GenAI JNI.
            excludes += setOf(
                "**/libgecko_embedding_model_jni.so",
                "**/libgemma_embedding_model_jni.so",
                "**/libmediapipe_tasks_vision_jni.so",
                "**/libmediapipe_tasks_vision_image_generator_jni.so",
                "**/libimagegenerator_gpu.so",
                "**/libtext_chunker_jni.so",
                "**/libsqlite_vector_store_jni.so",
                "**/libllm_inference_engine_jni.so",
            )
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.gyaanai"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-android-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Real devices + ARM64 emulators only; drops ~70MB of x86/x86_64 + armeabi-v7a natives.
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            // Use custom rules to prevent R8 from failing on missing MediaPipe proto classes.
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    // LiteRT-LM native libs depend on the C++ runtime. Ensure `libc++_shared.so`
    // is packaged for arm64 so dlopen doesn't fail with missing `_Unwind_Resume`.
    sourceSets {
        getByName("main") {
            jniLibs.srcDir(file("$buildDir/generated/jniLibs"))
        }
    }
}

fun hostTag(): String {
    val os = System.getProperty("os.name").lowercase()
    val isMac = os.contains("mac") || os.contains("darwin")
    val isLinux = os.contains("linux")
    val isWindows = os.contains("win")
    return when {
        // The Android NDK still commonly ships macOS prebuilts under darwin-x86_64
        // even on Apple Silicon machines.
        isMac -> "darwin-x86_64"
        isLinux -> "linux-x86_64"
        isWindows -> "windows-x86_64"
        else -> "darwin-x86_64"
    }
}

val copyLibcxxShared by tasks.registering {
    // Don't use Gradle's Copy task here: if `from()` doesn't exist it becomes NO-SOURCE
    // and is skipped, which hides the real problem. Do an explicit copy + validation.
    doLast {
        val sdkDir = run {
            val env = System.getenv("ANDROID_HOME")
                ?: System.getenv("ANDROID_SDK_ROOT")
            if (env != null && env.isNotBlank()) File(env) else File(System.getProperty("user.home"), "Library/Android/sdk")
        }
        val ndkDir = android.ndkDirectory
            ?: File(sdkDir, "ndk/${android.ndkVersion}")

        val lib = File(
            ndkDir,
            "toolchains/llvm/prebuilt/${hostTag()}/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so",
        )
        if (!lib.exists()) {
            throw GradleException("Missing libc++_shared.so at: $lib (NDK: $ndkDir, SDK: $sdkDir)")
        }

        val outDir = File(buildDir, "generated/jniLibs/arm64-v8a")
        outDir.mkdirs()
        val out = File(outDir, "libc++_shared.so")
        lib.copyTo(out, overwrite = true)
        logger.lifecycle("✅ Copied libc++_shared.so -> $out")
    }
}

listOf("preDebugBuild", "preReleaseBuild").forEach { name ->
    tasks.matching { it.name == name }.configureEach {
        dependsOn(copyLibcxxShared)
    }
}

// Be explicit: ensure the copy runs before the JNI libs merge step too.
tasks.matching { it.name.endsWith("JniLibFolders") }.configureEach {
    dependsOn(copyLibcxxShared)
}

flutter {
    source = "../.."
}
