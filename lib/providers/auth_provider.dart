// lib/providers/auth_provider.dart
// Versión definitiva - Corregida, optimizada y con logs detallados
// Preparada para producción y extensible al futuro (OAuth Google/Apple)

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_custom_tabs/flutter_custom_tabs.dart';
import 'package:pocketbase/pocketbase.dart';

import '../services/api_service.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// AUTH PROVIDER — Videitos App
/// Centraliza estado de autenticación, sesión PocketBase, flujo OAuth2
/// (Google / extensible a Apple), recuperación de clave y trazabilidad de logs.
/// ═══════════════════════════════════════════════════════════════════════════
class AuthProvider with ChangeNotifier {
  bool _isLoading = false;
  String? _lastError;
  StreamSubscription<AuthStoreEvent>? _authSubscription;

  static const Color _brandToolbarColor = Color(0xFF1A1A2E);
  static const Color _safariControlTint = Color(0xFFFFFFFF);

  AuthProvider() {
    _log('constructor', 'Inicializando AuthProvider...');
    _initAuthListener();
  }

  bool get isLoading => _isLoading;
  bool get isAuthenticated => ApiService.instance.isLoggedIn;
  RecordModel? get currentUser => ApiService.instance.currentUser;
  String? get lastError => _lastError;
  bool get isServerConfigured => ApiService.instance.isInitialized;

  void _log(String tag, String message) {
    if (kDebugMode) debugPrint('🔐 [AuthProvider][$tag] $message');
  }

  void _logSuccess(String tag, String message) {
    if (kDebugMode) debugPrint('✅ [AuthProvider][$tag] $message');
  }

  void _logWarning(String tag, String message) {
    if (kDebugMode) debugPrint('⚠️  [AuthProvider][$tag] $message');
  }

  void _logError(String tag, String message, [Object? error, StackTrace? st]) {
    if (kDebugMode) {
      debugPrint('❌ [AuthProvider][$tag] $message');
      if (error != null) debugPrint('   → error: $error');
      if (st != null) debugPrint('   → stack: $st');
    }
  }

  void _initAuthListener() {
    _log('_initAuthListener', 'Verificando estado de ApiService...');
    try {
      if (!ApiService.instance.isInitialized) {
        _logWarning(
            '_initAuthListener', 'ApiService aún no está inicializado.');
        return;
      }

      _authSubscription?.cancel();
      _authSubscription =
          ApiService.instance.pb.authStore.onChange.listen((event) {
        final bool isAuth = event.token.isNotEmpty;
        _log(
          'authStore',
          'Evento AuthStore recibido — autenticado: $isAuth, tieneModelo: ${event.model != null}',
        );
        notifyListeners();
      });

      _logSuccess(
          '_initAuthListener', 'Listener de authStore suscrito correctamente.');
    } catch (e, st) {
      _logError('_initAuthListener',
          'Fallo al registrar listener de authStore.', e, st);
    }
  }

  void attachAuthListener() {
    if (_authSubscription != null) {
      _log('attachAuthListener',
          'Listener ya activo; no se duplica suscripción.');
      return;
    }
    _log('attachAuthListener',
        'Adjuntando listener de autenticación bajo demanda...');
    _initAuthListener();
  }

  Future<void> login(String email, String password) async {
    if (_isLoading) {
      _log(
          'login', 'Ignorado: ya hay una operación de autenticación en curso.');
      return;
    }

    _log('login', 'Iniciando sesión con email: $email');
    _beginOperation();

    try {
      await ApiService.instance.login(email, password);
      _logSuccess('login', 'Autenticación exitosa para: $email');
    } on ClientException catch (e) {
      const msg = 'Credenciales inválidas o servidor inaccesible.';
      _lastError = msg;
      _logError('login', '$msg (status=${e.statusCode})', e);
      rethrow;
    } catch (e, st) {
      const msg = 'Error inesperado durante el inicio de sesión.';
      _lastError = msg;
      _logError('login', msg, e, st);
      rethrow;
    } finally {
      _endOperation();
      _log('login', 'Finalizado ciclo de login.');
    }
  }

  Future<void> register(
    String email,
    String password, {
    String? username,
  }) async {
    if (_isLoading) {
      _log('register', 'Ignorado: ya hay una operación en curso.');
      return;
    }

    final effectiveUsername = (username == null || username.trim().isEmpty)
        ? email.split('@').first
        : username.trim();

    _log('register',
        'Iniciando registro — email: $email, username: $effectiveUsername');
    _beginOperation();

    try {
      await ApiService.instance.register(
        email: email,
        password: password,
        passwordConfirm: password,
        name: effectiveUsername,
      );
      _logSuccess('register', 'Cuenta creada y sesión iniciada para: $email');
    } on ClientException catch (e) {
      const msg = 'El correo ya está en uso o los datos son inválidos.';
      _lastError = msg;
      _logError('register', '$msg (status=${e.statusCode})', e);
      rethrow;
    } catch (e, st) {
      const msg = 'Error inesperado durante el registro.';
      _lastError = msg;
      _logError('register', msg, e, st);
      rethrow;
    } finally {
      _endOperation();
      _log('register', 'Finalizado ciclo de registro.');
    }
  }

