plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from environment variables (set by CI from GitHub
// Secrets; see README.md "Releasing"). Unset locally -> debug signing fallback.
val releaseKeystoreFile = System.getenv("PLATED_KEYSTORE_FILE")
val releaseKeystorePassword = System.getenv("PLATED_KEYSTORE_PASSWORD")
val releaseKeyAlias = System.getenv("PLATED_KEY_ALIAS")
val releaseKeyPassword = System.getenv("PLATED_KEY_PASSWORD")
val hasReleaseSigning =
    listOf(releaseKeystoreFile, releaseKeystorePassword, releaseKeyAlias, releaseKeyPassword)
        .any { it != null }

if (hasReleaseSigning) {
    require(
        releaseKeystoreFile != null && releaseKeystorePassword != null &&
            releaseKeyAlias != null && releaseKeyPassword != null,
    ) {
        "Release signing requires PLATED_KEYSTORE_FILE, PLATED_KEYSTORE_PASSWORD, " +
            "PLATED_KEY_ALIAS and PLATED_KEY_PASSWORD to all be set."
    }
}

android {
    namespace = "com.hoid.castiron"
    // receive_sharing_intent 1.9 declares compileSdk 37 (AAR metadata check
    // fails below that); keep Flutter's default when a future Flutter raises it.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.hoid.castiron"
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
    }

    signingConfigs {
        create("release") {
            if (hasReleaseSigning) {
                storeFile = file(releaseKeystoreFile!!)
                storePassword = releaseKeystorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // ML Kit text recognition needs -dontwarn rules for the script
            // option classes it references but we don't ship (Latin only).
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig =
                if (hasReleaseSigning) {
                    signingConfigs.getByName("release")
                } else {
                    // Local development fallback so `flutter run --release` works.
                    signingConfigs.getByName("debug")
                }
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
