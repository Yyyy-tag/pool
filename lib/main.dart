import 'package:flutter/material.dart';

import 'core/app_theme.dart';
import 'core/constants.dart';
import 'state/app_controller.dart';
import 'ui/screens/login_screen.dart';
import 'ui/screens/main_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
  late final AppController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? AppController();
    _controller.bootstrap();
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: JwxtConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.light,
      home: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          if (_controller.initializing) {
            return const _SplashLoadingView();
          }
          if (!_controller.isAuthenticated) {
            return LoginScreen(controller: _controller);
          }
          return MainShell(controller: _controller);
        },
      ),
    );
  }
}

class _SplashLoadingView extends StatelessWidget {
  const _SplashLoadingView();

  @override
  Widget build(BuildContext context) {
    // Matches Android launch_background (#F4F7FB) cleanly with zero spinner flash on cold start
    return const Scaffold(
      backgroundColor: AppTheme.surfaceBg,
      body: SizedBox.shrink(),
    );
  }
}
