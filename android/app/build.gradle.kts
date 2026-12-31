import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Every build is signed with one key, so updates install over each other.
// The key lives outside the project. Make it with tool/make_key.sh.
val signingDir = File(
    System.getenv("HANDLE_SIGNING_DIR")
        ?: "${System.getProperty("user.home")}/.local/share/handle-signing",
)
val signing = Properties().apply {
    val file = File(signingDir, "key.properties")
    if (!file.exists()) throw GradleException("No signing key in $signingDir. Run tool/make_key.sh.")
    file.inputStream().use { load(it) }
}

android {
    namespace = "dev.handle.handle"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.handle.handle"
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
        create("handle") {
            storeFile = File(signingDir, "handle.p12")
            storePassword = signing.getProperty("password")
            keyAlias = "handle"
            keyPassword = signing.getProperty("password")
        }
    }

    buildTypes {
        all { signingConfig = signingConfigs.getByName("handle") }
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
