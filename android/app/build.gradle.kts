import java.util.Properties
import java.io.FileInputStream
import java.util.Base64

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
}

// CR-25.1 – two builds from the same code: --dart-define=DISTRIBUTION=github
// (default: self-update from GitHub releases) or =play (Google Play in-app
// updates; no install permission and no download code). Flutter passes the
// dart-defines to Gradle base64-encoded in the "dart-defines" property.
val distribution: String = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.mapNotNull { runCatching { String(Base64.getDecoder().decode(it)) }.getOrNull() }
    ?.firstOrNull { it.startsWith("DISTRIBUTION=") }
    ?.substringAfter("=")
    ?: "github"
val isPlayBuild = distribution == "play"

// The GitHub build's manifest = the main manifest plus src/github/*.xml at
// the two marked places (written before the build; the Play build uses the
// main manifest unchanged).
fun githubManifest(): File {
    val main = file("src/main/AndroidManifest.xml").readText()
    val out = layout.buildDirectory.file("generated/distribution/AndroidManifest.xml").get().asFile
    out.parentFile.mkdirs()
    out.writeText(
        main.replace("<!-- @github-permissions -->", file("src/github/permissions.xml").readText().trimEnd())
            .replace("<!-- @github-application -->", file("src/github/application.xml").readText().trimEnd())
    )
    return out
}

// Release signing: android/key.properties (never committed). See docs/RELEASE.md.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.redwanhridoy.diupulse"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Needed by flutter_local_notifications (java.time on older Android).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Permanent once published on Google Play (Build Request Form B1.1).
        applicationId = "com.redwanhridoy.diupulse"
        minSdk = 24          // Android 7.0 (B2.13)
        targetSdk = 36       // Android 16 – required by Google Play from 31 Aug 2026
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    sourceSets {
        getByName("main") {
            java.srcDir(if (isPlayBuild) "src/play/kotlin" else "src/github/kotlin")
            if (!isPlayBuild) manifest.srcFile(githubManifest())
        }
    }

    buildTypes {
        release {
            // Uses your upload key when android/key.properties exists,
            // otherwise the debug key so `flutter run --release` still works.
            signingConfig = if (keystorePropertiesFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // CR-25.7 – Google Play in-app updates, Play build only.
    if (isPlayBuild) implementation("com.google.android.play:app-update:2.1.0")
}

flutter {
    source = "../.."
}
