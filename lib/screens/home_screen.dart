// lib/screens/home_screen.dart
// Versión Definitiva — HomeScreen + Feed TikTok + Banner AdMob
// [ACTUALIZADO 2026-12-14]:
// - Usa ProfileScreen externo (profile_screen.dart)
// - SharePlus moderno (share_plus 13.x)
// - expand: 'creador' en feed
// - Sin MyVideosScreen/VideoCardMini legacy
// - Logs forenses paso a paso

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:share_plus/share_plus.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/config/ad_config.dart';
import '../services/api_service.dart';
import '../services/ads_service.dart';
import 'upload_screen.dart';
import 'profile_screen.dart';

// ─── CACHE MANAGER PERSONALIZADO ──────────────────────────────────
class CustomCacheManager extends CacheManager {
  static const key = 'videitosCache';
  static final CustomCacheManager _instance = CustomCacheManager._internal();
  factory CustomCacheManager() => _instance;
  CustomCacheManager._internal()
      : super(
          Config(
            key,
            stalePeriod: const Duration(days: 7),
            maxNrOfCacheObjects: 100,
            fileService: HttpFileService(),
          ),
        );
}

// ─── HOME SCREEN ──────────────────────────────────────────────────
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    debugPrint(
        '🩺 [HomeScreen][initState] Inicializando contenedor de pestañas...');
    _pages = const [
      FeedScreen(),
      UploadScreen(),
      ProfileScreen(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('🩺 [HomeScreen][build] Renderizando índice=$_selectedIndex');
    return Scaffold(
      body: _pages[_selectedIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        backgroundColor: Colors.black,
        selectedItemColor: const Color(0xFF00D4FF),
        unselectedItemColor: Colors.grey,
        onTap: (index) {
          if (index == 1 && !ApiService.instance.isLoggedIn) {
            debugPrint('⚠️ [HomeScreen][onTap] Intento de subir sin sesión.');
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content: Text('Debes iniciar sesión para subir videos')),
            );
            return;
          }
          debugPrint('🩺 [HomeScreen][onTap] Cambiando a pestaña=$index');
          setState(() => _selectedIndex = index);
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Feed'),
          BottomNavigationBarItem(icon: Icon(Icons.add_circle), label: 'Subir'),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }
}

// ─── FEED SCREEN CON BÚSQUEDA Y BANNER ANCLADO ────────────────────
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  List<dynamic> _videos = [];
  bool _isLoading = true;
  String _error = '';
  String _searchQuery = '';
  Timer? _debounceTimer;
  final PageController _pageController = PageController();
  int _currentPage = 0;

  BannerAd? _bannerAd;
  bool _isBannerLoaded = false;

  @override
  void initState() {
    super.initState();
    debugPrint('🩺 [FeedScreen][initState] Cargando feed y banner...');
    debugPrint(
        '🩺 [FeedScreen][initState] AdConfig: ${AdConfig.debugSnapshot()}');
    _loadVideos();
    _loadBannerAd();
    _pageController.addListener(_onPageChange);
  }

  @override
  void dispose() {
    debugPrint('🩺 [FeedScreen][dispose] Liberando recursos...');
    _debounceTimer?.cancel();
    _pageController.removeListener(_onPageChange);
    _pageController.dispose();
    _bannerAd?.dispose();
    super.dispose();
  }

  void _loadBannerAd() {
    debugPrint('🩺 [FeedScreen][_loadBannerAd] Solicitando banner AdMob...');
    try {
      _bannerAd = AdsService().createBannerAd(
        onLoaded: () {
          debugPrint('✅ [FeedScreen][_loadBannerAd] Banner cargado.');
          if (mounted) setState(() => _isBannerLoaded = true);
        },
        onFailed: (error) {
          debugPrint('❌ [FeedScreen][_loadBannerAd] Error: ${error.message}');
          if (mounted) setState(() => _isBannerLoaded = false);
        },
      );
    } catch (e, st) {
      debugPrint('💥 [FeedScreen][_loadBannerAd] Excepción: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  void _onPageChange() {
    final newPage = _pageController.page?.round() ?? 0;
    if (newPage != _currentPage) {
      debugPrint('🩺 [FeedScreen][_onPageChange] Página=$newPage');
      _currentPage = newPage;
      _preloadVideo(_currentPage);
    }
  }

  Future<void> _preloadVideo(int index) async {
    if (index < 0 || index >= _videos.length) return;
    try {
      final video = _videos[index];
      final videoFile = video.data['archivo_video'] ?? '';
      if (videoFile.isEmpty) return;
      final videoUrl =
          '${ApiService.instance.baseUrl}/api/files/videitos/${video.id}/$videoFile';
      CustomCacheManager().getSingleFile(videoUrl).then((_) {
        debugPrint('📦 [FeedScreen][_preloadVideo] Precargado índice=$index');
      }).catchError((_) {});
    } catch (e) {
      debugPrint('⚠️ [FeedScreen][_preloadVideo] Error: $e');
    }
  }

  Future<void> _loadVideos() async {
    if (!ApiService.instance.isLoggedIn) {
      debugPrint('⚠️ [FeedScreen][_loadVideos] Usuario no autenticado.');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Inicia sesión para ver videos.';
        });
      }
      return;
    }

    setState(() => _isLoading = true);
    try {
      debugPrint(
          '🩺 [FeedScreen][_loadVideos] Consultando "videitos" filtro="$_searchQuery"');
      String filter = '';
      if (_searchQuery.isNotEmpty) {
        filter = 'titulo ~ "$_searchQuery"';
      }

      final result = await ApiService.instance.pb
          .collection('videitos')
          .getList(
            sort: '-created',
            perPage: 50,
            filter: filter.isEmpty ? null : filter,
            expand: 'creador',
          )
          .timeout(const Duration(seconds: 15));

      if (mounted) {
        setState(() {
          _videos = result.items;
          _isLoading = false;
          _error = '';
        });
        debugPrint(
            '✅ [FeedScreen][_loadVideos] Cargados ${_videos.length} videos.');
        if (_videos.isNotEmpty) _preloadVideo(0);
      }
    } catch (e, st) {
      debugPrint('❌ [FeedScreen][_loadVideos] Error: $e');
      debugPrintStack(stackTrace: st);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Error al cargar videos: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Videitos'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                hintText: 'Buscar videos...',
                hintStyle: TextStyle(color: Colors.grey),
                prefixIcon: Icon(Icons.search, color: Colors.grey),
                border: OutlineInputBorder(),
                filled: true,
                fillColor: Colors.black,
              ),
              onChanged: (query) {
                _debounceTimer?.cancel();
                _debounceTimer = Timer(const Duration(milliseconds: 500), () {
                  setState(() => _searchQuery = query);
                  _loadVideos();
                });
              },
            ),
          ),
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00D4FF)),
        ),
      );
    }

    if (_error.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 60, color: Colors.grey),
            const SizedBox(height: 20),
            Text(_error, style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 20),
            ElevatedButton(
                onPressed: _loadVideos, child: const Text('Reintentar')),
          ],
        ),
      );
    }

    if (_videos.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.video_library, size: 60, color: Colors.grey),
            const SizedBox(height: 20),
            Text(
              _searchQuery.isNotEmpty
                  ? 'No se encontraron videos para "$_searchQuery"'
                  : 'Aún no hay videos. ¡Sé el primero en subir uno!',
              style: const TextStyle(color: Colors.grey, fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          bottom: 55,
          child: PageView.builder(
            controller: _pageController,
            scrollDirection: Axis.vertical,
            itemCount: _videos.length,
            itemBuilder: (context, index) {
              final video = _videos[index];
              final videoId = video.id;
              final videoFile = video.data['archivo_video'] ?? '';
              final titulo = (video.data['titulo'] ?? 'Sin título').toString();

              String creador = 'Usuario';
              try {
                final expand = video.expand;
                if (expand != null && expand.containsKey('creador')) {
                  final rel = expand['creador'];
                  if (rel is Map) {
                    creador = (rel['username'] ??
                            rel['name'] ??
                            rel['email'] ??
                            'Usuario')
                        .toString();
                  }
                } else if (video.data['creador'] != null) {
                  creador = video.data['creador'].toString();
                }
              } catch (e) {
                debugPrint(
                    '⚠️ [FeedScreen][_buildBody] Error leyendo creador: $e');
              }

              final videoUrl =
                  '${ApiService.instance.baseUrl}/api/files/videitos/$videoId/$videoFile';

              return TikTokVideoCard(
                key: ValueKey('video_$videoId'),
                videoUrl: videoUrl,
                title: titulo,
                creator: creador,
                index: index,
                onVideoViewed: () => AdsService().onVideoViewed(),
              );
            },
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.9),
              border: Border(
                top: BorderSide(
                  color: const Color(0xFF00D4FF).withValues(alpha: 0.3),
                  width: 0.5,
                ),
              ),
            ),
            child: _buildBannerAdWidget(),
          ),
        ),
      ],
    );
  }

  Widget _buildBannerAdWidget() {
    if (!_isBannerLoaded || _bannerAd == null) {
      return const SizedBox(
        height: 50,
        child: Center(
          child: Text('Cargando anuncio...',
              style: TextStyle(color: Colors.grey, fontSize: 11)),
        ),
      );
    }
    return SizedBox(
      width: _bannerAd!.size.width.toDouble(),
      height: _bannerAd!.size.height.toDouble(),
      child: AdWidget(ad: _bannerAd!),
    );
  }
}

