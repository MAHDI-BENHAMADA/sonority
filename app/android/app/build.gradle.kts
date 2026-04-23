plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.app"
    compileSdk = 36
    ndkVersion = "29.0.13113456"
    
    lint {
        checkReleaseBuilds = false
    }

    defaultConfig {
        applicationId = "com.example.app"
        minSdk = 21
        targetSdk = 34
        versionCode = 1
        versionName = "1.0.0"
        multiDexEnabled = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
    }

    kotlinOptions {
        jvmTarget = "1.8"
    }

    buildTypes {
        getByName("release") {
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    packaging {
    resources {
        excludes += "/META-INF/{AL2.0,LGPL2.1}"
        pickFirsts += "**/lib/*/libc++_shared.so"
    }
}


    repositories {
        google()
        mavenCentral()
        maven { url = uri("https://jitpack.io") }
        flatDir {
            dirs("libs") // Local libs directory for .aar files
        }
    }
}

dependencies {
    implementation("androidx.multidex:multidex:2.0.1")
    implementation(files("libs/ffmpeg-kit-full-6.0-2.LTS.aar"))
}