// lib/providers/auth_provider.dart
// Versión definitiva - Corregida, optimizada y con logs forenses
// Preparada para producción y extensible al futuro (OAuth Google/Apple nativo)

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_custom_tabs/flutter_custom_tabs.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../services/api_service.dart';

class AuthProvider with ChangeNotifier {
  bool _isLoading = false;
  String? _lastError;
  StreamSubscription<AuthStoreEvent>? _authSubscription;

  static const Color _brandToolbarColor = Color(0xFF1A1A2E);
  static const Color _safariControlTint = Color(0xFFFFFFFF);

  // [LOG][CRÍTICO] CORREGIDO: Para el flujo nativo de Apple, el Redirect URI
  // debe ser la URL del backend (PocketBase), NO el Deep Link de la app.
  // Esto debe coincidir EXACTAMENTE con el "Return URL" configurado en Apple Developer.
  static const String _appleRedirectUri =
      'https://api.videitosapp.cl/api/oauth2-redirect';

  AuthProvider() {
    _log('constructor', 'Inicializando AuthProvider...');
    _initAuthListener();
  }

  bool get isLoading => _isLoading;
  bool get isAuthenticated => ApiService.instance.isLoggedIn;
  RecordModel? get currentUser => ApiService.instance.currentUser;
  String? get lastError => _lastError;
  bool get isServerConfigured => ApiService.instance.isInitialized;

  // ─── LOGGERS FORENSES ──────────────────────────────────────────────────────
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
        _log('authStore',
            'Evento AuthStore — autenticado: $isAuth, modelo: ${event.model != null}');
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

  // ─── LOGIN Y REGISTRO TRADICIONAL ──────────────────────────────────────────

  Future<void> login(String email, String password) async {
    if (_isLoading) {
      _log(
          'login', 'Ignorado: ya hay una operación de autenticación en curso.');
      return;
    }

    _log('login', 'Iniciando sesión con email: $email');
    _beginOperation();

    try {
      await ApiService.instance
          .login(email, password)
          .timeout(const Duration(seconds: 15));
      _logSuccess('login', 'Autenticación exitosa para: $email');
    } on TimeoutException catch (e) {
      _lastError = 'Tiempo de espera agotado. Revisa tu conexión a internet.';
      _logError('login', _lastError!, e);
      rethrow;
    } on ClientException catch (e) {
      _lastError = e.response['message']?.toString() ??
          'Credenciales inválidas o servidor inaccesible.';
      _logError(
          'login', 'ClientException en login (status=${e.statusCode})', e);
      rethrow;
    } catch (e, st) {
      _lastError = 'Error inesperado durante el inicio de sesión: $e';
      _logError('login', _lastError!, e, st);
      rethrow;
    } finally {
      _endOperation();
      _log('login', 'Finalizado ciclo de login.');
    }
  }

