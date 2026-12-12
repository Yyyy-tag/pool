import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/app_theme.dart';
import 'core/constants.dart';
import 'state/app_controller.dart';
import 'ui/liquid_glass/liquid_glass.dart';
import 'ui/screens/login_screen.dart';
import 'ui/screens/main_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Lock orientation to portrait even when system auto-rotate is enabled
  unawaited(
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]),
  );
  // Full-bleed edge-to-edge transparent system bars for floating Liquid Glass chrome
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  // Non-blocking GPU shader warmup for Impeller Liquid Glass optical refraction
  unawaited(LiquidGlassShaders.warmUp());
  // Keep decoded image RAM bounded so large calendars / CET reports never trigger GC jank
  final imgCache = PaintingBinding.instance.imageCache;
  imgCache.maximumSize = 60;
  imgCache.maximumSizeBytes = 36 << 20;
  runApp(const HbweJwxtApp());
}

class HbweJwxtApp extends StatefulWidget {
  final AppController? controller;

  const HbweJwxtApp({super.key, this.controller});

  @override
  State<HbweJwxtApp> createState() => _HbweJwxtAppState();
}

class _HbweJwxtAppState extends State<HbweJwxtApp> {
  static final ThemeData _lightTheme = AppTheme.light();
  static final ThemeData _darkTheme = AppTheme.dark();

  late final AppController _controller;
  late bool _initializing;
  late bool _isAuthenticated;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? AppController();
    _initializing = _controller.initializing;
    _isAuthenticated = _controller.isAuthenticated;
    _controller.addListener(_onAuthStageChanged);
    _controller.bootstrap();
  }

  void _onAuthStageChanged() {
    if (!mounted) return;
    final nextInit = _controller.initializing;
    final nextAuth = _controller.isAuthenticated;
    // Only rebuild the root route when switching between Splash / Login / MainShell;
    // normal data updates never rebuild MainShell from the top of the tree.
    if (nextInit != _initializing || nextAuth != _isAuthenticated) {
      setState(() {
        _initializing = nextInit;
        _isAuthenticated = nextAuth;
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onAuthStageChanged);
    if (widget.controller == null) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget home;
    if (_initializing) {
      home = const _SplashLoadingView();
    } else if (!_isAuthenticated) {
      home = ListenableBuilder(
        listenable: _controller,
        builder: (_, _) => LoginScreen(controller: _controller),
      );
    } else {
      home = MainShell(controller: _controller);
    }

    return MaterialApp(
      title: JwxtConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: ThemeMode.light,
      home: home,
    );
  }
}

class _SplashLoadingView extends StatelessWidget {
  const _SplashLoadingView();

  @override
  Widget build(BuildContext context) {
    // Matches Android launch_background cleanly with zero spinner flash on cold start
    return const Scaffold(
      backgroundColor: AppTheme.surfaceBg,
      body: SizedBox.shrink(),
    );
  }
}
