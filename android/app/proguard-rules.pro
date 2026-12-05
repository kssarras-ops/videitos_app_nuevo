# ==============================================================================
# 🔐 CONFIGURACIÓN DE PROGUARD / R8 — AUDITORÍA DOCTORADO EN INGENIERÍA INFORMÁTICA
# ==============================================================================
# Proyecto: Videitos App (cl.videitos.app)
# Versión: 3.0 (Fix Crítico para WorkManager/Room y Limpieza de Dependencias)
# ==============================================================================

# ─── 1. ATRIBUTOS ESENCIALES Y MODELOS DE DATOS ─────────────────────────────
# [LOG] Conservar anotaciones y metadatos estructurales para que Gson y PocketBase
# puedan mapear correctamente los JSON (políticas, términos, respuestas de red).
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,SourceFile,LineNumberTable

# [LOG] BLINDAJE CRÍTICO: Proteger todos los modelos y controladores de tu app.
-keep class cl.videitos.** { *; }
-keepclassmembers class cl.videitos.** { *; }

# [LOG] Mantener nombres de campos serializados con Gson en cualquier modelo genérico.
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
    @com.google.gson.annotations.Expose <fields>;
}

# ─── 2. WORKMANAGER Y ROOM (SOLUCIÓN AL ERROR STARTUPEXCEPTION) ─────────────
# [LOG] CRÍTICO: WorkManager utiliza Room para su base de datos interna. 
# Si R8 elimina el constructor de RoomDatabase_Impl, la app falla al iniciar.
-keep class androidx.work.** { *; }
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.room.RoomDatabase_Impl { *; }
-dontwarn androidx.work.**
-dontwarn androidx.room.**

# ─── 3. GOOGLE MOBILE ADS & UMP (MONETIZACIÓN Y CONSENTIMIENTO) ──────────────
# [LOG] Mantener todas las clases del SDK de anuncios y el flujo de consentimiento.
-keep public class com.google.android.gms.ads.** { *; }
-keep public class com.google.ads.** { *; }
-dontwarn com.google.android.gms.ads.**
-dontwarn com.google.ads.**

# ─── 4. GOOGLE PLAY CORE & DEFERRED COMPONENTS ───────────────────────────────
# [LOG] Protege los componentes que Google Play usa para inyectar módulos dinámicos.
-keep class com.google.android.play.core.splitinstall.** { *; }
-keep class com.google.android.play.core.tasks.** { *; }
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**

# ─── 5. REPRODUCTOR DE VIDEO Y EXOPLAYER (FLUTTER VIDEO_PLAYER) ─────────────
# [LOG] Asegura el funcionamiento de video_player y chewie.
-keep class io.flutter.plugins.videoplayer.** { *; }
-keep class com.google.android.exoplayer2.** { *; }
-dontwarn com.google.android.exoplayer2.**
-dontwarn android.media.MediaCodec*

# ─── 6. POCKETBASE, GSON Y OKHTTP (CAPA DE RED Y PERSISTENCIA) ──────────────
# [LOG] Evita fallos de serialización en la comunicación con tu backend Hetzner.
-keep class pocketbase.** { *; }
-dontwarn pocketbase.**
-keep class com.google.gson.** { *; }
-dontwarn com.google.gson.**
-keep class com.squareup.okhttp3.** { *; }
-keep class okhttp3.** { *; }
-keep class okio.** { *; }
-dontwarn okhttp3.**
-dontwarn okio.**

# ─── 7. PLUGINS NATIVOS Y EXTENSIONES DE FLUTTER ────────────────────────────
# [LOG] Motor principal de Flutter y plugins activos en tu pubspec.yaml.
-keep class io.flutter.embedding.engine.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugins.** { *; }

# [LOG] image_picker (Photo Picker nativo)
-keep class io.flutter.plugins.imagepicker.** { *; }
-dontwarn io.flutter.plugins.imagepicker.**

# [LOG] share_plus
-keep class dev.fluttercommunity.plus.share.** { *; }
-dontwarn dev.fluttercommunity.plus.share.**

# [LOG] url_launcher y flutter_custom_tabs
-keep class io.flutter.plugins.urllauncher.** { *; }
-dontwarn io.flutter.plugins.urllauncher.**
-keep class com.github.kaisellgren.fluttercustomtabs.** { *; }
-dontwarn com.github.kaisellgren.fluttercustomtabs.**

# [LOG] cached_network_image y flutter_cache_manager (usan Glide y SQLite)
-keep class com.bumptech.glide.** { *; }
-dontwarn com.bumptech.glide.**
-keep class com.baseflow.fluttercachemanager.** { *; }

# [LOG] package_info_plus
-keep class dev.fluttercommunity.plus.packageinfo.** { *; }
-dontwarn dev.fluttercommunity.plus.packageinfo.**

# [LOG] visibility_detector
-keep class com.visibledetector.** { *; }
-dontwarn com.visibledetector.**

# [LOG] v_video_compressor (Sucesor de video_compress)
-keep class com.oliver.encoder.** { *; }
-dontwarn com.oliver.encoder.**

# ─── 8. OPTIMIZACIONES DE INTERFAZ Y VISTAS NATIVAS (XML) ───────────────────
# [LOG] Conserva los constructores de vistas y actividades.
-keep public class * extends android.view.View
-keep public class * extends android.app.Activity
-keep public class * extends android.app.Service
-keep public class * extends android.content.BroadcastReceiver
-keep public class * extends android.content.ContentProvider

-keepclassmembers class * extends android.view.View {
    public <init>(android.content.Context);
    public <init>(android.content.Context, android.util.AttributeSet);
    public <init>(android.content.Context, android.util.AttributeSet, int);
    public void set*(...);
}

# ─── 9. TRAZABILIDAD DE DEPURACIÓN ─────────────────────────────────────────
# [LOG] Mantiene los logs activos en puntos críticos de diagnóstico de red y UI.
-keepclassmembers class cl.videitos.** {
    void *Log*(...);
    void *print*(...);
}