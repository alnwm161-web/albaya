import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeyPropertiesFile = rootProject.file("key.properties")
val releaseKeyProperties = Properties().apply {
    if (releaseKeyPropertiesFile.exists()) {
        releaseKeyPropertiesFile.inputStream().use { load(it) }
    }
}
val releaseStoreFile = releaseKeyProperties.getProperty("storeFile")
val releaseSigningConfigured =
    !releaseStoreFile.isNullOrBlank() &&
        !releaseKeyProperties.getProperty("storePassword").isNullOrBlank() &&
        !releaseKeyProperties.getProperty("keyAlias").isNullOrBlank() &&
        !releaseKeyProperties.getProperty("keyPassword").isNullOrBlank() &&
        rootProject.file(releaseStoreFile).isFile

if (
    gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) } &&
        !releaseSigningConfigured
) {
    throw GradleException(
        "Release signing is not configured. Create android/key.properties and provide a valid keystore."
    )
}

android {
    namespace = "com.souqalbayaa.souq_albayaa"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.souqalbayaa.souq_albayaa"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (releaseSigningConfigured) {
                storeFile = rootProject.file(releaseStoreFile!!)
                storePassword = releaseKeyProperties.getProperty("storePassword")
                keyAlias = releaseKeyProperties.getProperty("keyAlias")
                keyPassword = releaseKeyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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
