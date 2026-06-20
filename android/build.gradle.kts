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
// AGP 8+ requires every Android module to declare a `namespace`. Some older
// Flutter plugins (e.g. flutter_jailbreak_detection) only set the legacy
// `package` attribute in their AndroidManifest. Inject a namespace for any
// such subproject so the build doesn't fail. Must be registered BEFORE the
// `evaluationDependsOn` block below, otherwise subprojects are already
// evaluated and `afterEvaluate` rejects the action.
subprojects {
    afterEvaluate {
        val androidExt = extensions.findByName("android")
        if (androidExt is com.android.build.gradle.BaseExtension &&
            androidExt.namespace == null) {
            val pkg = androidExt.sourceSets
                .findByName("main")
                ?.manifest
                ?.srcFile
                ?.let { manifest ->
                    Regex("""package="([^"]+)"""")
                        .find(manifest.readText())
                        ?.groupValues
                        ?.getOrNull(1)
                }
            if (pkg != null) androidExt.namespace = pkg
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
