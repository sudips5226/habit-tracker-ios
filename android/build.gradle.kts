buildscript {
    // The core tests can run on a machine without the Android tools (see settings.gradle.kts).
    if (System.getenv("TINYSTRIDE_CORE_ONLY") == null) {
        dependencies { classpath("com.android.tools.build:gradle:9.5.3") }
        repositories {
            google()
            mavenCentral()
        }
    }
}

plugins {
    kotlin("jvm") version "2.4.21" apply false
    kotlin("plugin.serialization") version "2.4.21" apply false
    kotlin("plugin.compose") version "2.4.21" apply false
}
