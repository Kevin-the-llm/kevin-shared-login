plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.kevin_the_llm.sharedloginexample"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Two apps from one codebase, with the ids of real Kevin apps: the plugin
    // trusts no others. Both get this computer's debug key.
    flavorDimensions += "app"
    productFlavors {
        create("mail") {
            dimension = "app"
            applicationId = "io.github.kevin_the_llm.kevinmail"
        }
        create("calendar") {
            dimension = "app"
            applicationId = "io.github.kevin_the_llm.kevincalendar"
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
