plugins {
    id("com.android.library") version "8.11.1" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }

    // The library declares react-android without a version because a host app
    // supplies it. Pin one here for the standalone compile job.
    configurations.all {
        resolutionStrategy.eachDependency {
            if (requested.group == "com.facebook.react" && requested.name == "react-android") {
                useVersion("0.76.0")
            }
        }
    }
}
