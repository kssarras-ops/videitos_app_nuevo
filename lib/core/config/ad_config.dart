// lib/core/config/ad_config.dart
// Configuración centralizada de IDs de AdMob.
// [ACTUALIZADO 2026-12-10]: Sanción de AdMob LEVANTADA.
// - Flag _useTestAdsDuringSuspension = false → Anuncios reales en release.
// - Android: IDs reales configurados.
// - iOS: IDs reales configurados (bloques creados el 2026-12-10).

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
  // 🚨 FLAG DE SEGURIDAD (SANCIÓN / RESTRICCIÓN DE ADMOB)
  // ═══════════════════════════════════════════════════════════════════════════
  // [LOG][CRÍTICO] Cambiado a `false` el 2026-12-10 porque la sanción de
  // AdMob fue LEVANTADA. Ahora en release se sirven anuncios reales.
  //
  // Si en el futuro hay otra sanción/restricción, cambiar a `true`
  // inmediatamente para proteger la cuenta de impresiones inválidas.
  static const bool _useTestAdsDuringSuspension = false;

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
  // IDs REALES DE PRODUCCIÓN
  // ═══════════════════════════════════════════════════════════════════════════
  // [LOG] Android: IDs reales extraídos de AdMob Console el 2026-12-10.
  static const String _realBannerAndroid =
      'ca-app-pub-9211240922699669/1117526493';
  static const String _realInterstitialAndroid =
      'ca-app-pub-9211240922699669/4261641148';
  static const String _realRewardedAndroid =
      'ca-app-pub-9211240922699669/7817742770';

  // [LOG][✅ ACTUALIZADO] iOS: IDs reales extraídos de AdMob Console el 2026-12-10.
  static const String _realBannerIOS = 'ca-app-pub-9211240922699669/4627265743';
  static const String _realInterstitialIOS =
      'ca-app-pub-9211240922699669/6211810150';
  static const String _realRewardedIOS =
      'ca-app-pub-9211240922699669/7761916734';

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

  /// Verifica si los IDs reales de iOS siguen siendo placeholders de prueba.
  /// Si devuelve `true`, es un error crítico de configuración en release.
  static bool get _isIOSUsingPlaceholderRealIds {
    return _realBannerIOS.contains('3940256099942544') ||
        _realInterstitialIOS.contains('3940256099942544') ||
        _realRewardedIOS.contains('3940256099942544');
  }

  /// Verifica que un ID real no esté vacío o malformado.
  static bool _isValidAdUnitId(String id) {
    return id.isNotEmpty && id.contains('ca-app-pub-') && id.contains('/');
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

    bool useTest = shouldUseTestAds;
    String modeLabel = useTest ? 'PRUEBA' : 'REAL';

    // [LOG] Advertencia crítica si iOS en release sigue con IDs de prueba
    if (!useTest && Platform.isIOS && _isIOSUsingPlaceholderRealIds) {
      _log(
        'Paso 2/3',
        '⚠️ [CRÍTICO] iOS en RELEASE con IDs de PRUEBA. Los anuncios NO '
            'generarán ingresos. Crear Ad Units en AdMob Console y actualizar '
            '_realBannerIOS, _realInterstitialIOS, _realRewardedIOS.',
      );
    }

    if (kReleaseMode && useTest) {
      _log(
        'Paso 2/3',
        '🛡️ Modo RELEASE con IDs de PRUEBA forzado para ${format.name} '
            '(seguro durante sanción/restricción de AdMob).',
      );
    } else if (!useTest && Platform.isIOS) {
      _log(
        'Paso 2/3',
        '✅ Modo REAL en iOS para ${format.name}: IDs reales verificados.',
      );
    } else {
      _log(
        'Paso 2/3',
        'Seleccionando ID de $modeLabel para ${format.name} en $_platformLabel.',
      );
    }

    String selectedId;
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

    // [LOG][FORENSE] Validación de seguridad: si el ID seleccionado es inválido,
    // forzamos fallback a prueba para evitar crashes en producción.
    if (!useTest && !_isValidAdUnitId(selectedId)) {
      _log(
        'Paso 3/3',
        '❌ [CRÍTICO] ID real inválido o vacío para ${format.name}. '
            'Aplicando fallback a ID de prueba. Revisa ad_config.dart.',
      );
      selectedId = Platform.isAndroid ? testAndroid : testIOS;
      modeLabel = 'FALLBACK_PRUEBA';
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
      'isIOSUsingPlaceholderRealIds': _isIOSUsingPlaceholderRealIds,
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
