import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing. Credentials come from android/key.properties (git-ignored, never
// committed; see android/key.properties.example) or, if that file is absent, from the
// environment variables POSECAM_STORE_FILE, POSECAM_STORE_PASSWORD, POSECAM_KEY_ALIAS and
// POSECAM_KEY_PASSWORD (for CI or a password manager). See README "Release signing".
//
// Without credentials, release builds fall back to the debug key so local
// `flutter build apk --release` still works; such APKs must not be distributed. Pass
// -Pposecam.requireReleaseKey=true (or set POSECAM_REQUIRE_RELEASE_KEY=true) to make a
// missing or incomplete release key a build error instead.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) {
        file.inputStream().use { load(it) }
    } else {
        mapOf(
            "storeFile" to "POSECAM_STORE_FILE",
            "storePassword" to "POSECAM_STORE_PASSWORD",
            "keyAlias" to "POSECAM_KEY_ALIAS",
            "keyPassword" to "POSECAM_KEY_PASSWORD",
        ).forEach { (key, env) -> System.getenv(env)?.takeIf { it.isNotBlank() }?.let { setProperty(key, it) } }
    }
}
val signingKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val missingSigningKeys = signingKeys.filter { keystoreProperties.getProperty(it).isNullOrBlank() }
val hasReleaseKeystore = missingSigningKeys.isEmpty()
val requireReleaseKey = (findProperty("posecam.requireReleaseKey") as String?)?.toBoolean() == true ||
    System.getenv("POSECAM_REQUIRE_RELEASE_KEY")?.toBoolean() == true
if (missingSigningKeys.size in 1 until signingKeys.size) {
    throw GradleException("PoseCam release signing is incomplete; missing: ${missingSigningKeys.joinToString()}")
}
if (hasReleaseKeystore) {
    val store = rootProject.file(keystoreProperties.getProperty("storeFile"))
    if (!store.exists()) throw GradleException("PoseCam release keystore not found: $store")
}

// AdMob IDs. Google's sample IDs show test ads only. For store builds put the real IDs in
// ads.json at the project root (git-ignored; copy ads.example.json) and build with
// `--dart-define-from-file=ads.json` (tool/build_release.ps1 does both). The app ID can also
// come from -Pposecam.admobAppId or the POSECAM_ADMOB_APP_ID environment variable.
//
// -Pposecam.requireRealAds=true (or POSECAM_REQUIRE_REAL_ADS=true) makes sample or missing IDs
// a build error, for the app ID here and for the three ad unit IDs passed to Dart.
val admobSampleIds = setOf(
    "ca-app-pub-3940256099942544~3347511713",
    "ca-app-pub-3940256099942544/9214589741",
    "ca-app-pub-3940256099942544/1033173712",
    "ca-app-pub-3940256099942544/5224354917",
)
val admobSampleAppId = "ca-app-pub-3940256099942544~3347511713"
@Suppress("UNCHECKED_CAST")
val adsFile: Map<String, Any?> = rootProject.file("../ads.json").let { f ->
    if (f.exists()) groovy.json.JsonSlurper().parse(f) as Map<String, Any?> else emptyMap()
}
val admobAppId: String = (project.findProperty("posecam.admobAppId") as String?)
    ?: System.getenv("POSECAM_ADMOB_APP_ID")?.takeIf { it.isNotBlank() }
    ?: (adsFile["POSECAM_ADMOB_APP_ID"] as String?)?.takeIf { it.isNotBlank() }
    ?: admobSampleAppId
val requireRealAds = (findProperty("posecam.requireRealAds") as String?)?.toBoolean() == true ||
    System.getenv("POSECAM_REQUIRE_REAL_ADS")?.toBoolean() == true
val isReleaseTask = gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
if (isReleaseTask) {
    // Flutter passes --dart-define values to Gradle as base64 "KEY=value" entries.
    val dartDefines = ((findProperty("dart-defines") as String?) ?: "").split(",").filter { it.isNotBlank() }
        .associate { String(Base64.getDecoder().decode(it)).split("=", limit = 2).let { kv -> kv[0] to kv.getOrElse(1) { "" } } }
    val problems = buildList {
        if (admobAppId in admobSampleIds) add("AdMob app ID is the sample ID")
        for (key in listOf("POSECAM_AD_BANNER", "POSECAM_AD_INTERSTITIAL", "POSECAM_AD_REWARDED")) {
            val v = dartDefines[key]
            if (v.isNullOrBlank()) add("$key not passed (--dart-define-from-file=ads.json)")
            else if (v in admobSampleIds) add("$key is a sample ID")
            else if (!v.startsWith("ca-app-pub-")) add("$key doesn't look like an AdMob ad unit ID")
        }
    }
    if (problems.isNotEmpty()) {
        val message = "PoseCam ads: ${problems.joinToString("; ")}. This build shows test ads only."
        if (requireRealAds) throw GradleException(message)
        logger.warn(message)
    }
}

android {
    namespace = "com.posecam.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.posecam.app"
        // API 29: scoped storage + MediaStore.RELATIVE_PATH/IS_PENDING without any storage
        // permission. See docs/ARCHITECTURE.md, decision 4.
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["admobAppId"] = admobAppId
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Added to Flutter's default R8 rules (see the file for why).
            proguardFiles("proguard-rules.pro")
            // Native symbol tables in the app bundle, so Play Console can show readable native
            // crash reports.
            ndk { debugSymbolLevel = "SYMBOL_TABLE" }
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                if (requireReleaseKey) {
                    throw GradleException("PoseCam: a release key is required (posecam.requireReleaseKey) but none is configured.")
                }
                logger.warn("PoseCam: no release key configured; release build is signed with the DEBUG key (do not distribute).")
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

dependencies {
    implementation("androidx.core:core-ktx:1.18.0")
    implementation("androidx.activity:activity-ktx:1.13.0")
    implementation("androidx.exifinterface:exifinterface:1.4.2")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    // On-device pose detection; the model is bundled in the APK (no download, works offline).
    implementation("com.google.mlkit:pose-detection:18.0.0-beta5")

    testImplementation("junit:junit:4.13.2")
}

flutter {
    source = "../.."
}
