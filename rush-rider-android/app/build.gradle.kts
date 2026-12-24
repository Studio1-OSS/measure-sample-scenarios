import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.measure)
}

// Measure credentials and the demo server URL come from local.properties or
// ~/.gradle/gradle.properties, so they never land in git.
val local = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}
fun setting(name: String, default: String = ""): String =
    local.getProperty(name) ?: (findProperty(name) as String?) ?: default

android {
    namespace = "dev.rushdemo.rider"
    compileSdk {
        version = release(37) { minorApiLevel = 2 }
    }

    defaultConfig {
        applicationId = "dev.rushdemo.rider"
        minSdk = 26
        // 36 on purpose. Apps that target 37 need the local network permission
        // to reach the demo server on your computer's LAN address.
        targetSdk = 36
        versionCode = 2
        versionName = "1.1.0"
        manifestPlaceholders["measureApiKey"] = setting("MEASURE_API_KEY")
        manifestPlaceholders["measureApiUrl"] = setting("MEASURE_API_URL")
        // The Android emulator reaches your computer on 10.0.2.2.
        buildConfigField("String", "RIDER_API", "\"${setting("RIDER_API", "http://10.0.2.2:8795")}\"")
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions {
        unitTests.isIncludeAndroidResources = true
    }
}

dependencies {
    implementation(libs.measure)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.viewmodel.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.lifecycle.service)
    implementation(libs.navigation.compose)
    implementation(libs.work.runtime)
    implementation(libs.core.ktx)
    implementation(libs.okhttp)
    implementation(libs.serialization.json)

    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.work.testing)
    testImplementation(platform(libs.compose.bom))
    testImplementation(libs.compose.ui.test.junit4)
    debugImplementation(libs.compose.ui.test.manifest)
}
