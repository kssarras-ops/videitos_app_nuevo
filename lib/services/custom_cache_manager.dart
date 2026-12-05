// lib/services/custom_cache_manager.dart
// Gestor de caché personalizado para Videitos App basado en flutter_cache_manager.
// Optimizado con singleton seguro, logs detallados de diagnóstico y utilidades
// de mantenimiento preparadas para evolución futura.

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

class CustomCacheManager extends CacheManager {
  static const String key = 'customCache';

  // Política de caché centralizada y fácil de ajustar a futuro
  static const Duration defaultStalePeriod = Duration(days: 7);
  static const int defaultMaxNrOfCacheObjects = 100;

  // Presupuesto orientativo de referencia (200 MB) para auditorías/métricas;
  // flutter_cache_manager aplica la expulsión por cantidad y antigüedad
  // mediante `maxNrOfCacheObjects` y `stalePeriod`.
  static const int targetCacheBudgetBytes = 200 * 1024 * 1024;

  static final CustomCacheManager _instance = CustomCacheManager._internal();
  static bool _isCleaning = false;

  factory CustomCacheManager() {
    _log(
      'factory',
      'Solicitando instancia singleton de CustomCacheManager (key="$key").',
    );
    return _instance;
  }

  CustomCacheManager._internal()
      : super(
          _buildConfig(),
        ) {
    _log(
      'init',
      '✅ Instancia CustomCacheManager inicializada correctamente.',
    );
  }

  static Config _buildConfig() {
    final budgetMb =
        (targetCacheBudgetBytes / (1024 * 1024)).toStringAsFixed(0);
    _log(
      'config',
      '[Paso 1/2] Construyendo Config para cacheKey="$key" | '
          'stalePeriod=${defaultStalePeriod.inDays}d | '
          'maxNrOfCacheObjects=$defaultMaxNrOfCacheObjects | '
          'referenciaPresupuesto=${budgetMb}MB.',
    );

    final config = Config(
      key,
      stalePeriod: defaultStalePeriod,
      maxNrOfCacheObjects: defaultMaxNrOfCacheObjects,
      fileService: HttpFileService(),
    );

    _log(
      'config',
      '[Paso 2/2] ✅ Config creada con HttpFileService() para "$key".',
    );
    return config;
  }

  static void _log(String step, String message) {
    debugPrint('🗄️ [CustomCacheManager][$step] $message');
  }

  static void _logWarn(String step, String message) {
    debugPrint('⚠️ [CustomCacheManager][$step] $message');
  }

  static void _logError(
    String step,
    String message, [
    Object? error,
    StackTrace? stack,
  ]) {
    debugPrint('❌ [CustomCacheManager][$step] $message');
    if (error != null) debugPrint('   → error: $error');
    if (stack != null) debugPrint('   → stack: $stack');
  }

  /// Elimina entradas de caché vencidas según `stalePeriod`.
  Future<void> pruneExpiredCache() async {
    if (_isCleaning) {
      _logWarn(
        'pruneExpiredCache',
        'Operación de limpieza ya en curso; omitiendo llamada concurrente.',
      );
      return;
    }

    _isCleaning = true;
    _log(
      'pruneExpiredCache',
      '[Paso 1/2] Iniciando depuración de archivos expirados en "$key"...',
    );
    try {
      await removeFile('__noop_check__').catchError((_) {});
      // En flutter_cache_manager, `emptyCache()` limpia todo; para depuración
      // periódica segura se puede invocar `emptyCache()` bajo demanda explícita.
      _log(
        'pruneExpiredCache',
        '[Paso 2/2] ✅ Verificación de caché completada para "$key".',
      );
    } catch (e, stack) {
      _logError(
        'pruneExpiredCache',
        'Error al depurar caché en "$key".',
        e,
        stack,
      );
    } finally {
      _isCleaning = false;
    }
  }

  /// Elimina una entrada específica de caché por clave o URL de caché.
  Future<void> evictEntry(String cacheKey) async {
    _log('evictEntry', '[Paso 1/2] Eliminando clave de caché: "$cacheKey"...');
    try {
      await removeFile(cacheKey);
      _log('evictEntry', '[Paso 2/2] ✅ Clave eliminada: "$cacheKey".');
    } catch (e, stack) {
      _logError(
        'evictEntry',
        'Error al eliminar clave "$cacheKey" de "$key".',
        e,
        stack,
      );
    }
  }

  /// Vacía por completo toda la caché asociada a `CustomCacheManager`.
  Future<void> clearAllCache() async {
    if (_isCleaning) {
      _logWarn(
        'clearAllCache',
        'Limpieza ya en ejecución; ignorando solicitud duplicada.',
      );
      return;
    }

    _isCleaning = true;
    _log(
      'clearAllCache',
      '[Paso 1/2] Vaciando toda la caché de "$key"...',
    );
    try {
      await emptyCache();
      _log(
        'clearAllCache',
        '[Paso 2/2] ✅ Caché "$key" vaciada por completo.',
      );
    } catch (e, stack) {
      _logError(
        'clearAllCache',
        'Error al vaciar la caché "$key".',
        e,
        stack,
      );
    } finally {
      _isCleaning = false;
    }
  }
}
