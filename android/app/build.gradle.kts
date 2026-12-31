plugins {
    id("com.android.application")
    kotlin("plugin.compose")
}

// Android builds count on their own and have nothing to do with the iPhone build numbers.
val androidBuild = (findProperty("androidBuild") as String?)?.toInt() ?: 1
// Phones are arm64. The emulator on the build machine needs -Pabi=x86_64.
val abi = findProperty("abi") as String? ?: "arm64-v8a"

android {
    namespace = "app.tinystride"
    compileSdk {
        version = release(37) { minorApiLevel = 2 }
    }

    defaultConfig {
        applicationId = "app.tinystride"
        minSdk = 33
        targetSdk = 36
        versionCode = androidBuild
        versionName = "1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        ndk { abiFilters += abi }
    }

    // sideload: the APK installed by hand, with the "Pro for testing" switch.
    // store: what a Play Store build would be. No test switch, and the person allows exact alarms.
    flavorDimensions += "channel"
    productFlavors {
        create("sideload") {
            dimension = "channel"
            buildConfigField("boolean", "PRO_TEST_SWITCH", "true")
        }
        create("store") {
            dimension = "channel"
            buildConfigField("boolean", "PRO_TEST_SWITCH", "false")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Left unsigned here. The release key never goes near this public repo.
        }
    }

    // The files made by the iPhone app's code, opened again on the emulator.
    sourceSets["androidTest"].assets.srcDir("../core/src/test/resources/golden")

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    packaging {
        resources.excludes += setOf("META-INF/*.kotlin_module", "META-INF/versions/**", "DebugProbesKt.bin")
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }
}

dependencies {
    implementation(project(":core"))
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    implementation(platform("androidx.compose:compose-bom:2026.11.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material:material-icons-extended:1.7.8")
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.1")
    implementation("androidx.work:work-runtime-ktx:2.11.2")
    implementation("androidx.glance:glance-appwidget:1.2.0")
    implementation("androidx.health.connect:connect-client:1.1.0")
    // Counts steps on the phone through Google Play services, with no account.
    implementation("com.google.android.gms:play-services-fitness:21.3.0")
    // Reads text on a photo, on the phone. The bundled model, so it needs no download.
    implementation("com.google.mlkit:text-recognition:16.0.1")

    androidTestImplementation("androidx.test.ext:junit-ktx:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.uiautomator:uiautomator:2.4.1")
}
