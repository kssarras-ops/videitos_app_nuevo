// lib/screens/upload_screen.dart
// Versión Definitiva y Blindada — Videitos App (API v_video_compressor 2.2.3)
// Arquitectura robusta: Photo Picker nativo, limpieza de caché, manejo de tokens y seguridad asíncrona

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;
import 'package:v_video_compressor/v_video_compressor.dart';

import '../services/api_service.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// UPLOAD SCREEN — Videitos App (Conforme a Políticas de Google Play)
/// ═══════════════════════════════════════════════════════════════════════════
class UploadScreen extends StatefulWidget {
  const UploadScreen({super.key});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  // ─── [LOG][01] CONFIGURACIÓN GENERAL ────────────────────────────
  static const int _maxFileSize = 200 * 1024 * 1024; // 200 MB
  static const String _collection = 'videitos';
  static const String _fieldTitle = 'titulo';
  static const String _fieldUser = 'creador';
  static const String _fieldFile = 'archivo_video';

  // ─── [LOG][02] INSTANCIA DE COMPRESOR (API 2.x) ─────────────────
  final VVideoCompressor _compressor = VVideoCompressor();

  // ─── [LOG][03] ESTADO DE UI ─────────────────────────────────────
  File? _selectedVideo;
  bool _isUploading = false;
  bool _isCompressing = false;
  double _uploadProgress = 0.0;
  double _compressionProgress = 0.0;
  String _statusMessage = '';
  final TextEditingController _titleController = TextEditingController();
  http.Client? _httpClient;
  bool _isCancelled = false;

  // ─── [LOG][04] CICLO DE VIDA ────────────────────────────────────
  @override
  void initState() {
    super.initState();
    // [LOG] configureLogging es un método ESTÁTICO en v_video_compressor.
    try {
      if (kDebugMode) {
        VVideoCompressor.configureLogging(VVideoLogConfig.development());
        _log('initState', 'Logging del compresor activado (debug).');
      }
    } catch (_) {
      // Ignorar si la versión instalada no expone configureLogging.
    }
    _log('initState', 'UploadScreen inicializado correctamente.');
  }

  @override
  void dispose() {
    _log('dispose', 'Liberando recursos de UploadScreen...');
    _httpClient?.close();
    _titleController.dispose();
    _compressor.cleanup().catchError((_) {});
    super.dispose();
  }

  // ─── [LOG][05] LOGS ─────────────────────────────────────────────
  void _log(String tag, String message) {
    debugPrint('📤 [UploadScreen][$tag] $message');
  }

  void _logError(String tag, String message, [Object? error, StackTrace? st]) {
    debugPrint('❌ [UploadScreen][$tag] $message');
    if (error != null) debugPrint('    → error: $error');
    if (st != null) debugPrint('    → stack: $st');
  }

  // ─── [LOG][06] SELECCIÓN DE VIDEO (PHOTO PICKER) ────────────────
  Future<void> _pickVideo() async {
    if (_isUploading || _isCompressing) return;

    _log('_pickVideo',
        'Abriendo el selector nativo del sistema (Photo Picker)...');

    try {
      final picker = ImagePicker();
      final result = await picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 10),
      );

      if (!mounted) return;

      if (result == null) {
        _log('_pickVideo', 'El usuario canceló la selección de video.');
        return;
      }

      final file = File(result.path);
      if (!await file.exists()) {
        _logError(
            '_pickVideo', 'El archivo seleccionado no existe: ${result.path}');
        setState(() =>
            _statusMessage = 'Error: El archivo seleccionado no es válido.');
        return;
      }

      final fileSize = await file.length();
      _log('_pickVideo',
          'Video seleccionado: ${path.basename(file.path)} (${(fileSize / 1024 / 1024).toStringAsFixed(1)} MB)');

      if (fileSize > _maxFileSize) {
        setState(() => _statusMessage =
            'Video demasiado grande (Máx. 200 MB permitidos).');
        return;
      }

      setState(() {
        _isCompressing = true;
        _compressionProgress = 0.0;
        _statusMessage = 'Preparando y comprimiendo video...';
        _selectedVideo = file;
      });

