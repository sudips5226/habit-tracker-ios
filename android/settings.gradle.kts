pluginManagement {
    repositories {
        google { content { includeGroupByRegex("com\\.android.*|com\\.google.*|androidx.*") } }
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google { content { includeGroupByRegex("com\\.android.*|com\\.google.*|androidx.*") } }
        mavenCentral()
    }
}
rootProject.name = "tinystride-android"
include(":core")
// The core tests run without the Android SDK: TINYSTRIDE_CORE_ONLY=1 ./gradlew :core:test
if (System.getenv("TINYSTRIDE_CORE_ONLY") == null) include(":app")
