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

subprojects {
    if (project.name != "app" && !state.executed) {
        afterEvaluate {
            extensions.findByName("android")?.let { androidExt ->
                try {
                    val method = androidExt.javaClass.getMethod(
                        "compileSdkVersion",
                        Int::class.javaPrimitiveType,
                    )
                    method.invoke(androidExt, 37)
                } catch (_: Exception) {
                    try {
                        val prop = androidExt.javaClass.getMethod(
                            "setCompileSdk",
                            Integer::class.java,
                        )
                        prop.invoke(androidExt, 37)
                    } catch (_: Exception) {}
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
