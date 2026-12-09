// lib/main.dart
// Versión Definitiva — Arquitectura resiliente con Deep Links, Firebase, AdMob y Auth.
// Libre de warnings y con logs forenses estandarizados.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:app_links/app_links.dart';

import 'app.dart';
import 'l10n/app_localizations.dart';
import 'providers/auth_provider.dart';
import 'services/ad_consent_service.dart';
import 'services/api_service.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  debugPrint(
      '================================================================');
  debugPrint('🚀 [BOOT] Iniciando Videitos App...');
  debugPrint(
      '================================================================');

  try {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
    debugPrint('🩺 [Main] Orientación y UI configuradas correctamente.');
  } catch (e) {
    debugPrint('⚠️ [Main][SystemChrome] Error: $e');
  }

  runApp(const AppBootstrap());
}

class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  Object? _fatalError;
  late AuthProvider _authProvider;
  late PackageInfo _packageInfo;
  bool _isServerConfigured = false;

  late AppLinks _appLinks;
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initDeepLinks();
    _initializeApp();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initDeepLinks() async {
    _appLinks = AppLinks();
    _linkSubscription = _appLinks.uriLinkStream.listen((Uri uri) {
      _handleDeepLink(uri);
    },
        onError: (err) =>
            debugPrint('❌ [Main][DeepLink] Error en stream: $err'));

    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) _handleDeepLink(initialUri);
    } catch (e) {
      debugPrint('⚠️ [Main][DeepLink] Error obteniendo link inicial: $e');
    }
  }

  void _handleDeepLink(Uri uri) {
    debugPrint('🔗 [Main][DeepLink] URI entrante: $uri');
    if (uri.scheme == 'cl.videitos.app' && uri.host == 'auth-callback') {
      debugPrint('✅ [Main][DeepLink] Callback OAuth válido detectado.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      debugPrint('📱 [Main][Lifecycle] App reanudada.');
    }
  }

  Future<void> _initializeApp() async {
    final stopwatch = Stopwatch()..start();
    try {
      debugPrint('🔥 [Main][init] Inicializando Firebase...');
      await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform);
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);

      debugPrint('🛡️ [Main][init] UMP y AdMob...');
      await AdConsentService.requestConsentAndInitialize(
        onInitializationComplete: () async {
          await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
        },
        enableDebugInEea: false,
      ).timeout(const Duration(seconds: 5), onTimeout: () {
        debugPrint('⏱️ [Main][init] Timeout en UMP. Continuando...');
        return;
      });

      debugPrint('🔧 [Main][init] PocketBase...');
      try {
        _isServerConfigured = await ApiService.instance
            .init()
            .timeout(const Duration(seconds: 10), onTimeout: () => false);
      } catch (e) {
        debugPrint('❌ [Main][init] Error conectando ApiService: $e');
      }

      debugPrint('🔐 [Main][init] AuthProvider...');
      _authProvider = AuthProvider();
      try {
        await _authProvider
            .checkAuthStatus()
            .timeout(const Duration(seconds: 5), onTimeout: () {});
      } catch (e) {
        debugPrint('⚠️ [Main][init] Error verificando sesión: $e');
      }

      debugPrint('📦 [Main][init] PackageInfo...');
      try {
        _packageInfo = await PackageInfo.fromPlatform();
      } catch (e) {
        debugPrint('⚠️ [Main][init] PackageInfo falló. Usando respaldo.');
        _packageInfo = PackageInfo(
          appName: 'Videitos App',
          packageName: 'cl.videitos.app',
          version: '7.0.4',
          buildNumber: '1000006',
        );
      }

      stopwatch.stop();
      debugPrint(
          '🚀 [Main][init] ✅ Arranque en ${stopwatch.elapsedMilliseconds}ms.');
      if (mounted) setState(() => _isLoading = false);
    } catch (error, stackTrace) {
      // [LOG FORENSE] Ahora SÍ usamos el stackTrace para depurar el error.
      stopwatch.stop();
      debugPrint('💥 [Main][FATAL ERROR] $error');
      debugPrintStack(stackTrace: stackTrace);

      if (mounted) {
        setState(() {
          _fatalError = error;
          _isLoading = false;
        });
      }
    }
  }

  void _retry() {
    debugPrint('🔄 [Main] Reintentando inicialización...');
    setState(() {
      _isLoading = true;
      _fatalError = null;
    });
    _initializeApp();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const LoadingApp();
    if (_fatalError != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: ErrorScreen(error: _fatalError!, onRetry: _retry),
      );
    }

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: _authProvider),
        Provider<PackageInfo>.value(value: _packageInfo),
        Provider<bool>.value(value: _isServerConfigured),
      ],
      child: const MyApp(),
    );
  }
}

// ─── WIDGETS RESTAURADOS ─────────────────────────────────────────────────────

class LoadingApp extends StatelessWidget {
  const LoadingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        backgroundColor: const Color(0xFF1A1A2E),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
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
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Center(
                    child: Icon(Icons.play_arrow_rounded,
                        size: 60, color: Colors.white)),
              ),
              const SizedBox(height: 32),
              const CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00D4FF)),
                  strokeWidth: 3),
              const SizedBox(height: 24),
              const Text('Videitos App',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }
}

class ErrorScreen extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const ErrorScreen({super.key, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline_rounded,
                  size: 80, color: Colors.redAccent),
              const SizedBox(height: 24),
              const Text('Error al iniciar',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text(error.toString(),
                  style:
                      const TextStyle(color: Colors.orangeAccent, fontSize: 14),
                  textAlign: TextAlign.center),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reintentar'),
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF00D4FF),
                    foregroundColor: Colors.black),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final isServerConfigured = Provider.of<bool>(context);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Videitos App',
      navigatorObservers: [
        FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance)
      ],
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
            primary: Color(0xFF00D4FF),
            secondary: Color(0xFF7B2FBE),
            surface: Color(0xFF1A1A2E)),
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: App(isServerConfigured: isServerConfigured),
    );
  }
}
