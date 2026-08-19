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

// API 36 для Android-модулей плагинов: flutter_plugin_android_lifecycle (из file_picker)
// требует compileSdk >= 36 у всех потребителей, иначе :file_picker:checkReleaseAarMetadata
// падает на AAR metadata check (issue #53). Рефлексия — чтобы не зависеть от классов AGP.
// evaluationDependsOn(":app") выше может оценить часть модулей до этого блока,
// поэтому: уже оценённым — сразу, остальным — после их скрипта (иначе их compileSdk перезапишет наш).
subprojects {
    val applyCompileSdk36 = {
        extensions.findByName("android")?.let { androidExt ->
            try {
                androidExt.javaClass.getMethod("compileSdkVersion", Int::class.java).invoke(androidExt, 36)
            } catch (e: NoSuchMethodException) {
                androidExt.javaClass.getMethod("setCompileSdk", java.lang.Integer::class.java).invoke(androidExt, 36)
            }
        }
    }
    if (project.state.executed) applyCompileSdk36() else afterEvaluate { applyCompileSdk36() }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
