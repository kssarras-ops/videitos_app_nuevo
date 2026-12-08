// lib/screens/feed_screen.dart
// Versión Definitiva — Gestión Inteligente de Memoria, Paginación y Reintentos
// Soluciona OutOfMemoryError, videos congelados, límite de feed y fallos de red.

import 'dart:async';
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../services/ads_service.dart';
import '../services/api_service.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// FEED SCREEN — Pantalla principal de videos con Banner Anclado
/// ═══════════════════════════════════════════════════════════════════════════
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  // ─── ESTADO DEL FEED Y PAGINACIÓN ────────────────────────────────
  List<dynamic> _videos = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true; // [LOG] Controla si hay más páginas disponibles
  String? _errorMessage;
  int _currentPage = 1;
  final ScrollController _scrollController = ScrollController();
  Timer? _scrollDebounce; // [LOG] Evita múltiples cargas por scroll rápido

  // ─── ADMOB: BANNER ANCLADO ───────────────────────────────────────
  BannerAd? _bannerAd;
  bool _isBannerLoaded = false;
  int _bannerRetryCount = 0;
  static const int _maxBannerRetries = 3;

  @override
  void initState() {
    super.initState();
    _log('initState', 'Inicializando FeedScreen...');

    _scrollController.addListener(_scrollListener);
    _loadVideos(isRefresh: true);
    _loadBannerAd();
  }

  @override
  void dispose() {
    _log('dispose', 'Liberando recursos del banner, scroll y timer.');
    _scrollDebounce?.cancel();
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    _bannerAd?.dispose();
    super.dispose();
  }

  void _scrollListener() {
    // [LOG] Debounce: espera 300ms después del último scroll para ejecutar
    if (_scrollDebounce?.isActive ?? false) _scrollDebounce!.cancel();
    _scrollDebounce = Timer(const Duration(milliseconds: 300), () {
      if (_scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 500 &&
          !_isLoadingMore &&
          !_isLoading &&
          _hasMore) {
        _log('scrollListener', 'Cerca del final. Cargando más videos...');
        _loadVideos();
      }
    });
  }

  // ─── LOGS FORENSES ───────────────────────────────────────────────
  void _log(String tag, String message) =>
      debugPrint('🩺 [FeedScreen][$tag] $message');
  void _logError(String tag, String message, [Object? error]) {
    debugPrint('❌ [FeedScreen][$tag] $message');
    if (error != null) debugPrint('    → Detalle error: $error');
  }

  // ─── CARGA DE BANNER ADMOB CON REINTENTOS ────────────────────────
  void _loadBannerAd() {
    if (_bannerRetryCount >= _maxBannerRetries) {
      _logError('_loadBannerAd', 'Máximo de reintentos alcanzado. Abortando.');
      return;
    }

    try {
      _bannerAd = AdsService().createBannerAd(
        onLoaded: () {
          _log('_loadBannerAd', '✅ Banner cargado exitosamente.');
          if (mounted) setState(() => _isBannerLoaded = true);
        },
        onFailed: (error) {
          _logError(
              '_loadBannerAd',
              'Fallo al cargar banner (Intento ${_bannerRetryCount + 1}/$_maxBannerRetries).',
              error);
          if (mounted) setState(() => _isBannerLoaded = false);
          _bannerRetryCount++;
          // [LOG] Reintento exponencial: 2s, 4s, 8s...
          if (_bannerRetryCount < _maxBannerRetries) {
            Future.delayed(Duration(seconds: 2 * _bannerRetryCount), () {
              if (mounted) _loadBannerAd();
            });
          }
        },
      );
    } catch (e) {
      _logError('_loadBannerAd', 'Excepción al invocar createBannerAd', e);
      _bannerRetryCount++;
      if (_bannerRetryCount < _maxBannerRetries) {
        Future.delayed(Duration(seconds: 2 * _bannerRetryCount), () {
          if (mounted) _loadBannerAd();
        });
      }
    }
  }

  // ─── CARGAR VIDEOS (PAGINACIÓN INTELIGENTE CON FIN DE LISTA) ─────
  Future<void> _loadVideos({bool isRefresh = false}) async {
    if (isRefresh) {
      _currentPage = 1;
      _hasMore = true; // [LOG] Reinicia el flag al refrescar
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    } else if (!_hasMore) {
      return; // [LOG] No hay más páginas, aborta
    } else {
      setState(() => _isLoadingMore = true);
    }

    try {
      _log('_loadVideos', 'Consultando PocketBase - Página $_currentPage...');

      final result = await ApiService.instance.fetchVideos(
        page: _currentPage,
        perPage: 10,
      );

      if (mounted) {
        setState(() {
          if (isRefresh) {
            _videos = result.items;
          } else {
            _videos.addAll(result.items);
          }
          // [LOG] Detecta si hay más páginas por cargar
          _hasMore = _currentPage < result.totalPages;
          _currentPage++;
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
      _log('_loadVideos',
          '✅ ${result.items.length} videos cargados. Total en memoria: ${_videos.length}. ¿Hay más? $_hasMore');
    } catch (e) {
      // [LOG FORENSE] Eliminado 'stack' porque no se usaba y generaba warning.
      _logError('_loadVideos', 'Error crítico al consultar PocketBase.', e);
      if (mounted) {
        setState(() {
          _errorMessage = 'Error al conectar con el servidor: $e';
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _onRefresh() async {
    await _loadVideos(isRefresh: true);
  }

  // ─── BUILD PRINCIPAL ─────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00D4FF))),
        ),
      );
    }

    if (_errorMessage != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline,
                    size: 60, color: Colors.redAccent),
                const SizedBox(height: 20),
                Text(_errorMessage!,
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(color: Colors.redAccent, fontSize: 16)),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                    onPressed: () => _loadVideos(isRefresh: true),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar')),
              ],
            ),
          ),
        ),
      );
    }

    if (_videos.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: RefreshIndicator(
          onRefresh: _onRefresh,
          color: const Color(0xFF00D4FF),
          child: ListView(
            children: const [
              SizedBox(height: 200),
              Icon(Icons.video_library_outlined, size: 80, color: Colors.grey),
              SizedBox(height: 20),
              Center(
                  child: Text('No hay videos disponibles aún',
                      style: TextStyle(fontSize: 18, color: Colors.grey))),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _onRefresh,
            color: const Color(0xFF00D4FF),
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.only(bottom: 70),
              itemCount: _videos.length + (_isLoadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _videos.length) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16.0),
                      child:
                          CircularProgressIndicator(color: Color(0xFF00D4FF)),
                    ),
                  );
                }
                final video = _videos[index];
                return _VideoCard(
                  video: video,
                  onVideoViewed: () => AdsService().onVideoViewed(),
                );
              },
            ),
          ),
          // [LOG] Mensaje de "Fin de lista" cuando no hay más videos
          if (!_hasMore && _videos.isNotEmpty)
            Positioned(
              bottom: 80,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text('Has visto todos los videos',
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                ),
              ),
            ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.9),
                border: Border(
                    top: BorderSide(
                        color: const Color(0xFF00D4FF).withValues(alpha: 0.3),
                        width: 0.5)),
              ),
              child: _buildBannerAdWidget(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBannerAdWidget() {
    if (!_isBannerLoaded || _bannerAd == null) {
      return const SizedBox(
          height: 50,
          child: Center(
              child: Text('Cargando anuncio...',
                  style: TextStyle(color: Colors.grey, fontSize: 12))));
    }
    return SizedBox(
        width: _bannerAd!.size.width.toDouble(),
        height: _bannerAd!.size.height.toDouble(),
        child: AdWidget(ad: _bannerAd!));
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// VIDEO CARD — CONTROL INTELIGENTE DE MEMORIA (FIX OOM)
// ═══════════════════════════════════════════════════════════════════════════
class _VideoCard extends StatefulWidget {
  final dynamic video;
  final VoidCallback? onVideoViewed;

  const _VideoCard({required this.video, this.onVideoViewed});

  @override
  State<_VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<_VideoCard> {
  VideoPlayerController? _controller;
  ChewieController? _chewieController;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _viewNotified = false;
  bool _isPlayerDisposed = false;
  bool _isInitializing = false; // [LOG] Evita inicializaciones concurrentes

  @override
  void initState() {
    super.initState();
    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    // [LOG] Protección contra inicializaciones concurrentes
    if (_isInitializing) return;
    _isInitializing = true;
    _isPlayerDisposed = false;

    try {
      final videoFile = widget.video.data['archivo_video'] ??
          widget.video.getStringValue('archivo_video');

      if (videoFile == null || videoFile.toString().isEmpty) {
        if (mounted) {
          setState(() {
            _isInitialized = true;
            _hasError = true;
          });
        }
        _isInitializing = false;
        return;
      }

      final baseUrl = ApiService.instance.baseUrl;
      final fileUrl =
          '$baseUrl/api/files/videitos/${widget.video.id}/$videoFile';

      _controller = VideoPlayerController.networkUrl(Uri.parse(fileUrl));
      await _controller!.initialize();
      await _controller!.setLooping(true);
      await _controller!.setVolume(0.0);

      _chewieController = ChewieController(
        videoPlayerController: _controller!,
        autoPlay: false,
        looping: true,
        showControls: true,
        materialProgressColors: ChewieProgressColors(
          playedColor: const Color(0xFF00D4FF),
          handleColor: const Color(0xFF00D4FF),
          backgroundColor: Colors.grey,
          bufferedColor: Colors.white54,
        ),
      );

      if (!_viewNotified) {
        _viewNotified = true;
        widget.onVideoViewed?.call();
      }

      if (mounted) {
        setState(() => _isInitialized = true);
      }
    } catch (e) {
      debugPrint('❌ [_VideoCard] Excepción inicializando video: $e');
      if (mounted) {
        setState(() {
          _isInitialized = true;
          _hasError = true;
        });
      }
    } finally {
      _isInitializing = false;
    }
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  // 🛡️ GESTIÓN DE MEMORIA (SOLUCIONA EL OOM)
  void _onVisibilityChanged(VisibilityInfo info) {
    if (!_isInitialized || _hasError) return;

    if (info.visibleFraction == 0.0) {
      _log('visibility',
          'Video fuera de pantalla. Pausando y destruyendo controlador.');
      _controller?.pause();
      _chewieController?.dispose();
      _controller?.dispose();
      _chewieController = null;
      _controller = null;
      _isPlayerDisposed = true;
    } else if (info.visibleFraction > 0.5 && _isPlayerDisposed) {
      _log('visibility', 'Video visible nuevamente. Re-inicializando...');
      _initializePlayer();
    } else if (info.visibleFraction > 0.8) {
      _controller?.play();
    }
  }

  void _log(String tag, String message) =>
      debugPrint('🎥 [_VideoCard][$tag] $message');

  @override
  Widget build(BuildContext context) {
    final title = widget.video.data['titulo']?.toString() ?? 'Sin título';
    final creator = widget.video.expand?['creador'];
    final username = creator?['username']?.toString() ??
        creator?['name']?.toString() ??
        'Usuario desconocido';

    return VisibilityDetector(
      key: Key(widget.video.id),
      onVisibilityChanged: _onVisibilityChanged,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        color: const Color(0xFF1A1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 4,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Creador: @$username',
                      style: const TextStyle(color: Colors.grey, fontSize: 13)),
                ],
              ),
            ),
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(16)),
              child: Container(
                height: 320,
                color: Colors.black,
                child: _buildPlayerContent(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayerContent() {
    if (_hasError) {
      return const Center(
          child: Icon(Icons.videocam_off_rounded,
              size: 50, color: Colors.redAccent));
    }
    if (_isPlayerDisposed) {
      return const Center(
          child: Text('Video pausado para ahorrar memoria',
              style: TextStyle(color: Colors.white54)));
    }
    if (_isInitialized && _chewieController != null) {
      return Chewie(controller: _chewieController!);
    }
    return const Center(
        child: CircularProgressIndicator(color: Color(0xFF00D4FF)));
  }
}