  void logout() {
    _log('logout', 'Solicitando cierre de sesión...');
    try {
      ApiService.instance.logout();
      _lastError = null;
      _logSuccess('logout', 'Sesión cerrada y estado de error limpiado.');
      notifyListeners();
    } catch (e, st) {
      _logError('logout', 'Error al cerrar sesión.', e, st);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // OAUTH2: FLUJO COMPARTIDO (GOOGLE / EXTENSIBLE A APPLE)
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _launchOAuthTab(String providerName, Uri authUri) async {
    _log('_launchOAuthTab',
        '[$providerName] Preparando pestaña segura para URI: $authUri');

    if (!authUri.hasScheme) {
      _logError('_launchOAuthTab',
          '[$providerName] URI OAuth sin esquema válido: $authUri');
      throw FormatException('URI OAuth inválida para $providerName: $authUri');
    }

    await launchUrl(
      authUri,
      customTabsOptions: CustomTabsOptions(
        colorSchemes: CustomTabsColorSchemes.defaults(
          toolbarColor: _brandToolbarColor,
        ),
        shareState: CustomTabsShareState.on,
        urlBarHidingEnabled: true,
        showTitle: true,
      ),
      safariVCOptions: const SafariViewControllerOptions(
        preferredBarTintColor: _brandToolbarColor,
        preferredControlTintColor: _safariControlTint,
        barCollapsingEnabled: true,
      ),
    );

    _logSuccess('_launchOAuthTab',
        '[$providerName] Pestaña segura lanzada correctamente.');
  }

  Future<void> _authenticateWithProvider(String providerName) async {
    if (_isLoading) {
      _log('_authenticateWithProvider',
          '[$providerName] Ignorado: operación en curso.');
      return;
    }

    _log('_authenticateWithProvider',
        'Iniciando flujo OAuth2 con proveedor: $providerName');
    _beginOperation();

    try {
      if (!ApiService.instance.isInitialized) {
        throw StateError('ApiService no está inicializado para OAuth2.');
      }

      await ApiService.instance.pb.collection('users').authWithOAuth2(
        providerName,
        (url) async {
          _log('_authenticateWithProvider',
              '[$providerName] Callback URI recibido desde PocketBase: $url');
          await _launchOAuthTab(providerName, url);
        },
      );

      _logSuccess('_authenticateWithProvider',
          'Login OAuth2 con $providerName completado.');
    } catch (e, st) {
      final msg =
          'Error al iniciar sesión con $providerName. Intenta de nuevo.';
      _lastError = msg;
      _logError('_authenticateWithProvider', '[$providerName] $msg', e, st);
      rethrow;
    } finally {
      _endOperation();
      _log('_authenticateWithProvider',
          '[$providerName] Finalizado flujo OAuth2.');
    }
  }

  Future<void> loginWithGoogle() => _authenticateWithProvider('google');

  /// Preparado para activar cuando el proveedor `apple` esté habilitado en PocketBase.
  Future<void> loginWithApple() => _authenticateWithProvider('apple');

  Future<bool> requestPasswordReset(String email) async {
    if (_isLoading) {
      _log('requestPasswordReset', 'Ignorado: ya hay una operación en curso.');
      return false;
    }

    _log('requestPasswordReset',
        'Solicitando restablecimiento de contraseña para: $email');
    _beginOperation();

    try {
      final ok = await ApiService.instance.requestPasswordReset(email);
      if (ok) {
        _logSuccess('requestPasswordReset',
            'Correo de restablecimiento enviado a: $email');
      } else {
        _logWarning('requestPasswordReset',
            'El servidor indicó que no se envió correo a: $email');
      }
      return ok;
    } catch (e, st) {
      const msg = 'Error al enviar el email de recuperación.';
      _lastError = msg;
      _logError('requestPasswordReset', msg, e, st);
      return false;
    } finally {
      _endOperation();
      _log('requestPasswordReset', 'Finalizada solicitud de recuperación.');
    }
  }

  Future<void> checkAuthStatus() async {
    if (!ApiService.instance.isLoggedIn) {
      _log('checkAuthStatus',
          'No hay sesión activa; no se requiere validación remota.');
      return;
    }

    _log('checkAuthStatus', 'Validando sesión activa con el backend...');
    _beginOperation();

    try {
      final valid = await ApiService.instance.isSessionValid();
      if (!valid) {
        _logWarning('checkAuthStatus',
            'Sesión inválida o expirada. Cerrando sesión local...');
        ApiService.instance.logout();
        _lastError = null;
      } else {
        _logSuccess('checkAuthStatus', 'Sesión válida y activa.');
      }
    } catch (e, st) {
      _logError('checkAuthStatus',
          'Error validando sesión; limpiando sesión local.', e, st);
      ApiService.instance.logout();
      _lastError = null;
    } finally {
      _endOperation();
      _log('checkAuthStatus',
          'Verificación de estado de autenticación finalizada.');
    }
  }

  void _beginOperation() {
    _lastError = null;
    if (!_isLoading) {
      _isLoading = true;
      notifyListeners();
    }
  }

  void _endOperation() {
    if (_isLoading) {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  void clearError() {
    _log('clearError', 'Limpiando último error manualmente.');
    _clearError();
  }

  @override
  void dispose() {
    _log('dispose',
        'Cancelando suscripción de AuthStore y liberando AuthProvider...');
    _authSubscription?.cancel();
    _authSubscription = null;
    super.dispose();
    _log('dispose', 'AuthProvider liberado correctamente.');
  }
}
