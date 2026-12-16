import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// Bridges Android WebView `<input type="file">` (`onShowFileChooser`) to the
/// native SAF document/photo picker in `MainActivity.kt` so 中青二课 proof
/// material uploads and other web file inputs work cleanly with zero extra plugins.
class ShuichiWebFilePicker {
  static const MethodChannel _channel =
      MethodChannel('cn.edu.hbwe.shuichi/launcher');

  static Future<void> attachTo(WebViewController controller) async {
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setOnShowFileSelector((params) async {
        try {
          final picked = await _channel.invokeListMethod<String>(
            'pickWebViewFiles',
            {
              'acceptTypes': params.acceptTypes,
              'allowMultiple': params.mode == FileSelectorMode.openMultiple,
            },
          );
          return picked ?? const <String>[];
        } catch (_) {
          return const <String>[];
        }
      });
    }
  }
}

/// Shared, loop-proof WebView back-navigation & link-handling guard used by
/// ALL embedded web screens (教务原版网页 / 中青二课 / 四六级官网):
/// - Rewrites `window.open` / `target="_blank"` so detail pages open in-place
/// - Intercepts system Back & AppBar `←`: goes back inside webpage first,
///   automatically escapes redirect/SPA back-loops (never traps the user!)
/// - Top-left `←` + `×` dual controls allow either step-back or 1-tap exit.
class ShuichiWebBackGuard {
  DateTime? _lastBackAt;
  String _lastBackUrl = '';

  static String normalizeUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return raw.trim();
    final filteredQuery = Map<String, String>.from(uri.queryParameters)
      ..remove('_t')
      ..remove('time')
      ..remove('t');
    return uri
        .replace(
          queryParameters: filteredQuery.isEmpty ? null : filteredQuery,
        )
        .toString();
  }

  /// Injects in-place link handling so `window.open` & `target="_blank"` never drop.
  static Future<void> injectInPlaceLinkFix(WebViewController ctrl) async {
    try {
      await ctrl.runJavaScript(r'''
        (function() {
          if (window.__shuichiLinkFixed) return;
          window.__shuichiLinkFixed = true;
          window.open = function(u) {
            if (u) { window.location.href = u; }
            return window;
          };
          function stripBlank() {
            document.querySelectorAll('a[target="_blank"]').forEach(function(a) {
              a.removeAttribute('target');
            });
          }
          stripBlank();
          if (window.MutationObserver && document.body) {
            new MutationObserver(stripBlank).observe(document.body, {
              childList: true,
              subtree: true
            });
          }
        })();
      ''');
    } catch (_) {}
  }

  /// Executes smart back navigation:
  /// 1) If [forceExit] is true (e.g. trapped on CAS), pops back to App immediately.
  /// 2) If [tryCloseInnerModal] closes an in-page dialog/tab, stays on page.
  /// 3) If `canGoBack()` is true and not caught in a redirect bounce loop, calls `goBack()`.
  ///    Detects instant redirect bounces and pops cleanly instead of trapping the user.
  /// 4) Otherwise pops cleanly back to 水池.
  Future<void> handleBack({
    required BuildContext context,
    required WebViewController? controller,
    required String currentUrl,
    bool forceExit = false,
    Future<bool> Function()? tryCloseInnerModal,
    Future<void> Function()? onNavUpdated,
    VoidCallback? onPop,
  }) async {
    void exitAppPage() {
      if (onPop != null) {
        onPop();
      } else if (context.mounted) {
        Navigator.of(context).pop();
      }
    }

    if (forceExit || controller == null) {
      exitAppPage();
      return;
    }

    if (tryCloseInnerModal != null) {
      try {
        if (await tryCloseInnerModal()) {
          await onNavUpdated?.call();
          return;
        }
      } catch (_) {}
    }

    final liveUrl = await controller.currentUrl() ?? currentUrl;
    final normCurrent = normalizeUrl(liveUrl);
    final now = DateTime.now();

    // Redirect-bounce protection: if the previous back press < 1.5s ago landed back
    // on the exact same URL, escape straight back to 水池 instead of looping forever.
    if (_lastBackAt != null &&
        now.difference(_lastBackAt!).inMilliseconds < 1500 &&
        _lastBackUrl == normCurrent) {
      _lastBackAt = null;
      _lastBackUrl = '';
      exitAppPage();
      return;
    }

    if (await controller.canGoBack()) {
      _lastBackAt = now;
      _lastBackUrl = normCurrent;
      await controller.goBack();
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!context.mounted) return;
      final afterUrl = normalizeUrl(await controller.currentUrl() ?? '');
      if (afterUrl == normCurrent && !(await controller.canGoBack())) {
        exitAppPage();
        return;
      }
      await onNavUpdated?.call();
      return;
    }

    exitAppPage();
  }
}

/// Consistent WeChat-style AppBar leading (`←` smart back + `×` instant close).
class ShuichiWebLeading extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onClose;
  final bool showClose;

  const ShuichiWebLeading({
    super.key,
    required this.onBack,
    required this.onClose,
    required this.showClose,
  });

  static double widthFor({required bool showClose}) => showClose ? 88 : 48;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '返回',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: onBack,
        ),
        if (showClose)
          IconButton(
            tooltip: '关闭',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 21),
            onPressed: onClose,
          ),
      ],
    );
  }
}

/// Unified minimalist bottom browser navigation bar shared by all embedded WebViews.
class ShuichiWebBottomBar extends StatelessWidget {
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onHome;
  final VoidCallback? onRefresh;
  final String? homeTooltip;
  final Widget? trailingAction;

  const ShuichiWebBottomBar({
    super.key,
    required this.canGoBack,
    required this.canGoForward,
    required this.onBack,
    required this.onForward,
    required this.onHome,
    required this.onRefresh,
    this.homeTooltip,
    this.trailingAction,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
            top: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            IconButton(
              tooltip: '后退',
              onPressed: canGoBack ? onBack : null,
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            ),
            IconButton(
              tooltip: '前进',
              onPressed: canGoForward ? onForward : null,
              icon: const Icon(Icons.arrow_forward_ios_rounded, size: 18),
            ),
            IconButton(
              tooltip: homeTooltip ?? '首页',
              onPressed: onHome,
              icon: const Icon(Icons.home_outlined, size: 21),
            ),
            IconButton(
              tooltip: '刷新',
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 20),
            ),
            ?trailingAction,
          ],
        ),
      ),
    );
  }
}
