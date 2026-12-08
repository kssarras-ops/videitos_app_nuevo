// lib/services/pocketbase_service.dart
// Versión Definitiva - Con colección `videitos` (nombre real)
// Wrapper unificado que delega en ApiService y con logs forenses.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';

import '../models/video.dart';
import 'api_service.dart';

// ═══════════════════════════════════════════════════════════════════════════
// EXCEPCIÓN
// ═══════════════════════════════════════════════════════════════════════════

class PocketBaseException implements Exception {
  final int? statusCode;
  final String message;
  final Map<String, dynamic>? details;

  PocketBaseException(this.message, {this.statusCode, this.details});

  @override
  String toString() => message;
}

// ═══════════════════════════════════════════════════════════════════════════
// SERVICIO
// ═══════════════════════════════════════════════════════════════════════════

class PocketBaseService {
  static final PocketBaseService _instance = PocketBaseService._internal();
  factory PocketBaseService() => _instance;
  PocketBaseService._internal();

  // ─── CONSTANTES ──────────────────────────────────────────────────
  static const String _collection = 'videitos';
  static const String _fieldTitle = 'titulo';
  static const String _fieldUser = 'creador';
  static const String _fieldFile = 'archivo_video';
  static const String _fieldThumbnail = 'thumbnail';
  static const String _fieldSize = 'size';

  // ─── GETTERS ─────────────────────────────────────────────────────
  PocketBase get pb => ApiService.instance.pb;
  RecordModel? get currentUser => ApiService.instance.currentUser;
  String? get currentUserId => ApiService.instance.currentUser?.id;
  bool get isAuthenticated => ApiService.instance.isLoggedIn;

  // ─── LOGS FORENSES ───────────────────────────────────────────────
  void _log(String tag, String message) {
    if (kDebugMode) debugPrint('🩺 [PocketBaseService][$tag] $message');
  }

  void _logSuccess(String tag, String message) {
    if (kDebugMode) debugPrint('✅ [PocketBaseService][$tag] $message');
  }

  void _logWarning(String tag, String message) {
    if (kDebugMode) debugPrint('⚠️  [PocketBaseService][$tag] $message');
  }

  void _logError(String tag, String message, [Object? error, StackTrace? st]) {
    if (kDebugMode) {
      debugPrint('❌ [PocketBaseService][$tag] $message');
      if (error != null) debugPrint('   → error: $error');
      if (st != null) debugPrint('   → stack: $st');
    }
  }

  // ─── PARSEO DE ERRORES ──────────────────────────────────────────
  PocketBaseException _handleClientError(
      ClientException e, String contextMessage) {
    int statusCode = e.statusCode;
    String finalMessage = contextMessage;
    Map<String, dynamic>? details;

    try {
      // [LOG FORENSE] e.response en PB 0.24+ ya es Map<String, dynamic>.
      // Eliminamos el 'is Map' y el 'as' cast innecesarios.
      final resMap = e.response;
      if (resMap.isNotEmpty) {
        statusCode = resMap['status'] ?? resMap['code'] ?? statusCode;
        finalMessage = resMap['message'] ?? finalMessage;
        if (resMap['data'] is Map) {
          details = Map<String, dynamic>.from(resMap['data']);
        }
      }
    } catch (parseError) {
      _logError('_handleClientError',
          'Fallo al decodificar la respuesta de error.', parseError);
    }

    if (details != null && details.isNotEmpty) {
      final buffer = StringBuffer('$finalMessage: ');
      details.forEach((key, value) {
        if (value is Map && value.containsKey('message')) {
          buffer.write('\n• $key: ${value['message']}');
        } else {
          buffer.write('\n• $key: $value');
        }
      });
      return PocketBaseException(buffer.toString(),
          statusCode: statusCode, details: details);
    }

    return PocketBaseException('$finalMessage ($statusCode)',
        statusCode: statusCode, details: details);
  }

