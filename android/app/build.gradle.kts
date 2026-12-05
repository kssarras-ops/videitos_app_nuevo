// android/app/build.gradle.kts
// Configuración de aplicación Android para Videitos App (cl.videitos.app)
// Migrado a Built-in Kotlin (AGP 9+), con resolución segura de firma.

import com.android.build.api.variant.ApplicationAndroidComponentsExtension
import org.gradle.api.JavaVersion
import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    // [LOG] AGP 9+ incorpora soporte nativo de Kotlin (Built-in Kotlin).
    // ⛔ NO aplicar `org.jetbrains.kotlin.android` aquí.
    id("dev.flutter.flutter-gradle-plugin")
}

logger.lifecycle("================================================================")
logger.lifecycle("🔧 [Gradle App][Paso 0] Evaluando build.gradle.kts para cl.videitos.app")
logger.lifecycle("   → Gradle: ${gradle.gradleVersion} | AGP 9.3.1 | Built-in Kotlin activo")
logger.lifecycle("================================================================")

// ───────────────────────────────────────────────────────────────────────────
// [LOG][01 - RESOLUCIÓN DE CREDENCIALES DE FIRMA ANDROID]
// ───────────────────────────────────────────────────────────────────────────
data class ResolvedSigningData(
    val storeFilePath: String?,
    val storePassword: String?,
    val keyAlias: String?,
    val keyPassword: String?,
    val source: String
)

fun resolveSigningData(): ResolvedSigningData {
    val keyPropsFile = rootProject.file("key.properties")
    if (keyPropsFile.exists() && keyPropsFile.isFile) {
        val props = Properties()
        keyPropsFile.inputStream().use { stream -> props.load(stream) }

        logger.lifecycle("✅ [Signing] key.properties detectado: ${keyPropsFile.absolutePath}")
        return ResolvedSigningData(
            props.getProperty("storeFile")?.trim(),
            props.getProperty("storePassword")?.trim(),
            props.getProperty("keyAlias")?.trim(),
            props.getProperty("keyPassword")?.trim(),
            "key.properties"
        )
    }

    logger.lifecycle("⚠️ [Signing] key.properties no encontrado. Evaluando variables CM_*...")
    return ResolvedSigningData(
        System.getenv("CM_KEYSTORE_PATH")?.trim(),
        System.getenv("CM_KEYSTORE_PASSWORD")?.trim(),
        System.getenv("CM_KEY_ALIAS")?.trim(),
        System.getenv("CM_KEY_PASSWORD")?.trim(),
        "environment(CM_*)"
    )
}

val signingData = resolveSigningData()
val allowDebugFallback = providers.gradleProperty("allowDebugReleaseSigning")
    .map { it.equals("true", ignoreCase = true) }
    .orElse(false)
    .get()

var releaseSigningReady = false

android {
    namespace = "cl.videitos.app"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // ───────────────────────────────────────────────────────────────────────
    // [LOG][02 - CONFIGURACIÓN DE SIGNINGCONFIGS (RELEASE)]
    // ───────────────────────────────────────────────────────────────────────
    signingConfigs {
        create("release") {
            val path = signingData.storeFilePath
            val storePass = signingData.storePassword
            val alias = signingData.keyAlias
            val keyPass = signingData.keyPassword

            val hasAllFields = !path.isNullOrBlank() &&
                !storePass.isNullOrBlank() &&
                !alias.isNullOrBlank() &&
                !keyPass.isNullOrBlank()

            if (hasAllFields) {
                val resolvedStoreFile = if (signingData.source == "key.properties") {
                    rootProject.file(path!!)
                } else {
                    file(path!!)
                }

                if (resolvedStoreFile.exists() && resolvedStoreFile.isFile) {
                    storeFile = resolvedStoreFile
                    storePassword = storePass
                    keyAlias = alias
                    keyPassword = keyPass
                    releaseSigningReady = true
                    logger.lifecycle("✅ [Signing][release] Keystore cargada para alias='$alias'.")
                } else {
                    logger.lifecycle("❌ [Signing][release] El archivo keystore NO existe: ${resolvedStoreFile.absolutePath}")
                }
            } else {
                logger.lifecycle("⚠️ [Signing][release] Faltan datos de firma en ${signingData.source}.")
            }

            if (!releaseSigningReady) {
                if (allowDebugFallback) {
                    val debugConfig = getByName("debug")
                    storeFile = debugConfig.storeFile
                    storePassword = debugConfig.storePassword
                    keyAlias = debugConfig.keyAlias
                    keyPassword = debugConfig.keyPassword
                    logger.lifecycle("⚠️ [Signing][release] Fallback a firma DEBUG activado.")
                } else {
                    logger.lifecycle("❌ [Signing][release] Firma de release NO configurada.")
                }
            }
        }
    }

    defaultConfig {
        applicationId = "cl.videitos.app"
        minSdk = 24
        targetSdk = 36

        // [CRÍTICO] Sincronizado con pubspec.yaml (7.0.2+1000002)
        versionCode = 1000003
        versionName = "7.0.3"

        logger.lifecycle(
            "📦 [defaultConfig] applicationId=$applicationId | versionName=$versionName | versionCode=$versionCode"
        )
    }

    // ───────────────────────────────────────────────────────────────────────
    // [LOG][03 - LINT Y BUILD TYPES (RELEASE Y PROFILE)]
    // ───────────────────────────────────────────────────────────────────────
    lint {
        checkReleaseBuilds = false
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            isCrunchPngs = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            logger.lifecycle(
                "🚀 [buildTypes][release] signingReady=$releaseSigningReady | minify=true | shrink=true | crunch=true"
            )
        }

        getByName("profile") {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
            logger.lifecycle("📊 [buildTypes][profile] signingReady=$releaseSigningReady | minify=false")
        }
    }
}

// ───────────────────────────────────────────────────────────────────────────
// [LOG][04 - DEPENDENCIAS]
// ───────────────────────────────────────────────────────────────────────────
dependencies {
    // [LOG] WorkManager Runtime: Forzar versión moderna para evitar el crash
    // de R8 con androidx.startup.StartupException.
    implementation("androidx.work:work-runtime:2.11.2")
    logger.lifecycle("📦 [Dependencies] androidx.work:work-runtime:2.11.2 inyectada.")
}

flutter {
    source = "../.."
}

logger.lifecycle("✅ [Gradle App][Fin] build.gradle.kts evaluado correctamente.")