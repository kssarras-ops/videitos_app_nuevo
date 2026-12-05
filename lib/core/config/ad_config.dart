// lib/core/config/ad_config.dart
// Configuración centralizada de IDs de AdMob con forzado temporal de IDs de
// prueba durante sanción/restricción, soporte para --dart-define y logs
// detallados por paso para depuración y evolución futura.

import 'dart:io' show Platform;
import 'package:flutter/foundation.dart'
    show debugPrint, kDebugMode, kReleaseMode;

enum AdFormatType {
  banner,
  interstitial,
  rewarded,
}

class AdConfig {
  AdConfig._();

  // ═══════════════════════════════════════════════════════════════════════════
  // 🚨 FLAG DE SEGURIDAD TEMPORAL (SANCIÓN / RESTRICCIÓN DE ADMOB)
  // ═══════════════════════════════════════════════════════════════════════════
  // Mientras la cuenta de AdMob tenga sanción o restricción activa, este flag
  // fuerza el uso de IDs de prueba oficiales incluso en compilaciones `release`.
  // Cambiar a `false` cuando expire la sanción y la cuenta esté lista para
  // servir anuncios reales sin riesgo.
  static const bool _useTestAdsDuringSuspension = true;

  // Sobrescritura opcional por compilación:
  //   flutter build appbundle --release --dart-define=FORCE_TEST_ADS=true
  //   flutter build appbundle --release --dart-define=FORCE_TEST_ADS=false
  static const bool _hasForceTestAdsDefine =
      bool.hasEnvironment('FORCE_TEST_ADS');
  static const bool _forceTestAdsDefineValue =
      bool.fromEnvironment('FORCE_TEST_ADS', defaultValue: true);

  // ═══════════════════════════════════════════════════════════════════════════
  // IDs DE PRUEBA OFICIALES DE GOOGLE (Siempre devuelven anuncios de prueba)
  // ═══════════════════════════════════════════════════════════════════════════
  static const String _testBannerAndroid =
      'ca-app-pub-3940256099942544/6300978111';
  static const String _testBannerIOS = 'ca-app-pub-3940256099942544/2934735716';

  static const String _testInterstitialAndroid =
      'ca-app-pub-3940256099942544/1033173712';
  static const String _testInterstitialIOS =
      'ca-app-pub-3940256099942544/4411468910';

  static const String _testRewardedAndroid =
      'ca-app-pub-3940256099942544/5224354917';
  static const String _testRewardedIOS =
      'ca-app-pub-3940256099942544/1712485313';

  // ═══════════════════════════════════════════════════════════════════════════
  // IDs REALES DE PRODUCCIÓN (Android configurado; iOS pendiente de alta)
  // ═══════════════════════════════════════════════════════════════════════════
  static const String _realBannerAndroid =
      'ca-app-pub-9211240922699669/1117526493';
  static const String _realBannerIOS =
      'ca-app-pub-3940256099942544/2934735716'; // Temporal: ID de prueba

  static const String _realInterstitialAndroid =
      'ca-app-pub-9211240922699669/4261641148';
  static const String _realInterstitialIOS =
      'ca-app-pub-3940256099942544/4411468910'; // Temporal: ID de prueba

  static const String _realRewardedAndroid =
      'ca-app-pub-9211240922699669/7817742770';
  static const String _realRewardedIOS =
      'ca-app-pub-3940256099942544/1712485313'; // Temporal: ID de prueba

  // ═══════════════════════════════════════════════════════════════════════════
  // EVALUACIÓN DE ESTADO Y RESOLUCIÓN CENTRALIZADA
  // ═══════════════════════════════════════════════════════════════════════════

  static String get _platformLabel {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return Platform.operatingSystem;
  }

  static String get _buildModeLabel {
    if (kDebugMode) return 'DEBUG';
    if (kReleaseMode) return 'RELEASE';
    return 'PROFILE';
  }

  /// Devuelve `true` cuando debe usarse un ID de prueba oficial de Google.
  /// Prioridad:
  /// 1. `--dart-define=FORCE_TEST_ADS=true|false` si fue provisto explícitamente.
  /// 2. `kDebugMode || _useTestAdsDuringSuspension`.
  static bool get shouldUseTestAds {
    if (_hasForceTestAdsDefine) {
      return _forceTestAdsDefineValue;
    }
    return kDebugMode || _useTestAdsDuringSuspension;
  }