  // ─── AUTENTICACIÓN ──────────────────────────────────────────────
  Future<RecordModel> login(String email, String password) async {
    _log('login', 'Intentando login: $email');
    try {
      final result = await pb
          .collection('users')
          .authWithPassword(email, password)
          .timeout(
            const Duration(seconds: 8),
            onTimeout: () => throw TimeoutException(
                'Tiempo de espera agotado al conectar al servidor.'),
          );

      // [LOG FORENSE] Eliminada la comprobación nula porque authWithPassword
      // garantiza un RecordModel no nulo en esta versión de PB.
      _logSuccess('login', 'Login OK. Usuario: ${result.record.id}');
      return result.record;
    } on ClientException catch (e) {
      throw _handleClientError(e, 'Login fallido');
    } on TimeoutException catch (e) {
      throw PocketBaseException(e.message ?? 'Timeout en login.');
    } catch (e, st) {
      _logError('login', 'Error inesperado.', e, st);
      throw PocketBaseException('Error inesperado al iniciar sesión: $e');
    }
  }

  Future<RecordModel> register(String email, String password) async {
    _log('register', 'Registrando: $email');
    try {
      final body = <String, dynamic>{
        'email': email,
        'password': password,
        'passwordConfirm': password,
        'emailVisibility': true,
      };

      final record = await pb.collection('users').create(body: body).timeout(
            const Duration(seconds: 8),
            onTimeout: () =>
                throw TimeoutException('Timeout al crear la cuenta.'),
          );

      _logSuccess('register', 'Usuario creado: ${record.id}');

      try {
        await login(email, password);
      } catch (loginError) {
        _logError(
            'register', 'Falló el login automático tras registro.', loginError);
        throw PocketBaseException(
            'Cuenta creada con éxito, pero debes iniciar sesión manualmente.');
      }

      return record;
    } on ClientException catch (e) {
      throw _handleClientError(e, 'Registro fallido');
    } on TimeoutException catch (e) {
      throw PocketBaseException(e.message ?? 'Timeout en registro.');
    } catch (e, st) {
      if (e is PocketBaseException) rethrow;
      _logError('register', 'Error inesperado.', e, st);
      throw PocketBaseException('Error inesperado al registrarse: $e');
    }
  }

  void logout() {
    _log('logout', 'Cerrando sesión.');
    try {
      ApiService.instance.logout();
    } catch (e) {
      _logError('logout', 'Error al cerrar sesión.', e);
    }
  }

  Future<void> refreshAuth() async {
    if (!isAuthenticated) return;
    _log('refreshAuth', 'Refrescando token...');
    try {
      await pb
          .collection('users')
          .authRefresh()
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      _logError('refreshAuth', 'Fallo al refrescar. Cerrando sesión.', e);
      logout();
    }
  }

  Future<void> ensureAuthenticated() async {
    if (!isAuthenticated) {
      throw PocketBaseException('Usuario no autenticado.');
    }
    try {
      await pb
          .collection('users')
          .authRefresh()
          .timeout(const Duration(seconds: 5));
    } catch (e, st) {
      _logError('ensureAuthenticated', 'Sesión inválida.', e, st);
      throw PocketBaseException(
          'Sesión expirada. Por favor, inicia sesión de nuevo.');
    }
  }

  // ─── VIDEOS: LECTURA ────────────────────────────────────────────
  Future<List<Video>> getVideosSafe() async {
    try {
      return await getVideosFromPocketBase();
    } catch (e) {
      _logError('getVideosSafe', 'Devolviendo lista vacía por error.', e);
      return [];
    }
  }

  Future<List<Video>> getVideosFromPocketBase() async {
    _log('getVideos', 'Cargando catálogo desde $_collection...');
    try {
      final result = await pb
          .collection(_collection)
          .getList(
            sort: '-created',
            expand: _fieldUser,
          )
          .timeout(const Duration(seconds: 10));

      _log('getVideos', 'Recibidos ${result.items.length} videos.');

      final List<Future<Video>> videoFutures = result.items.map((record) async {
        final video = _recordToVideo(record);
        final stats = await getVideoStats(video.id);

        video.likesCount = stats['likesCount'] ?? 0;
        video.isLiked = stats['isLiked'] ?? false;
        video.commentsCount = stats['commentsCount'] ?? 0;

        return video;
      }).toList();

      return await Future.wait(videoFutures);
    } on ClientException catch (e) {
      throw _handleClientError(e, 'Error al cargar videos');
    } catch (e, st) {
      _logError('getVideos', 'Error inesperado.', e, st);
      throw PocketBaseException('Error al cargar videos: $e');
    }
  }

