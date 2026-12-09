import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ch.zerokool.pictscher"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ch.zerokool.pictscher"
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

    // Fester Schlüssel, damit jede neue APK die alte als Update ersetzt.
    // Lokal aus android/key.properties, auf GitHub aus den Umgebungsvariablen PZ_SIGNATUR_*.
    // Fehlt beides, wird mit dem Debug-Schlüssel signiert (nur zum Ausprobieren).
    val schluessel = Properties().apply {
        val datei = rootProject.file("key.properties")
        if (datei.exists()) FileInputStream(datei).use { load(it) }
        System.getenv("PZ_SIGNATUR_DATEI")?.let { put("storeFile", it) }
        System.getenv("PZ_SIGNATUR_PASSWORT")?.let { put("storePassword", it); put("keyPassword", it) }
        System.getenv("PZ_SIGNATUR_ALIAS")?.let { put("keyAlias", it) }
    }
    val mitSchluessel = schluessel.getProperty("storeFile") != null

    signingConfigs {
        if (mitSchluessel) {
            create("release") {
                storeFile = file(schluessel.getProperty("storeFile"))
                storePassword = schluessel.getProperty("storePassword")
                keyAlias = schluessel.getProperty("keyAlias") ?: "pictscher"
                keyPassword = schluessel.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (mitSchluessel) "release" else "debug")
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
