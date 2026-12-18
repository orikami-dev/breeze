import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    localPropertiesFile.reader(Charsets.UTF_8).use { reader ->
        localProperties.load(reader)
    }
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { inputStream ->
        keystoreProperties.load(inputStream)
    }
}

android {
    namespace = "com.gokadzev.musify"
    compileSdk = 37 // Ondéa: permission_handler_android needs 37
    ndkVersion = "28.2.13676358"

    compileOptions {
        // Breeze 2.3: flutter_local_notifications needs desugaring.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main").java.srcDirs("src/main/kotlin")
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
            // Breeze 2.3 (léger): only the ABIs Flutter builds for. A prebuilt
            // plugin library (libdartjni.so) otherwise adds armeabi-v7a and
            // x86_64 copies to an arm64-only APK: dead weight, and a phone of
            // another ABI would install an APK it cannot run. (The Flutter
            // plugin resets ndk.abiFilters, hence excludes.)
            val flutterAbis = mapOf(
                "android-arm" to "armeabi-v7a",
                "android-arm64" to "arm64-v8a",
                "android-x64" to "x86_64",
            )
            val targets = (project.findProperty("target-platform") as String?)
                ?.split(",")?.mapNotNull { flutterAbis[it.trim()] }.orEmpty()
            if (targets.isNotEmpty()) {
                excludes += flutterAbis.values.filter { it !in targets }.map { "lib/$it/**" }
            }
        }
        // Breeze 3.0.3 (léger): build metadata nothing reads on a phone
        // (Kotlin builtins are for kotlin-reflect, which the app has not;
        // library version stamps and licence copies; the coroutines debug
        // agent). META-INF/services stays (ServiceLoader).
        resources {
            excludes += listOf(
                "kotlin/**",
                "META-INF/*.version",
                "META-INF/androidx/**",
                "DebugProbesKt.bin",
            )
        }
    }

    defaultConfig {
        applicationId = "dev.orikami.breeze"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Breeze 2.3 (léger): Android resources only in the app's languages
    // (lib/localization/app_*.arb); libraries ship ~80 more. he/iw and id/in
    // are the same languages under their old codes; regional variants must be
    // listed (a bare "zh" keeps none of zh-rCN, zh-rTW, zh-rHK).
    androidResources {
        localeFilters += listOf(
            "en", "en-rGB", "en-rAU", "en-rCA", "en-rIN", "de", "el", "es", "et",
            "fr", "he", "iw", "hi", "hu", "id", "in", "it", "ja", "ko", "pl", "pt",
            "pt-rBR", "pt-rPT", "ru", "sv", "ta", "tr", "uk", "zh", "zh-rCN",
            "zh-rTW", "zh-rHK",
        )
    }

    flavorDimensions += "flavor"

    productFlavors {
        create("github") {
            dimension = "flavor"
            applicationIdSuffix = ""
        }
        create("fdroid") {
            dimension = "flavor"
            applicationIdSuffix = ".fdroid"
        }
    }

    signingConfigs {
        create("release") {
            // From decoded key
            storeFile = file("key.jks")

            // From key.properties
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildFeatures {
        buildConfig = true
    }

    dependenciesInfo {
        // Disables dependency metadata when building APKs.
        includeInApk = false
        // Disables dependency metadata when building Android App Bundles.
        includeInBundle = false
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("release")
            // Breeze 2.3 (léger): drop the library resources no code reaches
            // (AppCompat/Material layouts, styles, strings: -0.9 MB). Names
            // that Dart passes at run time are kept by res/raw/keep.xml.
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        getByName("debug") {
            applicationIdSuffix = ".debug"
            versionNameSuffix = " DEBUG"
        }
    }
}

flutter {
    source = "../.."
}

// Breeze 3.0 (léger): media_kit (the desktop player, through
// just_audio_media_kit) bundles hls.js for the web; nothing on Android reads
// it (-108 KB). Flutter adds its assets after AGP's merge (so
// androidResources.ignoreAssetsPatterns does not see them): the file is
// taken out of the copy's output instead.
tasks.matching { it.name.startsWith("copyFlutterAssets") }.configureEach {
    doLast {
        outputs.files.forEach { dir ->
            dir.walkTopDown()
                .filter { it.isFile && it.invariantSeparatorsPath.contains("/packages/media_kit/assets/web/") }
                .forEach { it.delete() }
        }
    }
}

// Breeze 2.3: desugaring library for flutter_local_notifications.
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

afterEvaluate {
    apply(from = "../no-build-id.gradle")
}
