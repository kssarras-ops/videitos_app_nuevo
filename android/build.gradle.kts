// android/build.gradle.kts
// Configuración raíz de Gradle (Kotlin DSL) para VideitosApp.
// Optimizado para Gradle 9.5.0, AGP 9.3.1 (Built-in Kotlin) y Flutter SDK,
// sin bloque plugins duplicado (dev.flutter.flutter-plugin-loader vive en settings.gradle.kts).

val rootStartNanos = System.nanoTime()
println("========================================================================")
println("🏗️ [ROOT][Paso 0/3] Evaluando android/build.gradle.kts")
println("   • rootProject  : ${rootProject.name}")
println("   • projectDir   : ${projectDir.absolutePath}")
println("   • Gradle       : ${gradle.gradleVersion}")
println("========================================================================")

// [Paso 1/3] Repositorios compartidos para todos los subproyectos (incluyendo plugins de pub)
println("🌐 [ROOT][Paso 1/3] Configurando repositorios 'allprojects' (google, mavenCentral)...")
allprojects {
    repositories {
        google()
        mavenCentral()
    }
}
println("✅ [ROOT][Paso 1/3] Repositorios 'allprojects' configurados.")

// [Paso 2/3] Reubicación limpia del directorio build de Flutter
println("📁 [ROOT][Paso 2/3] Configurando directorio de salida raíz hacia '../build'...")
val newBuildDir = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)
println("✅ [ROOT][Paso 2/3] Nuevo buildDirectory raíz: ${newBuildDir.asFile.absolutePath}")

// [Paso 3/3] Trazabilidad de subproyectos y respaldo de compileSdk para plugins sin declarar
println("🧩 [ROOT][Paso 3/3] Registrando hooks de diagnóstico y respaldo para subproyectos...")

val fallbackCompileSdk = System.getProperty("flutter.compileSdkVersion")?.toIntOrNull() ?: 36

subprojects {
    val subBuildDir = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(subBuildDir)

    beforeEvaluate {
        println("🔍 [SUBPROJECT][beforeEvaluate] '${project.name}' (${project.buildFile.name}) -> buildDir=${project.layout.buildDirectory.get().asFile.absolutePath}")
    }

    afterEvaluate {
        val androidExt = project.extensions.findByName("android")
        if (androidExt != null && project.name != "app") {
            try {
                val getCompileSdkMethod = androidExt.javaClass.methods.firstOrNull {
                    it.name == "getCompileSdk" && it.parameterCount == 0
                }
                val currentCompileSdk = getCompileSdkMethod?.invoke(androidExt) as? Int
                if (currentCompileSdk == null) {
                    val setCompileSdkMethod = androidExt.javaClass.methods.firstOrNull {
                        it.name == "setCompileSdk" && it.parameterCount == 1
                    }
                    setCompileSdkMethod?.invoke(androidExt, fallbackCompileSdk)
                    println("🛠️ [SUBPROJECT][compileSdk] '${project.name}' no tenía compileSdk; aplicado fallback=$fallbackCompileSdk.")
                } else {
                    println("ℹ️ [SUBPROJECT][compileSdk] '${project.name}' ya declara compileSdk=$currentCompileSdk.")
                }
            } catch (ex: Exception) {
                println("⚠️ [SUBPROJECT][compileSdk] No se pudo inspeccionar/ajustar compileSdk en '${project.name}': ${ex.message}")
            }
        }
    }
}

val rootElapsedMs = (System.nanoTime() - rootStartNanos) / 1_000_000.0
println("🏁 [ROOT][Fin] android/build.gradle.kts evaluado en ${"%.2f".format(rootElapsedMs)} ms.")