// ─── WIDGET DE VIDEO TIKTOK-LIKE ──────────────────────────────────
class TikTokVideoCard extends StatefulWidget {
  final String videoUrl;
  final String title;
  final String creator;
  final int index;
  final VoidCallback? onVideoViewed;

  const TikTokVideoCard({
    super.key,
    required this.videoUrl,
    required this.title,
    required this.creator,
    required this.index,
    this.onVideoViewed,
  });

  @override
  State<TikTokVideoCard> createState() => _TikTokVideoCardState();
}

class _TikTokVideoCardState extends State<TikTokVideoCard> {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _isLoading = false;
  bool _hasError = false;
  bool _isPlaying = false;
  int _likes = 0;
  bool _isLiked = false;
  bool _isInitializing = false;
  Timer? _autoPlayTimer;
  bool _viewNotified = false;

  @override
  void initState() {
    super.initState();
    _likes = 42 + (widget.index * 7) % 100;
  }

  Future<void> _initializeVideo() async {
    if (_isInitialized || _isInitializing || _isLoading) return;

    setState(() {
      _isInitializing = true;
      _isLoading = true;
    });

    try {
      debugPrint('🩺 [TikTok][_init] Cargando video #${widget.index}');
      final file = await CustomCacheManager().getSingleFile(widget.videoUrl);
      _controller = VideoPlayerController.file(file);
      await _controller!.initialize();
      await _controller!.setLooping(true);

      if (!mounted) return;

      setState(() {
        _isInitialized = true;
        _isLoading = false;
        _isInitializing = false;
        _hasError = false;
      });

      if (!_viewNotified) {
        _viewNotified = true;
        widget.onVideoViewed?.call();
      }
      debugPrint('✅ [TikTok][_init] Video #${widget.index} listo.');
    } catch (e, st) {
      debugPrint('❌ [TikTok][_init] Error #${widget.index}: $e');
      debugPrintStack(stackTrace: st);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isInitializing = false;
          _hasError = true;
        });
      }
    }
  }

  void _togglePlayPause() {
    if (_controller == null || !_isInitialized || _hasError) return;
    if (_controller!.value.isPlaying) {
      _controller!.pause();
      setState(() => _isPlaying = false);
    } else {
      _controller!.play();
      setState(() => _isPlaying = true);
    }
  }

  void _toggleLike() {
    setState(() {
      _isLiked = !_isLiked;
      _likes += _isLiked ? 1 : -1;
    });
  }

  Future<void> _shareVideo() async {
    debugPrint('🩺 [TikTok][_shareVideo] Compartiendo #${widget.index}');
    try {
      await SharePlus.instance.share(
        ShareParams(
          text:
              '🎬 ${widget.title}\n👤 @${widget.creator}\n📹 ${widget.videoUrl}',
          subject: 'Video de Videitos',
        ),
      );
    } catch (e, st) {
      debugPrint('❌ [TikTok][_shareVideo] Error: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  @override
  void dispose() {
    _autoPlayTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;

    return VisibilityDetector(
      key: Key('vis_${widget.index}'),
      onVisibilityChanged: (info) {
        final visible = info.visibleFraction > 0.7;
        if (visible) {
          if (!_isInitialized && !_isInitializing && !_isLoading) {
            _initializeVideo();
          }
          if (_isInitialized && _controller != null && !_hasError) {
            if (!_controller!.value.isPlaying) {
              _autoPlayTimer?.cancel();
              _autoPlayTimer = Timer(const Duration(milliseconds: 300), () {
                if (mounted &&
                    _controller != null &&
                    !_controller!.value.isPlaying) {
                  _controller!.play();
                  setState(() => _isPlaying = true);
                }
              });
            }
          }
        } else {
          _autoPlayTimer?.cancel();
          if (_isInitialized &&
              _controller != null &&
              _controller!.value.isPlaying) {
            _controller!.pause();
            setState(() => _isPlaying = false);
          }
        }
      },
      child: Container(
        width: screenWidth,
        height: screenHeight,
        color: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: _isLoading
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(
                              valueColor: AlwaysStoppedAnimation<Color>(
                                  Color(0xFF00D4FF))),
                          SizedBox(height: 10),
                          Text('Cargando video...',
                              style: TextStyle(color: Colors.white70)),
                        ],
                      ),
                    )
                  : _hasError
                      ? const Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.broken_image,
                                  size: 60, color: Colors.grey),
                              SizedBox(height: 10),
                              Text('Video no disponible',
                                  style: TextStyle(color: Colors.grey)),
                            ],
                          ),
                        )
                      : _isInitialized && _controller != null
                          ? FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: _controller!.value.size.width,
                                height: _controller!.value.size.height,
                                child: VideoPlayer(_controller!),
                              ),
                            )
                          : Container(),
            ),
            Positioned.fill(
              child: GestureDetector(
                onTap: _togglePlayPause,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.6)
                      ],
                      stops: const [0.7, 1.0],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text('@${widget.creator}',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 16)),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Column(
                              children: [
                                IconButton(
                                  icon: Icon(
                                    _isLiked
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    color: _isLiked ? Colors.red : Colors.white,
                                    size: 40,
                                  ),
                                  onPressed: _toggleLike,
                                ),
                                Text('$_likes',
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 16)),
                                const SizedBox(height: 16),
                                IconButton(
                                  icon: const Icon(Icons.share_outlined,
                                      color: Colors.white, size: 40),
                                  onPressed: _shareVideo,
                                ),
                                const Text('Compartir',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 12)),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (!_isPlaying && _isInitialized && !_hasError)
              Positioned.fill(
                child: Center(
                  child: IconButton(
                    icon: const Icon(Icons.play_circle_outline,
                        color: Colors.white, size: 80),
                    onPressed: _togglePlayPause,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
