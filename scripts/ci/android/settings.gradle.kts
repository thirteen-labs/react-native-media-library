pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

rootProject.name = "mediastore-ci"

// Include the library module so CI can compile its Kotlin sources without a
// full React Native host app.
include(":react-native-mediastore")
project(":react-native-mediastore").projectDir = file("../../../android")