  Future<void> register(String email, String password,
      {String? username}) async {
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
      await ApiService.instance
          .register(
            email: email,
            password: password,
            passwordConfirm: password,
            name: effectiveUsername,
          )
          .timeout(const Duration(seconds: 15));
      _logSuccess('register', 'Cuenta creada y sesión iniciada para: $email');
    } on TimeoutException catch (e) {
      _lastError = 'Tiempo de espera agotado al registrar la cuenta.';
      _logError('register', _lastError!, e);
      rethrow;
    } on ClientException catch (e) {
      _lastError = e.response['message']?.toString() ??
          'El correo ya está en uso o los datos son inválidos.';
      _logError('register',
          'ClientException en registro (status=${e.statusCode})', e);
      rethrow;
    } catch (e, st) {
      _lastError = 'Error inesperado durante el registro: $e';
      _logError('register', _lastError!, e, st);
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

  // ─── OAUTH2: FLUJO WEB (GOOGLE) ────────────────────────────────────────────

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
        colorSchemes:
            CustomTabsColorSchemes.defaults(toolbarColor: _brandToolbarColor),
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

      _log('_authenticateWithProvider',
          '[$providerName] Esperando callback de PocketBase...');

      await ApiService.instance.pb.collection('users').authWithOAuth2(
        providerName,
        (url) async {
          _log('_authenticateWithProvider',
              '[$providerName] Callback URI recibido: $url');
          await _launchOAuthTab(providerName, url);
        },
      ).timeout(const Duration(minutes: 2));

      _logSuccess('_authenticateWithProvider',
          'Login OAuth2 con $providerName completado.');
    } on TimeoutException catch (e) {
      _lastError =
          'El inicio de sesión con $providerName tardó demasiado. Intenta de nuevo.';
      _logError('_authenticateWithProvider',
          '[$providerName] Timeout esperando el callback de OAuth.', e);
      rethrow;
    } catch (e, st) {
      _lastError = 'Error al iniciar sesión con $providerName: ${e.toString()}';
      _logError('_authenticateWithProvider',
          '[$providerName] Error en el flujo OAuth2.', e, st);
      rethrow;
    } finally {
      _endOperation();
      _log('_authenticateWithProvider',
          '[$providerName] Finalizado flujo OAuth2.');
    }
  }

  Future<void> loginWithGoogle() => _authenticateWithProvider('google');

  // ─── OAUTH2: FLUJO NATIVO (APPLE) ──────────────────────────────────────────

  /// [LOG] Procesa el credential nativo de Apple (Face ID / Touch ID).
  Future<void> loginWithApple(AuthorizationCredentialAppleID credential) async {
    if (_isLoading) {
      _log('loginWithApple', 'Ignorado: ya hay una operación en curso.');
      return;
    }

    _log('loginWithApple', 'Iniciando autenticación con Apple (Native)...');
    _beginOperation();

    try {
      if (!ApiService.instance.isInitialized) {
        throw StateError('ApiService no está inicializado para Apple OAuth2.');
      }

      // [LOG] Validación forense: Verificamos que Apple realmente nos haya enviado un código.
      if (credential.authorizationCode.isEmpty) {
        throw ArgumentError('Apple devolvió un authorizationCode vacío.');
      }

      _log('loginWithApple',
          'Enviando authorizationCode a PocketBase (Redirect: $_appleRedirectUri)...');

      // [LOG] Utilizamos authWithOAuth2Code para el flujo nativo.
      await ApiService.instance.pb
          .collection('users')
          .authWithOAuth2Code(
            'apple',
            credential.authorizationCode,
            '', // codeVerifier: Apple nativo no usa PKCE de esta forma en PocketBase
            _appleRedirectUri,
          )
          .timeout(const Duration(seconds: 15));

      _logSuccess('loginWithApple',
          'Login con Apple completado en PocketBase exitosamente.');
    } on TimeoutException catch (e) {
      _lastError = 'El inicio de sesión con Apple tardó demasiado (Timeout).';
      _logError('loginWithApple', 'Timeout en Apple OAuth2.', e);
      rethrow;
    } on ClientException catch (e) {
      // [LOG] CRÍTICO: Capturamos el error específico de PocketBase (ej. invalid_client, redirect mismatch)
      final pbError = e.response['message'] ?? e.toString();
      _lastError = 'PocketBase rechazó Apple Sign-In: $pbError';
      _logError('loginWithApple',
          'ClientException en Apple (status=${e.statusCode})', e);
      rethrow;
    } catch (e, st) {
      _lastError = 'Error inesperado en el flujo de Apple: ${e.toString()}';
      _logError('loginWithApple', 'Error en el flujo OAuth2 de Apple.', e, st);
      rethrow;
    } finally {
      _endOperation();
      _log('loginWithApple', 'Finalizado ciclo de Apple Sign-In.');
    }
  }

  // ─── RECUPERACIÓN Y MANTENIMIENTO ─────────────────────────────────────────

  Future<bool> requestPasswordReset(String email) async {
    if (_isLoading) {
      _log('requestPasswordReset', 'Ignorado: ya hay una operación en curso.');
      return false;
    }

    _log('requestPasswordReset',
        'Solicitando restablecimiento de contraseña para: $email');
    _beginOperation();

    try {
      final ok = await ApiService.instance
          .requestPasswordReset(email)
          .timeout(const Duration(seconds: 15));
      if (ok) {
        _logSuccess('requestPasswordReset',
            'Correo de restablecimiento enviado a: $email');
      } else {
        _logWarning('requestPasswordReset',
            'El servidor indicó que no se envió correo a: $email');
      }
      return ok;
    } on TimeoutException catch (e) {
      _lastError = 'Tiempo de espera agotado al solicitar recuperación.';
      _logError('requestPasswordReset', _lastError!, e);
      return false;
    } catch (e, st) {
      _lastError = 'Error al enviar el email de recuperación: $e';
      _logError('requestPasswordReset', _lastError!, e, st);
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
      final valid = await ApiService.instance
          .isSessionValid()
          .timeout(const Duration(seconds: 10));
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
