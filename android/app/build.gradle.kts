plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.jumia.jumia"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.jumia.jumia"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // FlutterPlugin applies PLATFORM_ABI_LIST (armeabi-v7a, arm64-v8a, x86_64)
        // to defaultConfig.ndk when --split-per-abi is not used, and AGP unions
        // buildType.ndk with defaultConfig.ndk. Restrict defaultConfig.ndk to
        // arm64-v8a for non-split assemble*Release APK builds so transitive AARs
        // (io.github.webrtc-sdk:android, jni) exclude x86_64/armeabi-v7a, while
        // keeping debug builds (emulators), --split-per-abi, and AAB bundles intact.
        if (!project.hasProperty("split-per-abi") &&
            gradle.startParameter.taskNames.any {
                it.contains("assemble", ignoreCase = true) &&
                    it.contains("Release", ignoreCase = true)
            }
        ) {
            ndk {
                abiFilters.clear()
                abiFilters.add("arm64-v8a")
            }
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")

            // Enable R8 code shrinking/optimization and unused resource removal.
            // Plugin consumer ProGuard rules (flutter_webrtc, jni, jni_flutter) merge automatically.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
