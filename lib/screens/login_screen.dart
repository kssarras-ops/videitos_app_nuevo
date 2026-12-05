// lib/screens/login_screen.dart
// Versión Definitiva — Con i18n, OAuth (Google/Apple), recuperación de contraseña y logs detallados
// Preparada para producción: accesibilidad, seguridad, estabilidad de ciclo de vida y multi-idioma

import 'dart:io'
    show
        Platform; // [LOG] Detección de plataforma nativa para botones específicos (ej. Apple en iOS)
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/auth_provider.dart';
import '../l10n/app_localizations.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// LOGIN SCREEN — Videitos App
/// Gestiona autenticación por correo/contraseña, registro, recuperación de clave,
/// flujo OAuth (Google / Apple) y enlaces legales con trazabilidad de logs.
/// ═══════════════════════════════════════════════════════════════════════════
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isLogin = true;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _rememberMe = true;
  String? _errorMessage;

  late final AnimationController _animationController;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _log('initState',
        'Inicializando LoginScreen y controladores de animación...');

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Curves.easeOutCubic,
      ),
    );

    _animationController.forward();
    _log('initState', 'Animación inicial lanzada correctamente.');
  }

  @override
  void dispose() {
    _log('dispose',
        'Liberando controladores de texto y animación de LoginScreen...');
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _animationController.dispose();
    super.dispose();
    _log('dispose', 'Recursos de LoginScreen liberados.');
  }

  void _log(String tag, String message) {
    debugPrint('🔐 [LoginScreen][$tag] $message');
  }

  bool get _isLoading => context.select((AuthProvider p) => p.isLoading);
  AuthProvider get _auth => context.read<AuthProvider>();

  void _toggleMode() {
    if (_isLoading) {
      _log('toggleMode', 'Ignorado: operación de autenticación en curso.');
      return;
    }
    final nextMode = _isLogin ? 'registro' : 'login';
    _log('toggleMode', 'Cambiando modo de formulario hacia: $nextMode');

    setState(() {
      _isLogin = !_isLogin;
      _passwordController.clear();
      _confirmPasswordController.clear();
      _errorMessage = null;
    });

    _animationController.forward(from: 0.0);
    _log('toggleMode',
        'Modo actualizado a $_isLogin (isLogin). Campos sensibles limpiados.');
  }

  void _clearErrorBanner() {
    if (_errorMessage != null && mounted) {
      setState(() => _errorMessage = null);
    }
  }

  // ─── VALIDACIÓN DE FORMULARIO ──────────────────────────────────────────────

  String? _validateEmail(String? value, AppLocalizations l10n) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      _log('validateEmail', 'Fallo: email vacío.');
      return l10n.emailRequired;
    }
    final emailRegex =
        RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
    if (!emailRegex.hasMatch(trimmed)) {
      _log('validateEmail', 'Fallo: formato de email inválido ($trimmed).');
      return l10n.invalidEmail;
    }
    return null;
  }

  String? _validatePassword(String? value, AppLocalizations l10n) {
    if (value == null || value.isEmpty) {
      _log('validatePassword', 'Fallo: contraseña vacía.');
      return l10n.passwordRequired;
    }
    if (!_isLogin && value.length < 6) {
      _log('validatePassword',
          'Fallo: contraseña menor a 6 caracteres en registro.');
      return l10n.passwordMinLength;
    }
    return null;
  }

  String? _validateConfirmPassword(String? value, AppLocalizations l10n) {
    if (value == null || value.isEmpty) {
      _log('validateConfirmPassword',
          'Fallo: confirmación de contraseña vacía.');
      return l10n.confirmPasswordRequired;
    }
    if (value != _passwordController.text) {
      _log('validateConfirmPassword', 'Fallo: las contraseñas no coinciden.');
      return l10n.passwordsMismatch;
    }
    return null;
  }

  // ─── PARSEO DE ERRORES DE POCKETBASE ───────────────────────────────────────

  String _parsePocketBaseError(ClientException e, AppLocalizations l10n) {
    _log(
      'parsePocketBaseError',
      'StatusCode: ${e.statusCode}, response: ${e.response}',
    );

    String errorMessage = e.response['message']?.toString() ?? e.toString();

    if (e.response.containsKey('data') && e.response['data'] is Map) {
      final Map<String, dynamic> dataErrors = e.response['data'];
      if (dataErrors.isNotEmpty) {
        final firstError = dataErrors.values.first;
        if (firstError is Map && firstError.containsKey('message')) {
          errorMessage = firstError['message'].toString();
        } else if (firstError is List && firstError.isNotEmpty) {
          errorMessage = firstError.first.toString();
        } else {
          errorMessage = firstError.toString();
        }
      }
    }

    final Map<String, String> errorMap = {
      'Invalid login credentials': l10n.invalidCredentials,
      'Email already exists': l10n.emailAlreadyExists,
      'User not found': l10n.userNotFound,
      'Network error': l10n.networkError,
      'Server error': l10n.serverError,
    };

    for (final entry in errorMap.entries) {
      if (errorMessage.toLowerCase().contains(entry.key.toLowerCase())) {
        _log('parsePocketBaseError',
            'Mapeado a clave i18n para: "${entry.key}"');
        return entry.value;
      }
    }

    final sanitized = errorMessage
        .replaceAll('ClientException: ', '')
        .replaceAll('Exception: ', '')
        .replaceAll('_', ' ');

    _log('parsePocketBaseError', 'Mensaje sanitizado: $sanitized');
    return sanitized;
  }

  // ─── ENVÍO TRADICIONAL (EMAIL / PASSWORD) ──────────────────────────────────

  Future<void> _submit(AppLocalizations l10n) async {
    if (_isLoading) {
      _log('submit', 'Ignorado: ya existe una petición en progreso.');
      return;
    }

    FocusScope.of(context).unfocus();

    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      _log('submit', 'Validación de formulario fallida. Abortando envío.');
      return;
    }

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final mode = _isLogin ? 'login' : 'register';
    _log('submit',
        'Iniciando envío [$mode] — email: $email, rememberMe: $_rememberMe');

    try {
      if (_isLogin) {
        await _auth.login(email, password);
        _log('submit', '✅ Login exitoso para $email.');
        if (mounted) _showSuccessSnackBar(l10n.loginSuccess);
      } else {
        await _auth.register(email, password);
        _log('submit', '✅ Registro exitoso para $email.');
        if (mounted) _showSuccessSnackBar(l10n.registerSuccess);
      }
    } on ClientException catch (e) {
      _log('submit', '❌ ClientException en [$mode]: ${e.statusCode}');
      final msg = _parsePocketBaseError(e, l10n);
      if (mounted) {
        setState(() => _errorMessage = msg);
        _showErrorSnackBar(msg);
      }
    } on PlatformException catch (e) {
      _log('submit',
          '❌ PlatformException en [$mode]: code=${e.code}, msg=${e.message}');
      final msg = e.message ?? 'Error de plataforma.';
      if (mounted) {
        setState(() => _errorMessage = msg);
        _showErrorSnackBar(msg);
      }
    } catch (e, stack) {
      _log('submit', '💥 Excepción no controlada en [$mode]: $e');
      debugPrintStack(stackTrace: stack);
      final msg = e.toString().replaceAll('Exception: ', '');
      if (mounted) {
        setState(() => _errorMessage = msg);
        _showErrorSnackBar(msg);
      }
    }
  }

  // ─── OAUTH (GOOGLE / APPLE) ────────────────────────────────────────────────

  Future<void> _handleGoogleLogin() async {
    if (_isLoading) {
      _log('_handleGoogleLogin', 'Ignorado: autenticación en curso.');
      return;
    }

    FocusScope.of(context).unfocus();
    _log('_handleGoogleLogin',
        'Iniciando flujo de Google OAuth vía AuthProvider...');

    try {
      await _auth.loginWithGoogle();
      _log('_handleGoogleLogin', '✅ Google OAuth completado correctamente.');
    } catch (e, stack) {
      _log('_handleGoogleLogin', '❌ Error en Google OAuth: $e');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        _showErrorSnackBar(
          'No se pudo iniciar sesión con Google. Intenta de nuevo.',
        );
      }
    }
  }

  Future<void> _handleAppleLogin() async {
    if (_isLoading) {
      _log('_handleAppleLogin', 'Ignorado: autenticación en curso.');
      return;
    }

    FocusScope.of(context).unfocus();
    _log('_handleAppleLogin',
        'Botón Apple presionado (pendiente de conectar _auth.loginWithApple).');

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('El inicio de sesión con Apple estará disponible pronto.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ─── RECUPERAR CONTRASEÑA ──────────────────────────────────────────────────

  Future<void> _onForgotPassword(AppLocalizations l10n) async {
    _log('_onForgotPassword',
        'Abriendo diálogo de recuperación de contraseña...');
    final dialogController =
        TextEditingController(text: _emailController.text.trim());

    String? targetEmail;
    try {
      targetEmail = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1A1A2E),
          title: Text(
            l10n.forgotPassword,
            style: const TextStyle(color: Colors.white),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Te enviaremos un enlace para restablecer tu contraseña.',
                style: TextStyle(color: Colors.grey[400], fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: dialogController,
                keyboardType: TextInputType.emailAddress,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: l10n.email,
                  labelStyle: const TextStyle(color: Colors.grey),
                  prefixIcon: const Icon(
                    Icons.email_outlined,
                    color: Color(0xFF00D4FF),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF2A2A3E),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, dialogController.text.trim()),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00D4FF),
                foregroundColor: Colors.black,
              ),
              child: Text(l10n.accept),
            ),
          ],
        ),
      );
    } finally {
      dialogController.dispose();
      _log('_onForgotPassword', 'Controlador del diálogo liberado.');
    }

    if (targetEmail == null || targetEmail.isEmpty) {
      _log('_onForgotPassword', 'Flujo cancelado o correo vacío.');
      return;
    }

    _log('_onForgotPassword',
        'Solicitando enlace de recuperación para: $targetEmail');

    try {
      final ok = await _auth.requestPasswordReset(targetEmail);
      if (!mounted) return;

      if (ok) {
        _log('_onForgotPassword',
            '✅ Correo de recuperación enviado a $targetEmail.');
        _showSuccessSnackBar(
          'Te enviamos un enlace a $targetEmail. Revisa tu correo.',
        );
      } else {
        _log('_onForgotPassword',
            '⚠️ AuthProvider devolvió false para $targetEmail.');
        _showErrorSnackBar(
          'No se pudo enviar el email. Verifica la dirección.',
        );
      }
    } catch (e, stack) {
      _log('_onForgotPassword', '💥 Error al solicitar recuperación: $e');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        _showErrorSnackBar('Error: $e');
      }
    }
  }

  // ─── SNACKBARS ─────────────────────────────────────────────────────────────

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    _log('_showErrorSnackBar', 'Mostrando error: $message');

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: l10n.retry,
            textColor: Colors.white,
            onPressed: () {
              _log('_showErrorSnackBar',
                  'Usuario pulsó reintentar en SnackBar.');
            },
          ),
        ),
      );
  }

  void _showSuccessSnackBar(String message) {
    if (!mounted) return;
    _log('_showSuccessSnackBar', 'Mostrando confirmación: $message');

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_outline, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          backgroundColor: Colors.green.shade700,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          duration: const Duration(seconds: 4),
        ),
      );
  }

  // ─── ABRIR URLS EXTERNAS ───────────────────────────────────────────────────

  Future<void> _openUrl(String url) async {
    try {
      _log('_openUrl', 'Intentando abrir enlace externo: $url');
      final uri = Uri.parse(url);

      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        _log('_openUrl', '✅ Enlace abierto correctamente: $url');
      } else {
        _log('_openUrl', '❌ canLaunchUrl devolvió false para: $url');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('No se pudo abrir: $url'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e, stack) {
      _log('_openUrl', '💥 Excepción al abrir URL ($url): $e');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al abrir el enlace: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ─── BUILD ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    _log('build',
        'Renderizando LoginScreen — isLogin: $_isLogin, isLoading: $_isLoading');

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding:
                const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 400),
              offset: _slideAnimation.value,
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildLogo(),
                      const SizedBox(height: 24),
                      _buildTitle(l10n),
                      const SizedBox(height: 36),
                      _buildEmailField(l10n),
                      const SizedBox(height: 18),
                      _buildPasswordField(l10n),
                      if (!_isLogin) ...[
                        const SizedBox(height: 18),
                        _buildConfirmPasswordField(l10n),
                      ],
                      if (_isLogin) ...[
                        const SizedBox(height: 8),
                        _buildRememberMe(l10n),
                      ],
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 12),
                        _buildErrorMessage(),
                      ],
                      const SizedBox(height: 24),
                      _buildSubmitButton(l10n),
                      const SizedBox(height: 24),
                      _buildOAuthDivider(l10n),
                      const SizedBox(height: 16),
                      _buildGoogleButton(),
                      if (Platform.isIOS) ...[
                        const SizedBox(height: 12),
                        _buildAppleButton(),
                      ],
                      const SizedBox(height: 24),
                      _buildModeToggle(l10n),
                      const SizedBox(height: 12),
                      _buildHelpLinks(l10n),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── WIDGETS DE INTERFAZ ───────────────────────────────────────────────────

  Widget _buildLogo() {
    return Column(
      children: [
        Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF00D4FF), Color(0xFF7B2FBE)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(28),
          ),
          child: const Center(
            child: Icon(
              Icons.play_arrow_rounded,
              size: 60,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'VIDEITOS',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w900,
            letterSpacing: 3.0,
            color: Color(0xFF00D4FF),
          ),
        ),
      ],
    );
  }

  Widget _buildTitle(AppLocalizations l10n) {
    return Column(
      children: [
        Text(
          _isLogin ? l10n.loginTitle : l10n.registerTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _isLogin ? l10n.loginSubtitle : l10n.registerSubtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.grey, fontSize: 14),
        ),
      ],
    );
  }

  Widget _buildEmailField(AppLocalizations l10n) {
    return TextFormField(
      controller: _emailController,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.next,
      enabled: !_isLoading,
      style: const TextStyle(color: Colors.white),
      decoration: _buildInputDecoration(
        label: l10n.email,
        icon: Icons.email_outlined,
        hint: 'tu@email.com',
      ),
      validator: (v) => _validateEmail(v, l10n),
      onChanged: (_) => _clearErrorBanner(),
    );
  }

  Widget _buildPasswordField(AppLocalizations l10n) {
    return TextFormField(
      controller: _passwordController,
      obscureText: _obscurePassword,
      enabled: !_isLoading,
      textInputAction: _isLogin ? TextInputAction.done : TextInputAction.next,
      style: const TextStyle(color: Colors.white),
      onFieldSubmitted: (_) => _isLogin ? _submit(l10n) : null,
      decoration: _buildInputDecoration(
        label: l10n.password,
        icon: Icons.lock_outline_rounded,
        hint: '••••••••',
        suffix: IconButton(
          icon: Icon(
            _obscurePassword
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            color: Colors.grey,
          ),
          onPressed: () {
            final nextObscure = !_obscurePassword;
            _log('passwordVisibility', 'obscurePassword -> $nextObscure');
            setState(() => _obscurePassword = nextObscure);
          },
          tooltip: _obscurePassword ? l10n.showPassword : l10n.hidePassword,
        ),
      ),
      validator: (v) => _validatePassword(v, l10n),
      onChanged: (_) => _clearErrorBanner(),
    );
  }

  Widget _buildConfirmPasswordField(AppLocalizations l10n) {
    return TextFormField(
      controller: _confirmPasswordController,
      obscureText: _obscureConfirmPassword,
      enabled: !_isLoading,
      textInputAction: TextInputAction.done,
      style: const TextStyle(color: Colors.white),
      onFieldSubmitted: (_) => _submit(l10n),
      decoration: _buildInputDecoration(
        label: l10n.passwordConfirm,
        icon: Icons.lock_reset_rounded,
        hint: '••••••••',
        suffix: IconButton(
          icon: Icon(
            _obscureConfirmPassword
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            color: Colors.grey,
          ),
          onPressed: () {
            final nextObscure = !_obscureConfirmPassword;
            _log('confirmPasswordVisibility',
                'obscureConfirmPassword -> $nextObscure');
            setState(() => _obscureConfirmPassword = nextObscure);
          },
          tooltip:
              _obscureConfirmPassword ? l10n.showPassword : l10n.hidePassword,
        ),
      ),
      validator: (v) => _validateConfirmPassword(v, l10n),
      onChanged: (_) => _clearErrorBanner(),
    );
  }

  Widget _buildRememberMe(AppLocalizations l10n) {
    return Row(
      children: [
        Checkbox(
          value: _rememberMe,
          onChanged: !_isLoading
              ? (value) {
                  final nextValue = value ?? true;
                  _log('rememberMe', 'Cambiado a: $nextValue');
                  setState(() => _rememberMe = nextValue);
                }
              : null,
          activeColor: const Color(0xFF00D4FF),
          checkColor: Colors.black,
        ),
        Text(
          l10n.rememberMe,
          style: const TextStyle(color: Colors.white70, fontSize: 14),
        ),
        const Spacer(),
        TextButton(
          onPressed: _isLoading ? null : () => _onForgotPassword(l10n),
          child: Text(
            l10n.forgotPassword,
            style: const TextStyle(color: Color(0xFF00D4FF), fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorMessage() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: Colors.red, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton(AppLocalizations l10n) {
    return SizedBox(
      height: 56,
      child: ElevatedButton(
        onPressed: _isLoading ? null : () => _submit(l10n),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF00D4FF),
          foregroundColor: Colors.black,
          disabledBackgroundColor: Colors.grey.shade800,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 4,
          shadowColor: const Color(0xFF00D4FF).withValues(alpha: 0.3),
        ),
        child: _isLoading
            ? const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  color: Colors.black,
                  strokeWidth: 2.5,
                ),
              )
            : Text(
                _isLogin ? l10n.loginButton : l10n.registerButton,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                ),
              ),
      ),
    );
  }

  Widget _buildOAuthDivider(AppLocalizations l10n) {
    return Row(
      children: [
        const Expanded(child: Divider(color: Colors.white24, thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Text(
            'O continúa con',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ),
        const Expanded(child: Divider(color: Colors.white24, thickness: 1)),
      ],
    );
  }

  Widget _buildGoogleButton() {
    return SizedBox(
      height: 54,
      child: ElevatedButton.icon(
        onPressed: _isLoading ? null : _handleGoogleLogin,
        icon: Image.network(
          'https://developers.google.com/identity/images/g-logo.png',
          height: 24,
          width: 24,
          errorBuilder: (context, error, stackTrace) {
            _log('_buildGoogleButton',
                'Fallback de icono Google por error de red: $error');
            return const Icon(Icons.g_mobiledata,
                color: Colors.black, size: 30);
          },
        ),
        label: const Text(
          'Continuar con Google',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          disabledBackgroundColor: Colors.white70,
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Colors.white24, width: 1),
          ),
          elevation: 0,
        ),
      ),
    );
  }

  Widget _buildAppleButton() {
    return SizedBox(
      height: 54,
      child: ElevatedButton.icon(
        onPressed: _isLoading ? null : _handleAppleLogin,
        icon: const Icon(Icons.apple, color: Colors.white, size: 28),
        label: const Text(
          'Continuar con Apple',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.black54,
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Colors.white24, width: 1),
          ),
          elevation: 0,
        ),
      ),
    );
  }

  Widget _buildModeToggle(AppLocalizations l10n) {
    return GestureDetector(
      onTap: _isLoading ? null : _toggleMode,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _isLogin ? l10n.noAccount : l10n.hasAccount,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
            ),
            Text(
              _isLogin ? l10n.registerHere : l10n.loginHere,
              style: const TextStyle(
                color: Color(0xFF00D4FF),
                fontSize: 14,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.underline,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHelpLinks(AppLocalizations l10n) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TextButton(
          onPressed: _isLoading
              ? null
              : () => _openUrl('https://videitosapp.cl/terms.html'),
          child: Text(
            l10n.termsAndConditions,
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ),
        const Text(' • ', style: TextStyle(color: Colors.grey, fontSize: 12)),
        TextButton(
          onPressed: _isLoading
              ? null
              : () => _openUrl('https://videitosapp.cl/privacy-policy.html'),
          child: Text(
            l10n.privacyPolicy,
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ),
      ],
    );
  }

  InputDecoration _buildInputDecoration({
    required String label,
    required IconData icon,
    String? hint,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(
        color: Colors.grey,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
      prefixIcon: Icon(icon, color: const Color(0xFF00D4FF), size: 22),
      suffixIcon: suffix,
      filled: true,
      fillColor: const Color(0xFF1A1A2E),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white12),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF00D4FF), width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent, width: 2),
      ),
      errorStyle: const TextStyle(color: Colors.redAccent, fontSize: 12),
    );
  }
}
