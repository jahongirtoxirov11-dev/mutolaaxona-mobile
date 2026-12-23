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
    val overrideCompileSdk = {
        val androidExt = extensions.findByName("android")
        if (androidExt != null) {
            try {
                val getCompileSdk = androidExt.javaClass.methods.firstOrNull {
                    it.name == "getCompileSdk" && it.parameterCount == 0
                }
                val current = (getCompileSdk?.invoke(androidExt) as? Number)?.toInt() ?: 0
                if (current < 36) {
                    val setCompileSdk = androidExt.javaClass.methods.firstOrNull {
                        it.name == "setCompileSdk" &&
                            it.parameterCount == 1 &&
                            (it.parameterTypes[0] == Int::class.javaObjectType ||
                                it.parameterTypes[0] == Int::class.javaPrimitiveType)
                    }
                    if (setCompileSdk != null) {
                        setCompileSdk.invoke(androidExt, 36)
                    } else {
                        val compileSdkVersionMethod = androidExt.javaClass.methods.firstOrNull {
                            it.name == "compileSdkVersion" &&
                                it.parameterCount == 1 &&
                                it.parameterTypes[0] == Int::class.javaPrimitiveType
                        }
                        compileSdkVersionMethod?.invoke(androidExt, 36)
                    }
                }
            } catch (e: Exception) {
                logger.warn("compileSdk override skipped for $name: ${e.message}")
            }
        }
    }
    if (project.state.executed) {
        overrideCompileSdk()
    } else {
        afterEvaluate { overrideCompileSdk() }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
