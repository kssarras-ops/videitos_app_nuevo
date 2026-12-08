// lib/screens/user_videos_screen.dart
// Versión Definitiva — Gestión Inteligente de Memoria (Fix OOM) y Paginación
// Optimizada para Android 15 y con logs forenses detallados.

import 'dart:async';
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../services/pocketbase_service.dart';

class UserVideosScreen extends StatefulWidget {
  const UserVideosScreen({super.key});

  @override
  State<UserVideosScreen> createState() => _UserVideosScreenState();
}

class _UserVideosScreenState extends State<UserVideosScreen> {
  final PocketBaseService _pb = PocketBaseService();
  List<dynamic> _records = [];
  bool _loading = true;
  bool _loadingMore = false;
  int _currentPage = 1;
  final ScrollController _scrollController = ScrollController();

  // [LOG] Debounce para evitar múltiples peticiones en scroll rápido
  Timer? _scrollDebounce;

  @override
  void initState() {
    super.initState();
    _log('initState', 'Inicializando UserVideosScreen...');
    _scrollController.addListener(_scrollListener);
    _loadUserVideos(isRefresh: true);
  }

  @override
  void dispose() {
    _scrollDebounce?.cancel();
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollListener() {
    if (_scrollDebounce?.isActive ?? false) _scrollDebounce!.cancel();
    _scrollDebounce = Timer(const Duration(milliseconds: 300), () {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 500) {
        if (!_loadingMore && !_loading) {
          _log('scrollListener', 'Cerca del final. Cargando más videos...');
          _loadUserVideos();
        }
      }
    });
  }

  // ─── [LOG] LOGS FORENSES ────────────────────────────────────────
  void _log(String tag, String message) =>
      debugPrint('🩺 [UserVideosScreen][$tag] $message');
  void _logError(String tag, String message, [Object? error]) {
    debugPrint('❌ [UserVideosScreen][$tag] $message');
    if (error != null) debugPrint('   → error: $error');
  }

