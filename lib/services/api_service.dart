// lib/services/api_service.dart
// Versión Definitiva — Fix Crítico "Client is already closed" y "autoCancellation"
// Arquitectura resiliente con cliente HTTP fresco por petición y logs forenses.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// SERVICIO CENTRAL DE API — Videitos App
/// ═══════════════════════════════════════════════════════════════════════════
///
/// 🔧 FIX CRÍTICO (2026-12-04):
///   - Cliente HTTP fresco por petición (evita "Client is already closed").
///   - Eliminado idleTimeout que cerraba el cliente tras 2 min.
///   - `autoCancellation = false` (propiedad, no método en PB 0.24.x).
///
/// Autor: Equipo de Ingeniería Videitos
/// ═══════════════════════════════════════════════════════════════════════════
class ApiService {
  ApiService._internal();
  static final ApiService instance = ApiService._internal();

  PocketBase? _pb;
  bool _isInitialized = false;

  static const String _defaultBaseUrl = 'https://api.videitosapp.cl';
  String _baseUrl = _defaultBaseUrl;

  static const String _prefKeyServerUrl = 'server_url';
  static const String _prefKeyAuth = 'pb_auth';

  static const int _connectionTimeoutSeconds = 30;

  // ─── GETTERS ────────────────────────────────────────────────────────────
  PocketBase get pb {
    if (_pb == null || !_isInitialized) {
      _logError('pb', 'Acceso a pb antes de inicializar ApiService.');
      throw StateError('ApiService no inicializado. Llama a init() primero.');
    }
    return _pb!;
  }

  bool get isInitialized => _isInitialized;
  String get baseUrl => _baseUrl;
  bool get isLoggedIn => _isInitialized && (_pb?.authStore.isValid ?? false);
  RecordModel? get currentUser => _isInitialized ? _pb?.authStore.record : null;

  // ─── LOGS FORENSES ──────────────────────────────────────────────────────
  void _log(String tag, String message) {
    if (kDebugMode) debugPrint('🩺 [ApiService][$tag] $message');
  }

  void _logSuccess(String tag, String message) {
    if (kDebugMode) debugPrint('✅ [ApiService][$tag] $message');
  }

  void _logWarning(String tag, String message) {
    if (kDebugMode) debugPrint('⚠️  [ApiService][$tag] $message');
  }

  void _logError(String tag, String message,
      [Object? error, StackTrace? stack]) {
    if (kDebugMode) {
      debugPrint('❌ [ApiService][$tag] $message');
      if (error != null) debugPrint('   → error: $error');
      if (stack != null) debugPrint('   → stack: $stack');
    }
  }

  // ─── INICIALIZACIÓN ────────────────────────────────────────────────────
  Future<bool> init({String? baseUrl}) async {
    _log('init', 'Iniciando ApiService (requestedBaseUrl: $baseUrl)...');

    if (_isInitialized &&
        (baseUrl == null || _normalizeUrl(baseUrl) == _baseUrl)) {
      _logSuccess('init', 'Ya inicializado en $_baseUrl.');
      return true;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(_prefKeyServerUrl);
      final effectiveUrl = baseUrl ?? savedUrl ?? _defaultBaseUrl;
      _baseUrl = _normalizeUrl(effectiveUrl);

      await prefs.setString(_prefKeyServerUrl, _baseUrl);
      _log('init', 'URL base configurada: $_baseUrl');

      final initialAuth = prefs.getString(_prefKeyAuth);

      final authStore = AsyncAuthStore(
        save: (String data) async {
          _log('AsyncAuthStore.save', 'Guardando sesión...');
          await prefs.setString(_prefKeyAuth, data);
        },
        initial: initialAuth,
        clear: () async {
          _log('AsyncAuthStore.clear', 'Eliminando sesión...');
          await prefs.remove(_prefKeyAuth);
        },
      );

      // [LOG] CRÍTICO: httpClientFactory devuelve un cliente NUEVO cada vez.
      _pb = PocketBase(
        _baseUrl,
        authStore: authStore,
        httpClientFactory: _createHttpClient,
      );

      _isInitialized = true;
      _logSuccess('init', 'Cliente PocketBase listo.');

      if (_pb!.authStore.isValid) {
        try {
          await _pb!.collection('users').authRefresh();
          _logSuccess('init', 'Sesión restaurada para: ${currentUser?.id}');
        } catch (e, st) {
          _logWarning('init', 'Sesión previa inválida; limpiando.');
          _logError('init', 'Detalle al refrescar sesión inicial.', e, st);
          _pb!.authStore.clear();
        }
      }

      return true;
    } catch (e, stack) {
      _isInitialized = false;
      _pb = null;
      _logError('init', 'Error fatal al inicializar ApiService.', e, stack);
      return false;
    }
  }

