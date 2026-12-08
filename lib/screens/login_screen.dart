// lib/screens/login_screen.dart
// Versión Definitiva — Con i18n, OAuth (Google/Apple nativo), recuperación de contraseña y logs forenses
// Preparada para producción: accesibilidad, seguridad, estabilidad de ciclo de vida y multi-idioma

import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart'; // [LOG] CRÍTICO: Paquete nativo de Apple

import '../providers/auth_provider.dart';
import '../l10n/app_localizations.dart';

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

  // LOG DE DEPURACIÓN: Estado de carga local.
  // Sirve como red de seguridad si el AuthProvider falla y se queda "cargando" eternamente.
  bool _isLocalProcessing = false;

  late final AnimationController _animationController;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _log('initState', 'Inicializando LoginScreen...');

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
    _log('dispose', 'Liberando controladores...');
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  // [LOG FORENSE] Estandarización de logs
  void _log(String tag, String message) {
    debugPrint('🩺 [LoginScreen][$tag] $message');
  }

  // LOG DE DEPURACIÓN: Unificamos el estado de carga del provider y el local.
  bool get _isLoading =>
      context.select((AuthProvider p) => p.isLoading) || _isLocalProcessing;
  AuthProvider get _auth => context.read<AuthProvider>();

  void _toggleMode() {
    if (_isLoading) return;
    final nextMode = _isLogin ? 'registro' : 'login';
    _log('toggleMode', 'Cambiando modo de formulario hacia: $nextMode');

    setState(() {
      _isLogin = !_isLogin;
      _passwordController.clear();
      _confirmPasswordController.clear();
      _errorMessage = null;
    });

    _animationController.forward(from: 0.0);
  }

  void _clearErrorBanner() {
    if (_errorMessage != null && mounted) {
      setState(() => _errorMessage = null);
    }
  }

  // ─── VALIDACIÓN DE FORMULARIO ──────────────────────────────────────────────

  String? _validateEmail(String? value, AppLocalizations l10n) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return l10n.emailRequired;
    final emailRegex =
        RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
    if (!emailRegex.hasMatch(trimmed)) return l10n.invalidEmail;
    return null;
  }

  String? _validatePassword(String? value, AppLocalizations l10n) {
    if (value == null || value.isEmpty) return l10n.passwordRequired;
    if (!_isLogin && value.length < 6) return l10n.passwordMinLength;
    return null;
  }

  String? _validateConfirmPassword(String? value, AppLocalizations l10n) {
    if (value == null || value.isEmpty) return l10n.confirmPasswordRequired;
    if (value != _passwordController.text) return l10n.passwordsMismatch;
    return null;
  }

  // ─── PARSEO DE ERRORES ─────────────────────────────────────────────────────

  String _parsePocketBaseError(ClientException e, AppLocalizations l10n) {
    _log('parsePocketBaseError',
        'StatusCode: ${e.statusCode}, response: ${e.response}');
    String errorMessage = e.response['message']?.toString() ?? e.toString();

    if (e.response.containsKey('data') && e.response['data'] is Map) {
      final Map<String, dynamic> dataErrors = e.response['data'];
      if (dataErrors.isNotEmpty) {
        final firstError = dataErrors.values.first;
        if (firstError is Map && firstError.containsKey('message')) {
          errorMessage = firstError['message'].toString();
        } else if (firstError is List && firstError.isNotEmpty) {
          errorMessage = firstError.first.toString();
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
        return entry.value;
      }
    }

    return errorMessage
        .replaceAll('ClientException: ', '')
        .replaceAll('Exception: ', '')
        .replaceAll('_', ' ');
  }

  // ─── ENVÍO TRADICIONAL (EMAIL / PASSWORD) ──────────────────────────────────

  Future<void> _submit(AppLocalizations l10n) async {
    if (_isLoading) return;

    FocusScope.of(context).unfocus();

    // [LOG FORENSE] Verificación de validación del formulario
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      _log('submit', '❌ Validación de formulario fallida. Abortando envío.');
      _showErrorSnackBar('Por favor, revisa los campos marcados en rojo.');
      return;
    }

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final mode = _isLogin ? 'login' : 'register';

    _log('submit', '🚀 Iniciando envío [$mode] — email: $email');
    setState(() => _isLocalProcessing = true); // Bloqueo local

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
      _log('submit',
          '❌ ClientException en [$mode]: ${e.statusCode} - ${e.response}');
      final msg = _parsePocketBaseError(e, l10n);
      if (mounted) {
        setState(() => _errorMessage = msg);
        _showErrorSnackBar(msg);
      }
    } catch (e, stack) {
      // [LOG FORENSE] Capturamos CUALQUIER error (red, timeout, etc.)
      _log('submit', '💥 Excepción no controlada en [$mode]: $e');
      debugPrintStack(stackTrace: stack);
      final msg = e.toString().replaceAll('Exception: ', '');
      if (mounted) {
        setState(() => _errorMessage = msg);
        _showErrorSnackBar(msg);
      }
    } finally {
      // [LOG FORENSE] Pase lo que pase, quitamos el estado de carga.
      if (mounted) {
        setState(() => _isLocalProcessing = false);
        _log(
            'submit', '🏁 Ciclo de envío [$mode] finalizado. UI desbloqueada.');
      }
    }
  }

  // ─── OAUTH (GOOGLE / APPLE) ────────────────────────────────────────────────

  Future<void> _handleGoogleLogin() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();

    _log('_handleGoogleLogin', '🚀 Iniciando flujo de Google OAuth...');
    setState(() => _isLocalProcessing = true);

    try {
      await _auth.loginWithGoogle();
      _log('_handleGoogleLogin', '✅ Google OAuth completado correctamente.');
    } catch (e, stack) {
      _log('_handleGoogleLogin', '❌ Error en Google OAuth: $e');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        _showErrorSnackBar(
            'Error de Google: ${e.toString().replaceAll('Exception: ', '')}');
      }
    } finally {
      if (mounted) {
        setState(() => _isLocalProcessing = false);
        _log('_handleGoogleLogin', '🏁 Ciclo de Google OAuth finalizado.');
      }
    }
  }

  Future<void> _handleAppleLogin() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();

    _log('_handleAppleLogin',
        '🍏 Iniciando flujo nativo de Sign in with Apple...');
    setState(() => _isLocalProcessing = true);

    try {
      // [LOG FORENSE] Abre la hoja nativa de Apple en iOS.
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );

      _log('_handleAppleLogin',
          '✅ Credencial de Apple obtenida. Enviando a PocketBase...');

      // [LOG FORENSE] Envía el token al AuthProvider para validación con PocketBase.
      await _auth.loginWithApple(credential);

      _log('_handleAppleLogin', '✅ Login con Apple completado en PocketBase.');
    } on SignInWithAppleAuthorizationException catch (e) {
      // [LOG FORENSE] Captura si el usuario cancela el diálogo o si hay un error de configuración.
      _log('_handleAppleLogin',
          '⚠️ Autorización de Apple cancelada o fallida: ${e.code} - ${e.message}');
      if (mounted) {
        _showErrorSnackBar('Inicio de sesión con Apple cancelado.');
      }
    } catch (e, stack) {
      _log('_handleAppleLogin', '❌ Error inesperado en Apple Sign In: $e');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        _showErrorSnackBar(
            'Error al iniciar sesión con Apple: ${e.toString()}');
      }
    } finally {
      if (mounted) {
        setState(() => _isLocalProcessing = false);
        _log('_handleAppleLogin', '🏁 Ciclo de Apple Sign-In finalizado.');
      }
    }
  }

  // ─── RECUPERAR CONTRASEÑA ──────────────────────────────────────────────────

  Future<void> _onForgotPassword(AppLocalizations l10n) async {
    _log('_onForgotPassword', 'Abriendo diálogo de recuperación...');
    final dialogController =
        TextEditingController(text: _emailController.text.trim());

    String? targetEmail;
    try {
      targetEmail = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1A1A2E),
          title: Text(l10n.forgotPassword,
              style: const TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Te enviaremos un enlace para restablecer tu contraseña.',
                  style: TextStyle(color: Colors.grey[400], fontSize: 13)),
              const SizedBox(height: 16),
              TextField(
                controller: dialogController,
                keyboardType: TextInputType.emailAddress,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: l10n.email,
                  labelStyle: const TextStyle(color: Colors.grey),
                  prefixIcon: const Icon(Icons.email_outlined,
                      color: Color(0xFF00D4FF)),
                  filled: true,
                  fillColor: const Color(0xFF2A2A3E),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: Text(l10n.cancel)),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, dialogController.text.trim()),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00D4FF),
                  foregroundColor: Colors.black),
              child: Text(l10n.accept),
            ),
          ],
        ),
      );
    } finally {
      dialogController.dispose();
    }

    if (targetEmail == null || targetEmail.isEmpty) {
      _log('_onForgotPassword', 'Flujo cancelado o correo vacío.');
      return;
    }

    _log('_onForgotPassword', 'Solicitando enlace para: $targetEmail');
    setState(() => _isLocalProcessing = true);

    try {
      final ok = await _auth.requestPasswordReset(targetEmail);
      if (!mounted) return;

      if (ok) {
        _showSuccessSnackBar(
            'Te enviamos un enlace a $targetEmail. Revisa tu correo.');
      } else {
        _showErrorSnackBar(
            'No se pudo enviar el email. Verifica la dirección.');
      }
    } catch (e) {
      if (mounted) _showErrorSnackBar('Error: $e');
    } finally {
      if (mounted) setState(() => _isLocalProcessing = false);
    }
  }

  // ─── SNACKBARS Y URLS ──────────────────────────────────────────────────────

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    _log('_showErrorSnackBar', 'Mostrando error: $message');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(child: Text(message))
          ]),
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
          content: Row(children: [
            const Icon(Icons.check_circle_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(child: Text(message))
          ]),
          backgroundColor: Colors.green.shade700,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
  }

  Future<void> _openUrl(String url) async {
    try {
      _log('_openUrl', 'Abriendo enlace: $url');
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) _showErrorSnackBar('No se pudo abrir el enlace legal.');
      }
    } catch (e) {
      if (mounted) _showErrorSnackBar('Error al abrir el enlace: $e');
    }
  }

  // ─── BUILD ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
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
                      _buildOAuthDivider(),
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

  // ─── WIDGETS ───────────────────────────────────────────────────────────────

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
                end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(28),
          ),
          child: const Center(
              child: Icon(Icons.play_arrow_rounded,
                  size: 60, color: Colors.white)),
        ),
        const SizedBox(height: 12),
        const Text('VIDEITOS',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                letterSpacing: 3.0,
                color: Color(0xFF00D4FF))),
      ],
    );
  }

  Widget _buildTitle(AppLocalizations l10n) {
    return Column(
      children: [
        Text(_isLogin ? l10n.loginTitle : l10n.registerTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Colors.white)),
        const SizedBox(height: 4),
        Text(_isLogin ? l10n.loginSubtitle : l10n.registerSubtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.grey, fontSize: 14)),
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
          label: l10n.email, icon: Icons.email_outlined, hint: 'tu@email.com'),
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
              color: Colors.grey),
          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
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
      onFieldSubmitted: (_) => _submit(l10n),
      style: const TextStyle(color: Colors.white),
      decoration: _buildInputDecoration(
        label: l10n.passwordConfirm,
        icon: Icons.lock_reset_rounded,
        hint: '••••••••',
        suffix: IconButton(
          icon: Icon(
              _obscureConfirmPassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              color: Colors.grey),
          onPressed: () => setState(
              () => _obscureConfirmPassword = !_obscureConfirmPassword),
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
              ? (value) => setState(() => _rememberMe = value ?? true)
              : null,
          activeColor: const Color(0xFF00D4FF),
          checkColor: Colors.black,
        ),
        Text(l10n.rememberMe,
            style: const TextStyle(color: Colors.white70, fontSize: 14)),
        const Spacer(),
        TextButton(
          onPressed: _isLoading ? null : () => _onForgotPassword(l10n),
          child: Text(l10n.forgotPassword,
              style: const TextStyle(color: Color(0xFF00D4FF), fontSize: 13)),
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
          border: Border.all(color: Colors.red.withValues(alpha: 0.3))),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 20),
          const SizedBox(width: 12),
          // [LOG FORENSE] Eliminado el operador '!' para evitar warning de null safety.
          Expanded(
              child: Text(_errorMessage ?? 'Error desconocido',
                  style: const TextStyle(color: Colors.red, fontSize: 14))),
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
                    color: Colors.black, strokeWidth: 2.5))
            : Text(_isLogin ? l10n.loginButton : l10n.registerButton,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0)),
      ),
    );
  }

  Widget _buildOAuthDivider() {
    return Row(
      children: [
        const Expanded(child: Divider(color: Colors.white24, thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Text('O continúa con',
              style: TextStyle(color: Colors.grey[500], fontSize: 13)),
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
          errorBuilder: (context, error, stackTrace) =>
              const Icon(Icons.g_mobiledata, color: Colors.black, size: 30),
        ),
        label: const Text('Continuar con Google',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          disabledBackgroundColor: Colors.white70,
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Colors.white24, width: 1)),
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
        label: const Text('Continuar con Apple',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.black54,
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Colors.white24, width: 1)),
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
            Text(_isLogin ? l10n.noAccount : l10n.hasAccount,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w400)),
            Text(_isLogin ? l10n.registerHere : l10n.loginHere,
                style: const TextStyle(
                    color: Color(0xFF00D4FF),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.underline)),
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
          child: Text(l10n.termsAndConditions,
              style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ),
        const Text(' • ', style: TextStyle(color: Colors.grey, fontSize: 12)),
        TextButton(
          // LOG DE DEPURACIÓN: CORREGIDO el nombre del archivo (antes privacy-policy.html, ahora privacy.html)
          onPressed: _isLoading
              ? null
              : () => _openUrl('https://videitosapp.cl/privacy.html'),
          child: Text(l10n.privacyPolicy,
              style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ),
      ],
    );
  }

  InputDecoration _buildInputDecoration(
      {required String label,
      required IconData icon,
      String? hint,
      Widget? suffix}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(
          color: Colors.grey, fontSize: 14, fontWeight: FontWeight.w500),
      hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
      prefixIcon: Icon(icon, color: const Color(0xFF00D4FF), size: 22),
      suffixIcon: suffix,
      filled: true,
      fillColor: const Color(0xFF1A1A2E),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.white12)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF00D4FF), width: 2)),
      errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent)),
      focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent, width: 2)),
      errorStyle: const TextStyle(color: Colors.redAccent, fontSize: 12),
    );
  }
}