  // ─── CARGA DE VIDEOS (PAGINACIÓN) ──────────────────────────────
  Future<void> _loadUserVideos({bool isRefresh = false}) async {
    final userId = _pb.currentUserId;
    if (userId == null) {
      _logError('_loadUserVideos', 'Usuario no autenticado.');
      if (mounted) setState(() => _loading = false);
      return;
    }

    if (isRefresh) {
      _currentPage = 1;
      setState(() {
        _loading = true;
      });
    } else {
      setState(() => _loadingMore = true);
    }

    try {
      _log('_loadUserVideos',
          'Consultando PocketBase - Página $_currentPage...');
      final result = await _pb.pb.collection('videitos').getList(
            page: _currentPage,
            perPage: 10, // Carga de 10 en 10 para no saturar la memoria
            filter: 'creador = "$userId"',
            sort: '-created',
          );

      if (mounted) {
        setState(() {
          if (isRefresh) {
            _records = result.items;
          } else {
            _records.addAll(result.items);
          }
          _currentPage++;
          _loading = false;
          _loadingMore = false;
        });
      }
      _log('_loadUserVideos',
          '✅ Cargados ${result.items.length} videos. Total en memoria: ${_records.length}');
    } catch (e) {
      // [LOG FORENSE] Eliminado 'stack' porque no se usaba y generaba warning.
      _logError('_loadUserVideos', 'Error al cargar videos.', e);
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al cargar tus videos: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('Mis Videos'),
        backgroundColor: Colors.black,
        foregroundColor: const Color(0xFF00D4FF),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00D4FF)),
              ),
            )
          : _records.isEmpty
              ? const Center(
                  child: Text(
                    'Aún no has subido ningún video',
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  itemCount: _records.length + (_loadingMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _records.length) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16.0),
                          child: CircularProgressIndicator(
                              color: Color(0xFF00D4FF)),
                        ),
                      );
                    }
                    final record = _records[index];
                    return _VideoCard(
                      record: record,
                      pb: _pb,
                      formatDate: _formatDate,
                      log: _log,
                      logError: _logError,
                    );
                  },
                ),
    );
  }

  String _formatDate(String dateStr) {
    try {
      final date = DateTime.parse(dateStr);
      return '${date.day}/${date.month}/${date.year}';
    } catch (_) {
      return dateStr;
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// VIDEO CARD — CONTROL INTELIGENTE DE MEMORIA (FIX OOM)
// ═══════════════════════════════════════════════════════════════════════════
class _VideoCard extends StatefulWidget {
  final dynamic record;
  final PocketBaseService pb;
  final String Function(String) formatDate;
  final void Function(String, String) log;
  final void Function(String, String, [Object?]) logError;

  const _VideoCard({
    required this.record,
    required this.pb,
    required this.formatDate,
    required this.log,
    required this.logError,
  });

  @override
  State<_VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<_VideoCard> {
  VideoPlayerController? _controller;
  ChewieController? _chewieController;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _isPlayerDisposed = false;

  @override
  void initState() {
    super.initState();
    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    _isPlayerDisposed = false;
    try {
      final videoFile = widget.record.data['archivo_video'];
      if (videoFile == null) {
        widget.logError('_initializePlayer', 'Registro sin archivo de video.');
        if (mounted) {
          setState(() {
            _isInitialized = true;
            _hasError = true;
          });
        }
        return;
      }

      final videoUrl =
          widget.pb.pb.files.getUrl(widget.record, videoFile).toString();
      widget.log('_initializePlayer', 'Inicializando video: $videoUrl');

      _controller = VideoPlayerController.networkUrl(Uri.parse(videoUrl));
      await _controller!.initialize();
      await _controller!.setLooping(true);
      await _controller!.setVolume(0.0); // Silenciado por defecto

      _chewieController = ChewieController(
        videoPlayerController: _controller!,
        autoPlay: false, // Controlado por VisibilityDetector
        looping: true,
        showControls: true,
        materialProgressColors: ChewieProgressColors(
          playedColor: const Color(0xFF00D4FF),
          handleColor: const Color(0xFF00D4FF),
          backgroundColor: Colors.grey,
          bufferedColor: Colors.white54,
        ),
        errorBuilder: (context, errorMessage) {
          widget.logError(
              '_initializePlayer', 'Error en Chewie: $errorMessage');
          return const Center(
              child: Text('Error al reproducir',
                  style: TextStyle(color: Colors.white)));
        },
      );

      if (mounted) setState(() => _isInitialized = true);
    } catch (e) {
      widget.logError(
          '_initializePlayer', 'Excepción al inicializar video.', e);
      if (mounted) {
        setState(() {
          _isInitialized = true;
          _hasError = true;
        });
      }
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
      widget.log('_onVisibilityChanged',
          'Video fuera de pantalla. Liberando memoria RAM.');
      _controller?.pause();

      // DESTRUIR CONTROLADOR PARA LIBERAR RAM
      _chewieController?.dispose();
      _controller?.dispose();
      _chewieController = null;
      _controller = null;
      _isPlayerDisposed = true;
    } else if (info.visibleFraction > 0.5 && _isPlayerDisposed) {
      widget.log('_onVisibilityChanged',
          'Video visible nuevamente. Re-inicializando...');
      _initializePlayer();
    } else if (info.visibleFraction > 0.8) {
      _controller?.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.record.data['titulo'] ?? 'Sin título';
    final date = widget.formatDate(widget.record.created ?? '');

    return VisibilityDetector(
      key: Key(widget.record.id),
      onVisibilityChanged: _onVisibilityChanged,
      child: Card(
        color: const Color(0xFF1E1E1E),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: _buildPlayerContent(),
              ),
            ),
            ListTile(
              title: Text(
                title,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'Subido el $date',
                style: const TextStyle(color: Colors.grey),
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
        child:
            Icon(Icons.videocam_off_rounded, size: 50, color: Colors.redAccent),
      );
    }
    if (_isPlayerDisposed) {
      return const Center(
        child: Text('Video pausado para ahorrar memoria',
            style: TextStyle(color: Colors.white54)),
      );
    }
    if (_isInitialized && _chewieController != null) {
      return Chewie(controller: _chewieController!);
    }
    return const Center(
      child: CircularProgressIndicator(color: Color(0xFF00D4FF)),
    );
  }
}
