import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.net.URI
import java.util.Base64

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "fule.stat"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "fule.stat"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// Flutter sends --dart-define/--dart-define-from-file values as Base64 entries.
// Stop an unconfigured release before it can become a disabled sign-in APK.
val validateReleaseClientConfig by tasks.registering {
    doLast {
        val defines = (project.findProperty("dart-defines") as? String).orEmpty()
            .split(',').filter { it.isNotBlank() }.associate { encoded ->
                val entry = String(Base64.getDecoder().decode(encoded), Charsets.UTF_8)
                val separator = entry.indexOf('=')
                if (separator < 1) throw GradleException("Invalid Flutter build definition")
                entry.substring(0, separator) to entry.substring(separator + 1)
            }
        val url = defines["SUPABASE_URL"].orEmpty()
        val key = defines["SUPABASE_PUBLISHABLE_KEY"].orEmpty()
        val uri = runCatching { URI(url) }.getOrNull()
        if (uri?.scheme != "https" || uri.host.isNullOrBlank() || uri.userInfo != null ||
            !key.startsWith("sb_publishable_") || key.length <= "sb_publishable_".length) {
            throw GradleException(
                "Release requires the Supabase URL and publishable key. " +
                "Build with --dart-define-from-file=config/supabase.local.json. " +
                "Never use a service-role or secret key in an Android build."
            )
        }
        val mode = defines["BACKEND_MODE"] ?: "supabase"
        if (mode !in listOf("supabase", "demo")) {
            throw GradleException("Unsupported release backend mode")
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(validateReleaseClientConfig)
}

kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
