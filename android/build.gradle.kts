// Versions follow the Godot 4.8 Android template.
plugins {
    id("com.android.library") version "8.13.2"
    id("org.jetbrains.kotlin.android") version "2.1.21"
}

android {
    namespace = "app.diceduel.chain"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    compileOnly("org.godotengine:godot:4.8.0.stable")
    // For splash.xml. The Godot build brings its own to the app.
    implementation("androidx.core:core-splashscreen:1.0.1")
    // Also listed in godot/addons/dice_chain/export.gd, which adds it to the app.
    implementation("androidx.webkit:webkit:1.14.0")
}
