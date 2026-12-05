// lib/screens/profile_screen.dart
// Perfil de usuario — Videitos App
// Logs estructurados por etapa, manejo seguro de async/BuildContext,
// compatibilidad con APIs modernas de share_plus y respaldo i18n a futuro.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../providers/auth_provider.dart';
import '../services/pocketbase_service.dart';
import '../l10n/app_localizations.dart';
import 'login_screen.dart';
import 'user_videos_screen.dart';
import 'report_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final PocketBaseService _pb = PocketBaseService();
  String _appVersion = '';
  bool _isSigningOut = false;

  // ─── URLS OFICIALES DE PRODUCCIÓN ──────────────────────────────────────────
  static const String _urlTerminos = 'https://videitosapp.cl/terms.html';
  static const String _urlPoliticas =
      'https://videitosapp.cl/privacy-policy.html';
  static const String _urlBorradoDatos =
      'https://videitosapp.cl/eliminar-cuenta.html';
  static const String _urlReporteProblemas =
      'https://forms.gle/JmVaP7aTNJ2mbnMr6';
  static const String _urlDescargaApp = 'https://videitosapp.cl';

  // ─── LOGS ESTRUCTURADOS ────────────────────────────────────────────────────
  void _log(String step, String message) {
    debugPrint('👤 [ProfileScreen][$step] $message');
  }

  void _logWarn(String step, String message) {
    debugPrint('⚠️ [ProfileScreen][$step] $message');
  }

  void _logError(String step, String message,
      [Object? error, StackTrace? stack]) {
    debugPrint('❌ [ProfileScreen][$step] $message');
    if (error != null) debugPrint('   → error: $error');
    if (stack != null) debugPrint('   → stack: $stack');
  }

  // ─── HELPERS I18N (PREPARADO PARA FUTURAS CLAVES .ARB) ─────────────────────
  String _cancelLabel(AppLocalizations? l10n) => l10n?.cancel ?? 'Cancelar';
  String _acceptLabel(AppLocalizations? l10n) => l10n?.accept ?? 'Aceptar';
  String _logoutLabel(AppLocalizations? l10n) => 'Cerrar sesión';

  // ─── INICIALIZACIÓN Y CARGA DE VERSIÓN ─────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _log('initState', 'Iniciando ProfileScreen...');
    _cargarVersionApp();
  }

  Future<void> _cargarVersionApp() async {
    _log('_cargarVersionApp',
        '[Paso 1/2] Consultando PackageInfo.fromPlatform()...');
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) {
        _logWarn(
            '_cargarVersionApp', 'Widget desmontado antes de aplicar versión.');
        return;
      }
      final formattedVersion =
          '${packageInfo.version} (${packageInfo.buildNumber})';
      setState(() => _appVersion = formattedVersion);
      _log('_cargarVersionApp', '[Paso 2/2] ✅ Versión cargada: $_appVersion');
    } catch (e, stack) {
      _logError('_cargarVersionApp',
          '[Paso 2/2] Error al consultar PackageInfo.', e, stack);
      if (mounted) {
        setState(() => _appVersion = '1.0.0');
      }
    }
  }

  @override
  void dispose() {
    _log('dispose', 'Liberando recursos de ProfileScreen.');
    super.dispose();
  }

  // ─── GETTERS DE USUARIO ────────────────────────────────────────────────────
  Map<String, dynamic>? get _currentUser => _pb.currentUser?.data;

  String get _userEmail {
    final email = _currentUser?['email'] as String?;
    return (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : 'Usuario';
  }

  String get _displayName {
    final name = _currentUser?['name'] as String?;
    if (name != null && name.trim().isNotEmpty) return name.trim();
    return _userEmail;
  }

  // ─── NAVEGACIÓN Y ENLACES EXTERNOS ─────────────────────────────────────────
  Future<void> _abrirEnlaceWeb(String urlString, BuildContext context) async {
    _log('_abrirEnlaceWeb', '[Paso 1/3] Parseando URI: $urlString');
    final Uri? url = Uri.tryParse(urlString);
    if (url == null || !url.hasScheme) {
      _logError('_abrirEnlaceWeb', '[Paso 1/3] URI inválida: $urlString');
      if (context.mounted) {
        _showSnackBar(context, 'Enlace no válido: $urlString', isError: true);
      }
      return;
    }

    try {
      _log('_abrirEnlaceWeb', '[Paso 2/3] Verificando canLaunchUrl...');
      final canOpen = await canLaunchUrl(url);
      if (!canOpen) {
        throw StateError(
            'El sistema no reportó aplicación capaz de abrir: $urlString');
      }

      _log('_abrirEnlaceWeb', '[Paso 3/3] Lanzando navegador externo...');
      final launched =
          await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!launched) {
        throw StateError('launchUrl devolvió false para: $urlString');
      }
      _log('_abrirEnlaceWeb', '[Paso 3/3] ✅ Enlace abierto correctamente.');
    } catch (e, stack) {
      _logError('_abrirEnlaceWeb', 'Fallo al abrir enlace externo: $urlString',
          e, stack);
      if (context.mounted) {
        _showSnackBar(
          context,
          'No se pudo abrir el enlace: $urlString',
          isError: true,
        );
      }
    }
  }

  // ─── DIÁLOGO DE CONFIRMACIÓN ───────────────────────────────────────────────
  Future<bool> _mostrarDialogoConfirmacion(
    BuildContext context, {
    required String titulo,
    required String mensaje,
    String? botonConfirmar,
    Color? colorConfirmar,
  }) async {
    _log('_mostrarDialogoConfirmacion', 'Mostrando diálogo: "$titulo"');
    final l10n = AppLocalizations.of(context);
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A2E),
        title: Text(titulo, style: const TextStyle(color: Colors.white)),
        content: Text(mensaje, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () {
              _log('_mostrarDialogoConfirmacion', 'Usuario canceló diálogo.');
              Navigator.of(dialogContext).pop(false);
            },
            child: Text(_cancelLabel(l10n)),
          ),
          ElevatedButton(
            onPressed: () {
              _log('_mostrarDialogoConfirmacion', 'Usuario confirmó diálogo.');
              Navigator.of(dialogContext).pop(true);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: colorConfirmar ?? Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text(botonConfirmar ?? _acceptLabel(l10n)),
          ),
        ],
      ),
    );
    final accepted = result ?? false;
    _log('_mostrarDialogoConfirmacion',
        'Resultado final del diálogo: $accepted');
    return accepted;
  }

  // ─── CERRAR SESIÓN ─────────────────────────────────────────────────────────
  Future<void> _cerrarSesion(BuildContext context) async {
    if (_isSigningOut) {
      _logWarn('_cerrarSesion',
          'Cierre de sesión ya en progreso; ignorando duplicado.');
      return;
    }

    _log('_cerrarSesion', '[Paso 1/4] Solicitando confirmación al usuario...');
    final l10n = AppLocalizations.of(context);
    final labelLogout = _logoutLabel(l10n);

    final confirmado = await _mostrarDialogoConfirmacion(
      context,
      titulo: labelLogout,
      mensaje: '¿Estás seguro de que deseas cerrar sesión?',
      botonConfirmar: labelLogout,
      colorConfirmar: Colors.red,
    );

    if (!confirmado) {
      _log('_cerrarSesion',
          '[Paso 1/4] Cierre de sesión cancelado por el usuario.');
      return;
    }

    if (!context.mounted) {
      _logWarn('_cerrarSesion', 'Contexto no montado tras confirmación.');
      return;
    }

    setState(() => _isSigningOut = true);
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final navigator = Navigator.of(context);

    try {
      _log('_cerrarSesion',
          '[Paso 2/4] Cerrando sesión en PocketBaseService...');
      _pb.logout();

      _log('_cerrarSesion', '[Paso 3/4] Limpiando estado en AuthProvider...');
      auth.logout();

      if (!mounted) {
        _logWarn(
            '_cerrarSesion', 'Estado desmontado tras limpiar AuthProvider.');
        return;
      }

      _log('_cerrarSesion',
          '[Paso 4/4] Redirigiendo a LoginScreen y limpiando pila...');
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );

      if (context.mounted) {
        _showSnackBar(context, 'Sesión cerrada con éxito', isError: false);
      }
      _log('_cerrarSesion', '[Paso 4/4] ✅ Sesión cerrada correctamente.');
    } catch (e, stack) {
      _logError(
          '_cerrarSesion', 'Error durante el cierre de sesión.', e, stack);
      if (context.mounted) {
        _showSnackBar(
          context,
          'Error al cerrar sesión. Intenta nuevamente.',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
  }

  // ─── SNACKBARS ─────────────────────────────────────────────────────────────
  void _showSnackBar(
    BuildContext context,
    String message, {
    required bool isError,
  }) {
    if (!context.mounted) return;
    _log('_showSnackBar', '(${isError ? "ERROR" : "INFO"}) $message');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.check_circle_outline,
                color: Colors.white,
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          backgroundColor:
              isError ? Colors.red.shade700 : Colors.green.shade700,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          duration: const Duration(seconds: 4),
        ),
      );
  }

  // ─── COMPARTIR PERFIL ──────────────────────────────────────────────────────
  Future<void> _compartirPerfil() async {
    _log('_compartirPerfil',
        '[Paso 1/2] Preparando contenido para compartir...');
    try {
      final mensaje = '📱 Videitos App\n'
          '👤 Usuario: $_userEmail\n\n'
          '¡Mira mis videos en Videitos! '
          'Descarga la app: $_urlDescargaApp';

      _log('_compartirPerfil',
          '[Paso 2/2] Invocando SharePlus.instance.share...');
      await SharePlus.instance.share(
        ShareParams(
          text: mensaje,
          subject: 'Mi perfil en Videitos',
        ),
      );
      _log('_compartirPerfil', '[Paso 2/2] ✅ Acción de compartir completada.');
    } catch (e, stack) {
      _logError('_compartirPerfil', 'Error al compartir perfil.', e, stack);
      if (mounted) {
        _showSnackBar(
          context,
          'No se pudo abrir el menú para compartir.',
          isError: true,
        );
      }
    }
  }

  // ─── BUILD PRINCIPAL ───────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    if (!auth.isAuthenticated) {
      _log('build', 'Usuario no autenticado; mostrando pantalla de acceso.');
      return _buildLoginRequiredScreen(context);
    }

    _log('build',
        'Reconstruyendo UI del perfil | userId=${auth.currentUser?.id}');

    return Scaffold(
      appBar: AppBar(
        title:
            const Text('Perfil', style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: 'Compartir perfil',
            onPressed: _compartirPerfil,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        child: Column(
          children: [
            const SizedBox(height: 24),
            _buildProfileHeader(),
            const SizedBox(height: 32),
            _buildOptionsList(context),
            const SizedBox(height: 24),
            _buildVersionFooter(),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  // ─── WIDGETS DE UI ─────────────────────────────────────────────────────────
  Widget _buildProfileHeader() {
    final email = _userEmail;
    final displayName = _displayName;
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF00D4FF).withValues(alpha: 0.12),
            const Color(0xFF7B2FBE).withValues(alpha: 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 48,
            backgroundColor: const Color(0xFF00D4FF),
            child: Text(
              initial,
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            displayName,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          if (email != 'Usuario')
            Text(
              email,
              style: const TextStyle(color: Colors.grey, fontSize: 14),
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
  }

  Widget _buildOptionsList(BuildContext context) {
    return Card(
      elevation: 2,
      color: const Color(0xFF1A1A2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _buildOptionTile(
            icon: Icons.video_library_outlined,
            iconColor: const Color(0xFF00D4FF),
            title: 'Mis Videos',
            subtitle: 'Gestiona y reproduce tus videos subidos',
            onTap: () {
              _log('_buildOptionsList', 'Navegando a UserVideosScreen...');
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UserVideosScreen()),
              );
            },
          ),
          _divider(),
          _buildOptionTile(
            icon: Icons.flag_outlined,
            iconColor: Colors.orangeAccent,
            title: 'Reportar un problema',
            onTap: () {
              _log('_buildOptionsList', 'Navegando a ReportScreen...');
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReportScreen()),
              );
            },
          ),
          _divider(),
          _buildOptionTile(
            icon: Icons.gavel_outlined,
            iconColor: Colors.green,
            title: 'Términos y Condiciones',
            subtitle: 'Plataforma exclusiva para mayores de 18 años',
            trailing: const Icon(Icons.open_in_browser_outlined, size: 20),
            onTap: () => _abrirEnlaceWeb(_urlTerminos, context),
          ),
          _divider(),
          _buildOptionTile(
            icon: Icons.privacy_tip_outlined,
            iconColor: Colors.green,
            title: 'Política de Privacidad',
            trailing: const Icon(Icons.open_in_browser_outlined, size: 20),
            onTap: () => _abrirEnlaceWeb(_urlPoliticas, context),
          ),
          _divider(),
          _buildOptionTile(
            icon: Icons.delete_forever_outlined,
            iconColor: Colors.grey,
            title: 'Eliminar cuenta y datos asociados',
            subtitle: 'Eliminación permanente de todos tus datos',
            trailing: const Icon(
              Icons.open_in_browser_outlined,
              size: 20,
              color: Colors.grey,
            ),
            onTap: () => _abrirEnlaceWeb(_urlBorradoDatos, context),
          ),
          _divider(),
          _buildOptionTile(
            icon: Icons.help_outline,
            iconColor: Colors.purple,
            title: 'Centro de ayuda',
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _abrirEnlaceWeb(_urlReporteProblemas, context),
          ),
          _divider(),
          _buildOptionTile(
            icon: Icons.logout,
            iconColor: Colors.red,
            title: _isSigningOut ? 'Cerrando sesión...' : 'Cerrar sesión',
            titleStyle: const TextStyle(
              color: Colors.red,
              fontWeight: FontWeight.bold,
            ),
            onTap: _isSigningOut ? null : () => _cerrarSesion(context),
          ),
        ],
      ),
    );
  }

  Widget _buildOptionTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    Widget? trailing,
    TextStyle? titleStyle,
    VoidCallback? onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: iconColor, size: 24),
      title: Text(
        title,
        style: titleStyle ?? const TextStyle(color: Colors.white),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            )
          : null,
      trailing: trailing ?? const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      minLeadingWidth: 32,
    );
  }

  Widget _divider() => const Divider(
        height: 1,
        thickness: 0.5,
        indent: 16,
        endIndent: 16,
        color: Colors.white12,
      );

  Widget _buildVersionFooter() {
    final versionText =
        _appVersion.isNotEmpty ? 'Versión $_appVersion' : 'Cargando versión...';
    return Center(
      child: Text(
        versionText,
        style: const TextStyle(color: Colors.grey, fontSize: 12),
      ),
    );
  }

  Widget _buildLoginRequiredScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title:
            const Text('Perfil', style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline, size: 80, color: Colors.grey),
              const SizedBox(height: 16),
              const Text(
                'Inicia sesión para ver tu perfil',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Accede a tu cuenta para gestionar tus videos y preferencias',
                style: TextStyle(color: Colors.grey),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: () {
                  _log('_buildLoginRequiredScreen',
                      'Navegando a LoginScreen...');
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                  );
                },
                icon: const Icon(Icons.login),
                label: const Text('Iniciar sesión'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF00D4FF),
                  foregroundColor: Colors.black,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
