// lib/widgets/admob_banner_widget.dart
// Banner anclado inferior con observabilidad completa, ciclo de vida seguro
// y alineación con AdConfig para entornos debug, release y transición post-sanción.

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/config/ad_config.dart';

class AdMobBannerWidget extends StatefulWidget {
  final AdSize adSize;

  const AdMobBannerWidget({
    super.key,
    this.adSize = AdSize.banner,
  });

  @override
  State<AdMobBannerWidget> createState() => _AdMobBannerWidgetState();
}

class _AdMobBannerWidgetState extends State<AdMobBannerWidget> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;
  bool _isLoading = false;

  void _log(String step, String message) {
    debugPrint('💰 [AdMobBanner][$step] $message');
  }

  void _logWarn(String step, String message) {
    debugPrint('⚠️ [AdMobBanner][$step] $message');
  }

  void _logError(
    String step,
    String message, [
    Object? error,
    StackTrace? stack,
  ]) {
    debugPrint('❌ [AdMobBanner][$step] $message');
    if (error != null) debugPrint('   → error: $error');
    if (stack != null) debugPrint('   → stack: $stack');
  }

  @override
  void initState() {
    super.initState();
    _log(
      'initState',
      'Inicializando widget de banner | size=${widget.adSize.width}x${widget.adSize.height} | kDebugMode=$kDebugMode.',
    );
    _loadBannerAd();
  }

  void _disposeCurrentAd({String reason = 'reemplazo'}) {
    if (_bannerAd != null) {
      _log(
        'disposeAd',
        'Liberando instancia previa de BannerAd (motivo: $reason)...',
      );
      _bannerAd?.dispose();
      _bannerAd = null;
    }
    _isLoaded = false;
    _isLoading = false;
  }

  void _loadBannerAd() {
    if (_isLoading) {
      _logWarn(
        '_loadBannerAd',
        'Ya hay una carga de BannerAd en progreso; ignorando solicitud duplicada.',
      );
      return;
    }

    _log('_loadBannerAd', '[Paso 1/4] Resolviendo AdUnitId desde AdConfig...');
    final String adUnitId = AdConfig.bannerAdUnitId;
    final bool isTestMode = AdConfig.shouldUseTestAds;
    final String envLabel = isTestMode ? 'PRUEBA' : 'REAL';

    _disposeCurrentAd(reason: 'nueva carga');
    _isLoading = true;

    _log(
      '_loadBannerAd',
      '[Paso 2/4] Configurando BannerAd | entorno=$envLabel | kDebugMode=$kDebugMode | '
          'size=${widget.adSize.width}x${widget.adSize.height} | unitId=$adUnitId',
    );

    final banner = BannerAd(
      adUnitId: adUnitId,
      size: widget.adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          _log(
            'onAdLoaded',
            '[Paso 4/4] ✅ Banner cargado y listo para renderizar (${ad.adUnitId}).',
          );
          if (!mounted) {
            _logWarn(
              'onAdLoaded',
              'Widget desmontado tras cargar banner; liberando anuncio para evitar fugas.',
            );
            ad.dispose();
            return;
          }
          setState(() {
            _bannerAd = ad as BannerAd;
            _isLoaded = true;
            _isLoading = false;
          });
        },
        onAdFailedToLoad: (ad, error) {
          _logError(
            'onAdFailedToLoad',
            'Fallo al cargar banner: ${error.message} (code=${error.code}, domain=${error.domain}).',
          );
          ad.dispose();
          if (!mounted) return;
          setState(() {
            if (identical(_bannerAd, ad)) {
              _bannerAd = null;
            }
            _isLoaded = false;
            _isLoading = false;
          });
        },
        onAdOpened: (ad) {
          _log(
            'onAdOpened',
            '📱 El usuario abrió el anuncio (pantalla completa / destino externo).',
          );
        },
        onAdClosed: (ad) {
          _log(
            'onAdClosed',
            '📱 El usuario cerró el anuncio y regresó a la aplicación.',
          );
        },
        onAdImpression: (ad) {
          _log(
            'onAdImpression',
            '👁️ Impresión registrada y facturable por AdMob (${ad.adUnitId}).',
          );
        },
        onAdClicked: (ad) {
          _log(
            'onAdClicked',
            '👆 Clic registrado en el banner (${ad.adUnitId}).',
          );
        },
      ),
    );

    _bannerAd = banner;

    try {
      _log('_loadBannerAd', '[Paso 3/4] Invocando BannerAd.load()...');
      banner.load();
    } catch (e, stack) {
      _logError(
        '_loadBannerAd',
        '💥 Excepción crítica al invocar load().',
        e,
        stack,
      );
      banner.dispose();
      if (mounted) {
        setState(() {
          if (identical(_bannerAd, banner)) {
            _bannerAd = null;
          }
          _isLoaded = false;
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _log('dispose', '🧹 Limpiando recursos de AdMobBannerWidget...');
    _disposeCurrentAd(reason: 'dispose del widget');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double fallbackHeight = widget.adSize.height.toDouble();

    if (!_isLoaded || _bannerAd == null) {
      _log(
        'build',
        'Renderizando placeholder reservado (${fallbackHeight.toStringAsFixed(0)}px) | '
            'isLoaded=$_isLoaded | hasAd=${_bannerAd != null} | isLoading=$_isLoading.',
      );
      return SizedBox(
        width: double.infinity,
        height: fallbackHeight,
      );
    }

    final double loadedHeight = _bannerAd!.size.height.toDouble();
    _log(
      'build',
      'Renderizando BannerAd activo (${_bannerAd!.size.width}x${_bannerAd!.size.height}).',
    );

    return Container(
      alignment: Alignment.center,
      width: double.infinity,
      height: loadedHeight,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.85),
        border: Border(
          top: BorderSide(
            color: const Color(0xFF00D4FF).withValues(alpha: 0.3),
            width: 0.5,
          ),
        ),
      ),
      child: AdWidget(key: ValueKey(_bannerAd.hashCode), ad: _bannerAd!),
    );
  }
}