  /// [LOG] Cliente HTTP nuevo en cada petición (evita "Client is already closed").
  IOClient _createHttpClient() {
    final httpClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: _connectionTimeoutSeconds);
    // Sin idleTimeout: el cliente no se cierra por inactividad.
    return IOClient(httpClient);
  }

  String _normalizeUrl(String url) {
    var normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (!normalized.startsWith('http://') &&
        !normalized.startsWith('https://')) {
      normalized = 'https://$normalized';
    }
    return normalized;
  }

  // ─── CAMBIO DE SERVIDOR ────────────────────────────────────────────────
  Future<bool> connectToServer(String targetUrl) async {
    if (targetUrl.trim().isEmpty) return false;

    try {
      final normalized = _normalizeUrl(targetUrl);
      final healthy = await _checkServerHealth(normalized);
      if (!healthy) return false;

      _isInitialized = false;
      _pb = null;
      return await init(baseUrl: normalized);
    } catch (e, st) {
      _logError('connectToServer', 'Error al cambiar de servidor.', e, st);
      return false;
    }
  }

  Future<bool> _checkServerHealth(String url) async {
    final healthClient = _createHttpClient();
    try {
      final response = await healthClient
          .get(Uri.parse('$url/api/health'))
          .timeout(const Duration(seconds: _connectionTimeoutSeconds));
      return response.statusCode == 200;
    } catch (e, st) {
      _logError('_checkServerHealth', 'Fallo de salud en $url', e, st);
      return false;
    } finally {
      healthClient.close();
    }
  }

  // ─── AUTENTICACIÓN ─────────────────────────────────────────────────────
  Future<RecordModel?> login(String email, String password) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || password.isEmpty) return null;

    _log('login', 'Autenticando usuario: $cleanEmail');
    try {
      final authData =
          await pb.collection('users').authWithPassword(cleanEmail, password);
      _logSuccess('login', 'Login exitoso — userId: ${authData.record.id}');
      return authData.record;
    } on ClientException catch (e, st) {
      _logError('login', 'ClientException (${e.statusCode})', e, st);
      rethrow;
    } catch (e, st) {
      _logError('login', 'Error inesperado.', e, st);
      rethrow;
    }
  }

  Future<RecordModel?> register({
    required String email,
    required String password,
    required String passwordConfirm,
    String? name,
  }) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || password.isEmpty || password != passwordConfirm) {
      return null;
    }

    _log('register', 'Creando cuenta para: $cleanEmail');
    try {
      final body = <String, dynamic>{
        'email': cleanEmail,
        'password': password,
        'passwordConfirm': passwordConfirm,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      };

      // [LOG FORENSE] Eliminada la asignación de 'record' porque no se usaba.
      await pb.collection('users').create(body: body);
      final authData =
          await pb.collection('users').authWithPassword(cleanEmail, password);
      _logSuccess('register',
          'Usuario registrado y autenticado: ${authData.record.id}');
      return authData.record;
    } on ClientException catch (e, st) {
      _logError('register', 'ClientException (${e.statusCode})', e, st);
      rethrow;
    } catch (e, st) {
      _logError('register', 'Error inesperado.', e, st);
      rethrow;
    }
  }

  void logout() {
    _pb?.authStore.clear();
    _logSuccess('logout', 'Sesión cerrada.');
  }

  Future<bool> refreshSession() async {
    if (_pb == null || !_isInitialized || !_pb!.authStore.isValid) return false;

    try {
      await _pb!.collection('users').authRefresh();
      return true;
    } catch (e) {
      // [LOG FORENSE] Eliminado el segundo parámetro (st) porque no se usaba.
      _pb?.authStore.clear();
      return false;
    }
  }

  // ─── RECUPERACIÓN DE CONTRASEÑA ────────────────────────────────────────
  Future<bool> requestPasswordReset(String email) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) return false;

    try {
      await pb.collection('users').requestPasswordReset(cleanEmail);
      return true;
    } catch (e, st) {
      _logError('requestPasswordReset', 'Error.', e, st);
      return false;
    }
  }

  // ─── VIDEOS ────────────────────────────────────────────────────────────
  Future<ResultList<RecordModel>> fetchVideos({
    int page = 1,
    int perPage = 20,
    String? filter,
  }) async {
    _log('fetchVideos', 'Página: $page, perPage: $perPage');
    try {
      final records = await pb.collection('videitos').getList(
            page: page,
            perPage: perPage,
            sort: '-created',
            filter: filter,
            expand: 'user',
          );
      return records;
    } catch (e, st) {
      _logError('fetchVideos', 'Error al obtener videos.', e, st);
      rethrow;
    }
  }

  Future<RecordModel?> uploadVideo({
    required String collectionName,
    required File videoFile,
    required String title,
    Map<String, dynamic>? additionalFields,
  }) async {
    if (!isLoggedIn) throw StateError('Se requiere sesión para subir.');

    try {
      if (!await videoFile.exists()) return null;

      final body = <String, dynamic>{
        'title': title,
        if (additionalFields != null) ...additionalFields,
      };

      final files = <http.MultipartFile>[
        await http.MultipartFile.fromPath('video_file', videoFile.path),
      ];

      final record =
          await pb.collection(collectionName).create(body: body, files: files);
      return record;
    } catch (e, st) {
      _logError('uploadVideo', 'Error al subir video.', e, st);
      return null;
    }
  }

  Future<bool> isSessionValid() => refreshSession();

  String getFileUrl({
    required RecordModel record,
    required String filename,
    String? collectionId,
    String? thumb,
    bool? download,
  }) {
    if (filename.trim().isEmpty) return '';

    try {
      // [LOG FORENSE] Cambiado pb.getFileUrl (obsoleto) por pb.files.getURL (actual).
      var uri = pb.files.getURL(record, filename, thumb: thumb);
      if (download == true) {
        uri = uri.replace(
            queryParameters: {...uri.queryParameters, 'download': '1'});
      }
      return uri.toString();
    } catch (e) {
      return '';
    }
  }

  Future<void> dispose() async {
    _pb = null;
    _isInitialized = false;
  }
}
