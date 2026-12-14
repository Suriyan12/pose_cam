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

// AdMob app ID. Google's sample ID shows test ads only; set the real one for store builds with
// -Pposecam.admobAppId=ca-app-pub-...~... or the POSECAM_ADMOB_APP_ID environment variable.
val admobSampleAppId = "ca-app-pub-3940256099942544~3347511713"
val admobAppId: String = (project.findProperty("posecam.admobAppId") as String?)
    ?: System.getenv("POSECAM_ADMOB_APP_ID")
    ?: admobSampleAppId
if (admobAppId == admobSampleAppId && gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }) {
    logger.warn("PoseCam: release build uses AdMob's SAMPLE app ID (test ads only). Set posecam.admobAppId before publishing.")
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
