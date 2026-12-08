plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.greensopinion.mapigrade_device_tests"
    compileSdk = flutter.compileSdkVersion
    // The NDK version mapigrade builds with.
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.greensopinion.mapigrade_device_tests"
        // MapigradeMap draws a map from API level 29.
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    // The tests run on the kind of build that users ship (design D416 of the
    // add-device-tests change).
    testBuildType = "release"

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles("proguard-device-tests.pro")
            testProguardFiles("proguard-test-apk.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// In the application rather than the instrumentation APK, because Gradle gives
// both APKs the application's versions, and integration_test asks for versions
// from 2020.
dependencies {
    implementation("junit:junit:4.13.2")
    implementation("androidx.test:runner:1.6.2")
    implementation("androidx.test:rules:1.6.1")
}

flutter {
    source = "../.."
}