  static String get _resolutionReason {
    if (_hasForceTestAdsDefine) {
      return 'dart_define_FORCE_TEST_ADS=$_forceTestAdsDefineValue';
    }
    if (kReleaseMode && _useTestAdsDuringSuspension) {
      return 'forzado_en_release_por_sancion_activa';
    }
    if (kDebugMode && _useTestAdsDuringSuspension) {
      return 'debug_y_sancion_activa';
    }
    if (kDebugMode) {
      return 'kDebugMode_activo';
    }
    if (_useTestAdsDuringSuspension) {
      return '_useTestAdsDuringSuspension_activo';
    }
    return 'produccion_habilitada';
  }

  static void _log(String step, String message) {
    debugPrint(
        '📢 [AdConfig][$_platformLabel][$_buildModeLabel][$step] $message');
  }

  static String _resolveUnitId({
    required AdFormatType format,
    required String testAndroid,
    required String testIOS,
    required String realAndroid,
    required String realIOS,
  }) {
    _log(
      'Paso 1/3',
      'Evaluando formato=${format.name} | shouldUseTestAds=$shouldUseTestAds | '
          'motivo=$_resolutionReason | suspensionFlag=$_useTestAdsDuringSuspension',
    );

    final bool useTest = shouldUseTestAds;
    final String modeLabel = useTest ? 'PRUEBA' : 'REAL';

    if (kReleaseMode && useTest) {
      _log(
        'Paso 2/3',
        '🛡️ Modo RELEASE con IDs de PRUEBA forzado para ${format.name} '
            '(seguro durante sanción/restricción de AdMob).',
      );
    } else if (!useTest && Platform.isIOS) {
      _log(
        'Paso 2/3',
        '⚠️ Modo REAL en iOS para ${format.name}: verifica IDs reales en AdMob antes de publicar.',
      );
    } else {
      _log(
        'Paso 2/3',
        'Seleccionando ID de $modeLabel para ${format.name} en $_platformLabel.',
      );
    }

    final String selectedId;
    if (!Platform.isAndroid && !Platform.isIOS) {
      _log(
        'Paso 2/3',
        '⚠️ Plataforma no móvil (${Platform.operatingSystem}); aplicando respaldo Android ($modeLabel).',
      );
      selectedId = useTest ? testAndroid : realAndroid;
    } else if (Platform.isAndroid) {
      selectedId = useTest ? testAndroid : realAndroid;
    } else {
      selectedId = useTest ? testIOS : realIOS;
    }

    _log(
      'Paso 3/3',
      '✅ ${format.name} [$modeLabel] -> AdUnitId=$selectedId',
    );
    return selectedId;
  }

  /// Imprime y devuelve un diagnóstico completo de la configuración actual.
  static Map<String, Object> debugSnapshot() {
    final snapshot = <String, Object>{
      'platform': _platformLabel,
      'buildMode': _buildModeLabel,
      'kDebugMode': kDebugMode,
      'kReleaseMode': kReleaseMode,
      'useTestAdsDuringSuspension': _useTestAdsDuringSuspension,
      'hasForceTestAdsDefine': _hasForceTestAdsDefine,
      'forceTestAdsDefineValue': _forceTestAdsDefineValue,
      'shouldUseTestAds': shouldUseTestAds,
      'resolutionReason': _resolutionReason,
    };
    _log('Snapshot', 'Estado actual de AdConfig: $snapshot');
    return snapshot;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // GETTERS PÚBLICOS POR FORMATO DE ANUNCIO
  // ═══════════════════════════════════════════════════════════════════════════

  static String get bannerAdUnitId => _resolveUnitId(
        format: AdFormatType.banner,
        testAndroid: _testBannerAndroid,
        testIOS: _testBannerIOS,
        realAndroid: _realBannerAndroid,
        realIOS: _realBannerIOS,
      );

  static String get interstitialAdUnitId => _resolveUnitId(
        format: AdFormatType.interstitial,
        testAndroid: _testInterstitialAndroid,
        testIOS: _testInterstitialIOS,
        realAndroid: _realInterstitialAndroid,
        realIOS: _realInterstitialIOS,
      );

  static String get rewardedAdUnitId => _resolveUnitId(
        format: AdFormatType.rewarded,
        testAndroid: _testRewardedAndroid,
        testIOS: _testRewardedIOS,
        realAndroid: _realRewardedAndroid,
        realIOS: _realRewardedIOS,
      );
}
