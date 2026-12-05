// android/settings.gradle.kts
// Configuración de settings de Gradle (Kotlin DSL) para VideitosApp.
// Diseñado para Gradle 9.x, AGP 9.3.1 (Built-in Kotlin), Flutter SDK y CI/CD moderno,
// usando nombres totalmente calificados para máxima estabilidad en Kotlin DSL.

pluginManagement {
    val startNanos = System.nanoTime()
    println("========================================================================")
    println("⚙️ [SETTINGS][Paso 0/5] Iniciando evaluación de settings.gradle.kts")
    println("   • Gradle version : ${gradle.gradleVersion}")
    println("   • settingsDir    : ${settingsDir.absolutePath}")
    println("   • Java version   : ${System.getProperty("java.version")} (${System.getProperty("java.vendor")})")
    println("========================================================================")

    // [Paso 1/5] Carga de archivos de propiedades (local.properties y gradle.properties)
    println("🔎 [SETTINGS][Paso 1/5] Resolviendo archivos de configuración local y del proyecto...")
    val localPropertiesFile = java.io.File(settingsDir, "local.properties")
    val gradlePropertiesFile = java.io.File(settingsDir, "gradle.properties")

    if (!localPropertiesFile.exists() || !localPropertiesFile.isFile) {
        throw org.gradle.api.GradleException(
            "❌ [SETTINGS][FATAL][Paso 1/5] No se encontró 'local.properties' en '${localPropertiesFile.absolutePath}'. " +
                "Ejecuta 'flutter pub get' para generarlo."
        )
    }

    val localProperties = java.util.Properties()
    java.io.FileInputStream(localPropertiesFile).use { stream: java.io.InputStream ->
        localProperties.load(stream)
    }
    println("✅ [SETTINGS][Paso 1/5] 'local.properties' cargado correctamente (${localProperties.size} entradas).")

    val gradleProperties = java.util.Properties()
    if (gradlePropertiesFile.exists() && gradlePropertiesFile.isFile) {
        java.io.FileInputStream(gradlePropertiesFile).use { stream: java.io.InputStream ->
            gradleProperties.load(stream)
        }
        println("✅ [SETTINGS][Paso 1/5] 'gradle.properties' cargado correctamente (${gradleProperties.size} entradas).")
    } else {
        println("ℹ️ [SETTINGS][Paso 1/5] 'gradle.properties' no encontrado en '${gradlePropertiesFile.absolutePath}' (opcional).")
    }

    // [Paso 2/5] Resolución e inyección de propiedades del sistema para Flutter Tools
    println("🔧 [SETTINGS][Paso 2/5] Resolviendo propiedades del sistema para Flutter Tools...")

    val envBuildTools = System.getenv("FLUTTER_BUILD_TOOLS_VERSION")?.trim()
    val sysBuildTools = System.getProperty("flutter.buildToolsVersion")?.trim()
    val localBuildTools = localProperties.getProperty("flutter.buildToolsVersion")?.trim()
    val gradleBuildTools = gradleProperties.getProperty("flutter.buildToolsVersion")?.trim()

    val buildToolsVer: String
    val buildToolsSource: String
    if (!envBuildTools.isNullOrEmpty()) {
        buildToolsVer = envBuildTools
        buildToolsSource = "ENV:FLUTTER_BUILD_TOOLS_VERSION"
    } else if (!sysBuildTools.isNullOrEmpty()) {
        buildToolsVer = sysBuildTools
        buildToolsSource = "SYS:-Dflutter.buildToolsVersion"
    } else if (!localBuildTools.isNullOrEmpty()) {
        buildToolsVer = localBuildTools
        buildToolsSource = "local.properties"
    } else if (!gradleBuildTools.isNullOrEmpty()) {
        buildToolsVer = gradleBuildTools
        buildToolsSource = "gradle.properties"
    } else {
        buildToolsVer = "35.0.0"
        buildToolsSource = "DEFAULT"
    }

    val envCompileSdk = System.getenv("FLUTTER_COMPILE_SDK_VERSION")?.trim()
    val sysCompileSdk = System.getProperty("flutter.compileSdkVersion")?.trim()
    val localCompileSdk = localProperties.getProperty("flutter.compileSdkVersion")?.trim()
    val gradleCompileSdk = gradleProperties.getProperty("flutter.compileSdkVersion")?.trim()

    val compileSdkVer: String
    val compileSdkSource: String
    if (!envCompileSdk.isNullOrEmpty()) {
        compileSdkVer = envCompileSdk
        compileSdkSource = "ENV:FLUTTER_COMPILE_SDK_VERSION"
    } else if (!sysCompileSdk.isNullOrEmpty()) {
        compileSdkVer = sysCompileSdk
        compileSdkSource = "SYS:-Dflutter.compileSdkVersion"
    } else if (!localCompileSdk.isNullOrEmpty()) {
        compileSdkVer = localCompileSdk
        compileSdkSource = "local.properties"
    } else if (!gradleCompileSdk.isNullOrEmpty()) {
        compileSdkVer = gradleCompileSdk
        compileSdkSource = "gradle.properties"
    } else {
        compileSdkVer = "36"
        compileSdkSource = "DEFAULT"
    }

    System.setProperty("flutter.buildToolsVersion", buildToolsVer)
    System.setProperty("flutter.compileSdkVersion", compileSdkVer)

    println(
        "✅ [SETTINGS][Paso 2/5] Propiedades aplicadas -> " +
            "flutter.buildToolsVersion=$buildToolsVer [$buildToolsSource] | " +
            "flutter.compileSdkVersion=$compileSdkVer [$compileSdkSource]"
    )

    // [Paso 3/5] Validación estricta de flutter.sdk y herramientas de Flutter
    println("🧭 [SETTINGS][Paso 3/5] Validando 'flutter.sdk' y herramientas Gradle de Flutter...")
    val rawSdkPath = localProperties.getProperty("flutter.sdk")?.trim()
    if (rawSdkPath.isNullOrEmpty()) {
        throw org.gradle.api.GradleException(
            "❌ [SETTINGS][FATAL][Paso 3/5] La propiedad 'flutter.sdk' no está definida o está vacía en '${localPropertiesFile.absolutePath}'."
        )
    }

    val flutterSdkDir = java.io.File(rawSdkPath)
    if (!flutterSdkDir.exists() || !flutterSdkDir.isDirectory) {
        throw org.gradle.api.GradleException(
            "❌ [SETTINGS][FATAL][Paso 3/5] La ruta 'flutter.sdk' no existe o no es un directorio válido: '${flutterSdkDir.absolutePath}'."
        )
    }

    val flutterSdkPath = flutterSdkDir.absolutePath
    val flutterGradleBuildDir = java.io.File(flutterSdkDir, "packages/flutter_tools/gradle")
    if (!flutterGradleBuildDir.exists() || !flutterGradleBuildDir.isDirectory) {
        throw org.gradle.api.GradleException(
            "❌ [SETTINGS][FATAL][Paso 3/5] No se encontró el directorio Gradle de Flutter Tools en '${flutterGradleBuildDir.absolutePath}'. " +
                "Verifica la integridad del SDK de Flutter."
        )
    }

    println("✅ [SETTINGS][Paso 3/5] Flutter SDK validado: $flutterSdkPath")
    println("📦 [SETTINGS][Paso 3/5] Incluyendo composite build de Flutter Tools: ${flutterGradleBuildDir.absolutePath}")
    includeBuild(flutterGradleBuildDir.absolutePath)

    // [Paso 4/5] Repositorios de resolución de plugins Gradle
    println("🌐 [SETTINGS][Paso 4/5] Registrando repositorios de plugins (google, mavenCentral, gradlePluginPortal)...")
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    println("✅ [SETTINGS][Paso 4/5] Repositorios de plugins registrados.")

    // [Paso 5/5] Cierre de fase pluginManagement con métrica de tiempo
    val elapsedMs = (System.nanoTime() - startNanos) / 1_000_000.0
    println("🏁 [SETTINGS][Paso 5/5] 'pluginManagement' completado en ${"%.2f".format(elapsedMs)} ms.")
}