  Video _recordToVideo(RecordModel record) {
    final String videoFile = record.getStringValue(_fieldFile);
    // [LOG FORENSE] Cambiado pb.files.getUrl (obsoleto) por pb.files.getURL
    final String videoUrl = videoFile.isNotEmpty
        ? pb.files.getURL(record, videoFile).toString()
        : '';

    final String thumbnailFile = record.getStringValue(_fieldThumbnail);
    final String? thumbnailUrl = thumbnailFile.isNotEmpty
        ? pb.files.getURL(record, thumbnailFile).toString()
        : null;

    // [LOG FORENSE] Cambiado record.created (obsoleto) por record.getStringValue('created')
    final String createdStr = record.getStringValue('created');
    final DateTime createdAt = DateTime.tryParse(createdStr) ?? DateTime.now();

    return Video(
      id: record.id,
      name: record.getStringValue(_fieldTitle).isNotEmpty
          ? record.getStringValue(_fieldTitle)
          : 'Sin título',
      url: videoUrl,
      size: record.getIntValue(_fieldSize, 0),
      createdAt: createdAt,
      thumbnailUrl: thumbnailUrl,
    );
  }

  // ─── VIDEOS: ESCRITURA ──────────────────────────────────────────
  Future<RecordModel> uploadVideo(String title, String videoPath) async {
    _log('uploadVideo', 'Subiendo video: $title');
    final String? userId = currentUserId;
    if (userId == null) {
      throw PocketBaseException('Usuario no autenticado.');
    }

    const int maxRetries = 2;

    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        _log('uploadVideo', 'Intento ${attempt + 1}/${maxRetries + 1}');

        final record = await pb.collection(_collection).create(
          body: {
            _fieldTitle: title,
            _fieldUser: userId,
          },
          files: [
            await http.MultipartFile.fromPath(_fieldFile, videoPath),
          ],
        ).timeout(const Duration(minutes: 5));

        _logSuccess('uploadVideo', 'Subida OK: ${record.id}');
        return record;
      } on ClientException catch (e) {
        if (e.statusCode >= 500 && attempt < maxRetries) {
          _logWarning('uploadVideo',
              'Servidor inestable (${e.statusCode}). Reintentando en ${1 * (attempt + 1)}s...');
          await Future.delayed(Duration(seconds: 1 * (attempt + 1)));
          continue;
        }
        throw _handleClientError(e, 'Error en la subida del video');
      } on SocketException catch (e) {
        if (attempt < maxRetries) {
          _logWarning('uploadVideo',
              'Error de red. Reintentando en ${1 * (attempt + 1)}s...');
          await Future.delayed(Duration(seconds: 1 * (attempt + 1)));
          continue;
        }
        throw PocketBaseException('Error de conexión: $e');
      } catch (e, st) {
        if (attempt < maxRetries) {
          _logWarning('uploadVideo', 'Error inesperado. Reintentando...');
          continue;
        }
        _logError('uploadVideo', 'Fallo crítico tras reintentos.', e, st);
        throw PocketBaseException('Fallo inesperado en subida: $e');
      }
    }
    throw PocketBaseException('Subida abortada tras agotar reintentos.');
  }

  Future<void> deleteVideo(String videoId) async {
    _log('deleteVideo', 'Eliminando: $videoId');
    try {
      await pb
          .collection(_collection)
          .delete(videoId)
          .timeout(const Duration(seconds: 8));
      _logSuccess('deleteVideo', 'Video eliminado.');
    } on ClientException catch (e) {
      throw _handleClientError(e, 'Error al eliminar video');
    }
  }

  // ─── MÉTRICAS ───────────────────────────────────────────────────
  Future<Map<String, dynamic>> getVideoStats(String videoId) async {
    final String? userId = currentUserId;

    try {
      final results = await Future.wait([
        pb
            .collection('likes')
            .getList(filter: 'video = "$videoId"', perPage: 0),
        userId != null
            ? pb.collection('likes').getList(
                filter: 'video = "$videoId" && user = "$userId"', perPage: 1)
            : Future.value(null),
        pb
            .collection('comments')
            .getList(filter: 'video = "$videoId"', perPage: 0),
      ]).timeout(const Duration(seconds: 8));

      final likesResult = results[0] as ResultList<RecordModel>;
      final userLikeResult = results[1] as ResultList<RecordModel>?;
      final commentsResult = results[2] as ResultList<RecordModel>;

      return {
        'likesCount': likesResult.totalItems,
        'isLiked': userLikeResult != null && userLikeResult.items.isNotEmpty,
        'commentsCount': commentsResult.totalItems,
      };
    } catch (e, st) {
      _logError(
          'getVideoStats', 'Error al obtener stats. Devolviendo 0s.', e, st);
      return {'likesCount': 0, 'isLiked': false, 'commentsCount': 0};
    }
  }

  Future<Map<String, dynamic>> toggleLike(String videoId) async {
    final String? userId = currentUserId;
    if (userId == null) {
      throw PocketBaseException('Usuario no autenticado.');
    }

    try {
      final existing = await pb
          .collection('likes')
          .getList(filter: 'video = "$videoId" && user = "$userId"', perPage: 1)
          .timeout(const Duration(seconds: 8));

      if (existing.items.isNotEmpty) {
        await pb
            .collection('likes')
            .delete(existing.items.first.id)
            .timeout(const Duration(seconds: 8));
        _log('toggleLike', 'Like eliminado para video: $videoId');
      } else {
        await pb.collection('likes').create(body: {
          'user': userId,
          'video': videoId,
        }).timeout(const Duration(seconds: 8));
        _log('toggleLike', 'Like agregado para video: $videoId');
      }

      final countResult = await pb
          .collection('likes')
          .getList(filter: 'video = "$videoId"', perPage: 0)
          .timeout(const Duration(seconds: 8));

      return {
        'liked': existing.items.isEmpty,
        'likesCount': countResult.totalItems,
      };
    } catch (e, st) {
      if (e is ClientException) {
        throw _handleClientError(e, 'Error al procesar el like');
      }
      _logError('toggleLike', 'Error inesperado.', e, st);
      throw PocketBaseException('Error al procesar el like: $e');
    }
  }

  // ─── COMENTARIOS ────────────────────────────────────────────────
  Future<List<RecordModel>> getComments(String videoId) async {
    try {
      final result = await pb
          .collection('comments')
          .getList(
            filter: 'video = "$videoId"',
            sort: '-created',
            expand: 'user',
          )
          .timeout(const Duration(seconds: 8));
      return result.items;
    } catch (e, st) {
      if (e is ClientException) {
        throw _handleClientError(e, 'Error al cargar comentarios');
      }
      _logError('getComments', 'Error inesperado.', e, st);
      throw PocketBaseException('Error al cargar comentarios: $e');
    }
  }

  Future<RecordModel> addComment(String videoId, String text) async {
    final String? userId = currentUserId;
    if (userId == null) {
      throw PocketBaseException('Usuario no autenticado.');
    }

    try {
      final record = await pb.collection('comments').create(body: {
        'user': userId,
        'video': videoId,
        'text': text,
      }).timeout(const Duration(seconds: 8));
      _logSuccess('addComment', 'Comentario agregado: ${record.id}');
      return record;
    } catch (e, st) {
      if (e is ClientException) {
        throw _handleClientError(e, 'Error al publicar comentario');
      }
      _logError('addComment', 'Error inesperado.', e, st);
      throw PocketBaseException('Error al publicar comentario: $e');
    }
  }
}
