import java.util.Properties

// --- Release signing -------------------------------------------------------
// Signing material is loaded from android/key.properties (git-ignored).
// The keystore file itself lives OUTSIDE the repository
// (default: %USERPROFILE%\attendance-keystore\attendance-release.jks) and must
// never be committed or shared. A Release build without valid signing
// material fails configuration with an actionable error; it must never
// silently fall back to the debug keystore.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

// Resolved keystore path: absolute, or relative to the android/app module.
val releaseStoreFile: java.io.File? =
    (keystoreProperties["storeFile"] as String?)?.let { file(it) }

val releaseSigningReady =
    keystorePropertiesFile.exists() &&
    keystoreProperties["storePassword"] is String &&
    keystoreProperties["keyAlias"] is String &&
    keystoreProperties["keyPassword"] is String &&
    releaseStoreFile != null &&
    releaseStoreFile.exists()

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.attendance"
    compileSdk = flutter.compileSdkVersion
    // The flutter-jni plugin builds native code (libdartjni.so, packaged
    // into every ABI of the APK), and it requires NDK 28.2.x. NDK 27 is
    // still installed for other tooling, but pinning this stops Gradle
    // from mixing two NDK versions across the app and the jni module.
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            // Populated only when the signing material is present; the
            // release build type below refuses to build otherwise.
            if (releaseSigningReady) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = releaseStoreFile
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    // Ship for 64-bit ARM phones only: Shorebird builds one APK for every
    // ABI, and the face libraries (ONNX Runtime, ML Kit) add ~45 MB per
    // extra ABI. Flutter overrides build-type abiFilters, so the other
    // ABIs' native libraries are dropped at packaging instead.
    packaging {
        jniLibs {
            excludes += listOf("lib/x86_64/**", "lib/armeabi-v7a/**", "lib/x86/**")
        }
    }

    defaultConfig {
        // Production identity approved in Phase 1 (was: com.example.attendance).
        applicationId = "com.example.attendance"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Fail fast and visibly: a Release build must NEVER silently
            // fall back to the debug keystore.
            // Only when a release task actually runs: this block is
            // configured for debug builds too, which must keep working.
            val buildingRelease = gradle.startParameter.taskNames
                .any { it.contains("release", ignoreCase = true) }
            if (!releaseSigningReady && buildingRelease) {
                val expectedProps = rootProject.file("key.properties").absolutePath
                val expectedKeystore = releaseStoreFile?.absolutePath
                    ?: "the path written in key.properties (storeFile)"
                throw org.gradle.api.GradleException(
                    "RELEASE SIGNING NOT CONFIGURED for com.example.attendance.\n" +
                        "Missing or unreadable:\n" +
                        "  1) Signing properties file: $expectedProps\n" +
                        "  2) Keystore file: $expectedKeystore\n" +
                        "Create/restore both (Phase 1 instructions), then rebuild."
                )
            }
            if (releaseSigningReady) {
                signingConfig = signingConfigs.getByName("release")
            }
            
            // Enable minification for smaller APK
            isMinifyEnabled = true
            isShrinkResources = true
            
            // Use default ProGuard rules
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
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
