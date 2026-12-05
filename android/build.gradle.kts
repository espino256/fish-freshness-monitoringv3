val nativeStage = providers.environmentVariable("AQUASENSE_NATIVE_STAGE").orElse("ide").get()
require(nativeStage.matches(Regex("^[A-Za-z0-9_-]{1,32}$"))) {
    "AQUASENSE_NATIVE_STAGE must contain 1-32 letters, numbers, underscores or hyphens."
}
extra["aquasenseNativeStage"] = nativeStage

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
    if (name in setOf("flutter_litert", "jni")) {
        afterEvaluate {
            // Keep generated native metadata out of the shared Pub cache,
            // where other builds/IDE processes can hold Windows file locks.
            // Reflection avoids forcing this plugin's AGP version from the
            // root script; these are the public Android CMake DSL accessors.
            val android = extensions.getByName("android")
            // Native library modules must follow Flutter's requested APK ABIs,
            // instead of configuring unused architectures for a targeted build.
            val requestedAbis = providers.gradleProperty("target-platform").orNull
                ?.split(',')?.mapNotNull {
                    when (it.trim()) {
                        "android-arm" -> "armeabi-v7a"
                        "android-arm64" -> "arm64-v8a"
                        "android-x64" -> "x86_64"
                        else -> null
                    }
                }.orEmpty()
            if (requestedAbis.isNotEmpty()) {
                val defaults = android.javaClass.getMethod("getDefaultConfig").invoke(android)
                val ndk = defaults.javaClass.getMethod("getNdk").invoke(defaults)
                @Suppress("UNCHECKED_CAST")
                val filters = ndk.javaClass.getMethod("getAbiFilters").invoke(ndk) as MutableSet<String>
                filters.clear()
                filters.addAll(requestedAbis)
            }
            val nativeBuild = android.javaClass.getMethod("getExternalNativeBuild").invoke(android)
            val cmake = nativeBuild.javaClass.getMethod("getCmake").invoke(nativeBuild)
            cmake.javaClass.getMethod("setBuildStagingDirectory", java.io.File::class.java)
                .invoke(cmake, rootProject.file("../.cxx/$nativeStage/$name"))
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