      await _compressVideo(file, fileSize);
    } catch (e, st) {
      _logError('_pickVideo', 'Excepción crítica al abrir el selector.', e, st);
      if (mounted) {
        setState(() {
          _isCompressing = false;
          _selectedVideo = null;
          _statusMessage = 'Error al abrir la galería: $e';
        });
      }
    }
  }

  // ─── [LOG][07] COMPRESIÓN CON v_video_compressor 2.2.3 ──────────
  Future<void> _compressVideo(File file, int fileSize) async {
    try {
      _log('_compressVideo', 'Iniciando compresión (config: medium)...');

      // [LOG] Firma: compressVideo(String videoPath, VVideoCompressionConfig config, {void Function(double)? onProgress})
      final result = await _compressor.compressVideo(
        file.path,
        VVideoCompressionConfig.medium(),
        onProgress: (progress) {
          if (mounted) {
            setState(() {
              _compressionProgress = progress;
              _statusMessage =
                  'Comprimiendo... ${(progress * 100).toStringAsFixed(0)}%';
            });
          }
        },
      );

      if (!mounted) return;

      // [LOG] La propiedad correcta es compressedFilePath, no outputPath.
      final outputPath = result?.compressedFilePath;
      if (outputPath == null || outputPath.isEmpty) {
        throw Exception('El motor de compresión devolvió un resultado nulo.');
      }

      final compressedFile = File(outputPath);
      final compressedSize = await compressedFile.length();

      _log('_compressVideo',
          '✅ Compresión finalizada. ${(fileSize / 1024 / 1024).toStringAsFixed(1)} MB → ${(compressedSize / 1024 / 1024).toStringAsFixed(1)} MB');

      setState(() {
        _isCompressing = false;
        _compressionProgress = 0.0;
        _selectedVideo = compressedFile;
        _statusMessage =
            'Listo: ${path.basename(compressedFile.path)} (${(compressedSize / 1024 / 1024).toStringAsFixed(1)} MB)';
      });
    } catch (e, st) {
      _logError('_compressVideo',
          'Compresión falló. Se procederá con el archivo original.', e, st);
      if (!mounted) return;

      setState(() {
        _isCompressing = false;
        _compressionProgress = 0.0;
        _selectedVideo = file;
        _statusMessage = 'Compresión omitida. Usando video original.';
      });
    }
  }

  // ─── [LOG][08] SUBIR VIDEO ──────────────────────────────────────
  Future<void> _uploadVideo() async {
    if (_selectedVideo == null) {
      setState(() => _statusMessage = 'Por favor selecciona un video primero.');
      return;
    }
    if (!ApiService.instance.isLoggedIn) {
      setState(() => _statusMessage = 'Sesión expirada. Debes iniciar sesión.');
      return;
    }

    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(
          () => _statusMessage = 'Debes ingresar un título para el video.');
      return;
    }

    setState(() {
      _isUploading = true;
      _uploadProgress = 0.0;
      _statusMessage = 'Iniciando subida al servidor...';
      _isCancelled = false;
    });

    final token = ApiService.instance.pb.authStore.token;
    final userId = ApiService.instance.currentUser?.id ?? '';
    if (token.isEmpty) {
      _logError('_uploadVideo', 'Token de autenticación vacío.');
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _statusMessage = 'Error de autenticación. Vuelve a iniciar sesión.';
      });
      return;
    }

    final file = _selectedVideo!;
    final fileSize = await file.length();
    _log('_uploadVideo',
        '📤 Transmitiendo: ${path.basename(file.path)} (${(fileSize / 1024 / 1024).toStringAsFixed(1)} MB)');

    _httpClient = http.Client();

    try {
      final uri = Uri.parse(
        '${ApiService.instance.baseUrl}/api/collections/$_collection/records',
      );

      final request = http.MultipartRequest('POST', uri);
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'application/json';

      request.fields[_fieldTitle] = title;
      request.fields[_fieldUser] = userId;

      final mimeType = lookupMimeType(file.path) ?? 'video/mp4';
      final stream = http.ByteStream(file.openRead());

      final multipartFile = http.MultipartFile(
        _fieldFile,
        stream,
        fileSize,
        filename: path.basename(file.path),
        contentType: http.MediaType.parse(mimeType),
      );
      request.files.add(multipartFile);

      _log('_uploadVideo', 'POST Endpoint: $uri');
      final streamedResponse = await _httpClient!.send(request);

      if (_isCancelled) return;

      final response = await http.Response.fromStream(streamedResponse);

      _log('_uploadVideo', '📥 HTTP ${response.statusCode}');
      _log('_uploadVideo', '📦 Body: ${response.body}');

      if (!mounted) return;

      if (response.statusCode == 200 || response.statusCode == 201) {
        await _compressor.cleanup().catchError((_) {});

        setState(() {
          _statusMessage = '✅ ¡Video subido con éxito!';
          _selectedVideo = null;
          _titleController.clear();
          _uploadProgress = 0.0;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Video subido y publicado correctamente'),
            backgroundColor: Colors.green,
          ),
        );
      } else if (response.statusCode == 401) {
        ApiService.instance.logout();
        throw Exception('Sesión expirada. Por favor inicia sesión nuevamente.');
      } else {
        throw Exception(
            'Error del servidor [${response.statusCode}]: ${response.body}');
      }
    } catch (e, st) {
      if (_isCancelled) {
        _log('_uploadVideo', 'Transmisión cancelada por el usuario.');
        return;
      }
      _logError('_uploadVideo', 'Error fatal durante la transmisión.', e, st);
      if (!mounted) return;

      setState(() => _statusMessage = 'Error en subida: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      _httpClient?.close();
      _httpClient = null;
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadProgress = 0.0;
        });
      }
    }
  }

  // ─── [LOG][09] CANCELAR SUBIDA ──────────────────────────────────
  void _cancelUpload() {
    _log('_cancelUpload', 'Cancelación de subida solicitada por el usuario.');
    _isCancelled = true;
    _httpClient?.close();
    if (mounted) {
      setState(() {
        _isUploading = false;
        _uploadProgress = 0.0;
        _statusMessage = 'Subida cancelada por el usuario.';
      });
    }
  }

  // ─── [LOG][10] UI ───────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Subir Video'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          if (_isUploading)
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: _cancelUpload,
              tooltip: 'Cancelar subida',
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.upload_file, size: 80, color: Colors.grey),
              const SizedBox(height: 20),

              TextField(
                controller: _titleController,
                enabled: !_isUploading && !_isCompressing,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Título del video',
                  border: OutlineInputBorder(),
                  hintText: 'Ej: Mi video destacado',
                ),
              ),
              const SizedBox(height: 20),

              if (_selectedVideo != null && !_isCompressing)
                Text(
                  'Archivo: ${path.basename(_selectedVideo!.path)}',
                  style: const TextStyle(fontSize: 16, color: Colors.blue),
                  textAlign: TextAlign.center,
                ),

              if (_statusMessage.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(
                    _statusMessage,
                    style: TextStyle(
                      color: _statusMessage.contains('✅') ||
                              _statusMessage.contains('Listo')
                          ? Colors.green
                          : _statusMessage.contains('Error') ||
                                  _statusMessage.contains('cancelada')
                              ? Colors.red
                              : Colors.orange,
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),

              // [LOG] Barra de progreso de compresión.
              if (_isCompressing && _compressionProgress > 0) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: _compressionProgress,
                  backgroundColor: Colors.grey[800],
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFF7B2FBE)),
                ),
              ],

              if (_isUploading) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: _uploadProgress > 0 && _uploadProgress < 1
                      ? _uploadProgress
                      : null,
                  backgroundColor: Colors.grey[800],
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFF00D4FF)),
                ),
                const SizedBox(height: 10),
                Text(
                  _uploadProgress >= 1
                      ? 'Finalizando...'
                      : 'Subiendo... ${(_uploadProgress * 100).toInt()}%',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],

              if (_isCompressing) ...[
                const SizedBox(height: 10),
                const CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00D4FF)),
                ),
                const SizedBox(height: 10),
                Text(
                  'Comprimiendo... ${(_compressionProgress * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                  textAlign: TextAlign.center,
                ),
              ],

              const SizedBox(height: 30),

              ElevatedButton.icon(
                onPressed: (_isUploading || _isCompressing) ? null : _pickVideo,
                icon: const Icon(Icons.video_library),
                label: const Text('Seleccionar Video'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7B2FBE),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              ElevatedButton.icon(
                onPressed:
                    (_isUploading || _isCompressing || _selectedVideo == null)
                        ? null
                        : _uploadVideo,
                icon: _isUploading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.cloud_upload),
                label: _isUploading
                    ? const Text('Subiendo...')
                    : const Text('Subir Video'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00D4FF),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),

              const SizedBox(height: 30),

              const Text(
                'Formatos: MP4, MOV, AVI\nMáx: 200 MB (se comprime automáticamente)',
                style: TextStyle(fontSize: 12, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