// ============================================================================
// Declaración de plugins del proyecto (AGP 9.3.1 Built-in Kotlin + Firebase)
// ============================================================================

println("🔌 [SETTINGS][Plugins] Declarando versiones de plugins del proyecto...")
plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"

    // AGP 9.3.1 con soporte nativo de Built-in Kotlin (no declarar org.jetbrains.kotlin.android)
    id("com.android.application") version "9.3.1" apply false

    // Plugin de Google Services para Firebase
    id("com.google.gms.google-services") version "4.4.4" apply false
}
println("✅ [SETTINGS][Plugins] Plugins declarados (loader=1.0.0, agp=9.3.1, google-services=4.4.4).")

// ============================================================================
// Inclusión de módulos y verificación de estructura
// ============================================================================

println("🧩 [SETTINGS][Modules] Verificando e incluyendo módulo ':app'...")
val appModuleDir = java.io.File(settingsDir, "app")
if (!appModuleDir.exists() || !appModuleDir.isDirectory) {
    throw org.gradle.api.GradleException(
        "❌ [SETTINGS][FATAL][Modules] No se encontró el directorio del módulo ':app' en '${appModuleDir.absolutePath}'."
    )
}

include(":app")
println("✅ [SETTINGS][Fin] settings.gradle.kts evaluado correctamente. Módulos activos: ${rootProject.children.map { it.name }}")