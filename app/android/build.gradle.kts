allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// Limit native library plugins for local 64-bit test builds when requested.
if (providers.gradleProperty("daybook.arm64Only").orNull == "true") {
    subprojects {
        if (name != "app") afterEvaluate {
            extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)?.let { android ->
                android.defaultConfig.ndk.abiFilters.clear()
                android.defaultConfig.ndk.abiFilters.add("arm64-v8a")
            }
        }
    }
}
