import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is configured via android/key.properties (git-ignored).
// See android/key.properties.example. When that file is absent we fall back to
// the debug keystore so `flutter run --release` still works locally — but such
// a build must NEVER be published, since the debug key is public and shared
// across every machine.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.ghostkey.ghostkey"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.ghostkey.ghostkey"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // local_auth + flutter_secure_storage (encryptedSharedPreferences) +
        // biometric APIs require API 23+. The previous code claimed to bump
        // this but actually passed flutter.minSdkVersion through unchanged, so
        // on a toolchain whose default minSdk is < 23 the secure-storage
        // encryption layer would fail at runtime. Enforce the floor explicitly.
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    applicationVariants.all {
        outputs.all {
            val output = this as com.android.build.gradle.internal.api.ApkVariantOutputImpl
            output.outputFileName = "GhostKey.apk"
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = keystoreProperties["storeFile"]?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                // Local-only fallback. Fail loudly so a debug-signed artifact
                // can't be shipped by accident: `flutter build apk --release`
                // without key.properties will warn here.
                logger.warn(
                    "WARNING: android/key.properties not found — signing the " +
                    "release build with the DEBUG key. Do not publish this artifact."
                )
                signingConfigs.getByName("debug")
            }
            // Recommended next step (needs device testing with Flutter/plugin
            // keep-rules): enable R8 + resource shrinking for a smaller, harder
            // to reverse release:
            //   isMinifyEnabled = true
            //   isShrinkResources = true
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // BiometricPrompt + BiometricManager, used by MainActivity to gate the
    // Android Keystore private-key decrypt that unwraps the vault key.
    implementation("androidx.biometric:biometric:1.1.0")
}
