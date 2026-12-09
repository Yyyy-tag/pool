import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

const _oiiaChannel = MethodChannel('cn.edu.hbwe.shuichi/oiia');

/// Decodes and caches the 84-frame transparent OIIA cat sprite sheet once in GPU VRAM.
class _OiiaSpriteLoader {
  static const String sheetAsset = 'assets/easter_egg/oiia_sheet.webp';
  static const int cols = 10;
  static const double framePx = 192.0;
  static const int totalFrames = 84;
  static const int spinFrameCount = 45; // frames 0..44 spinning
  static const int idleFrame = 45; // frames 45..83 standing still
  static const double fps = 30.0;

  static ui.Image? _cached;
  static Future<ui.Image?>? _loading;

  static Future<ui.Image?> load() {
    if (_cached != null) return Future.value(_cached);
    return _loading ??= _decode();
  }

  static Future<ui.Image?> _decode() async {
    try {
      final data = await rootBundle.load(sheetAsset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      _cached = frame.image;
      return _cached;
    } catch (_) {
      _loading = null;
      return null;
    }
  }
}

/// Playful transparent OIIA spinning cat easter egg placed under "退出登录":
/// - Idle: standing still (frame 45)
/// - Tap: crisp haptic vibration + zero-latency "wu!" audio + plays spinning burst frames
///   with a bouncy spin pop; rapid taps fire "wu!" and spin continuously on every tap
/// - Long-press & drag: floats cleanly above the touch point (never obscured by finger!)
///   while looping the full transparent 30fps spinning animation + OIIA audio loop.
class OiiaCatEasterEgg extends StatefulWidget {
  final double size;

  const OiiaCatEasterEgg({super.key, this.size = 116});

  @override
  State<OiiaCatEasterEgg> createState() => _OiiaCatEasterEggState();
}

class _OiiaCatEasterEggState extends State<OiiaCatEasterEgg>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  ui.Image? _sheet;
  late final Ticker _ticker;

  int _currentFrame = _OiiaSpriteLoader.idleFrame;

  // Tap burst state (each tap plays 6 spinning frames = 200ms matching the 185ms "wu!" clip)
  static const int _tapBurstFrames = 6;
  static const double _tapBurstDurationMs = 200.0;
  bool _tapBurstActive = false;
  int _tapStartFrame = 0;
  double _tapBurstElapsedMs = 0.0;
  double _tapTiltDir = 1.0;
  DateTime? _lastTapAt;

  // Long-press drag & loop state
  bool _isDragging = false;
  double _loopElapsedMs = 0.0;
  int _lastLoopCycle = 0;
  Offset _dragGlobalPos = Offset.zero;
  OverlayEntry? _dragOverlay;

  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_onTick);
    _initAssets();
  }

  Future<void> _initAssets() async {
    unawaited(_safeInvoke('preload'));
    final img = await _OiiaSpriteLoader.load();
    if (mounted && img != null) {
      setState(() => _sheet = img);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _isDragging) {
      _endLongPressDrag();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _removeDragOverlay();
    if (_isDragging) {
      unawaited(_safeInvoke('stopLoop'));
    }
    _ticker.dispose();
    super.dispose();
  }

  Future<void> _safeInvoke(String method) async {
    try {
      await _oiiaChannel.invokeMethod<dynamic>(method);
    } catch (_) {
      if (method == 'playWu') {
        HapticFeedback.mediumImpact();
      } else if (method == 'startLoop') {
        HapticFeedback.heavyImpact();
      } else if (method == 'tickVibrate') {
        HapticFeedback.selectionClick();
      }
    }
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _stopTickerIfIdle() {
    if (!_isDragging && !_tapBurstActive && _ticker.isActive) {
      _ticker.stop();
      _lastTick = Duration.zero;
    }
  }

  void _onTick(Duration elapsed) {
    final dtMs = _lastTick == Duration.zero
        ? 16.67
        : (elapsed - _lastTick).inMicroseconds / 1000.0;
    _lastTick = elapsed;

    if (_isDragging) {
      _loopElapsedMs += dtMs;
      const loopDurationMs =
          (_OiiaSpriteLoader.totalFrames / _OiiaSpriteLoader.fps) * 1000.0;
      final cycle = (_loopElapsedMs / loopDurationMs).floor();
      if (cycle > _lastLoopCycle) {
        _lastLoopCycle = cycle;
        unawaited(_safeInvoke('tickVibrate'));
      }
      final frame = ((_loopElapsedMs * _OiiaSpriteLoader.fps) / 1000.0).floor() %
          _OiiaSpriteLoader.totalFrames;
      if (frame != _currentFrame) {
        _currentFrame = frame;
        _dragOverlay?.markNeedsBuild();
      }
      return;
    }

    if (_tapBurstActive) {
      _tapBurstElapsedMs += dtMs;
      if (_tapBurstElapsedMs >= _tapBurstDurationMs) {
        _tapBurstActive = false;
        _tapBurstElapsedMs = 0.0;
        _currentFrame = _OiiaSpriteLoader.idleFrame;
        _stopTickerIfIdle();
        if (mounted) setState(() {});
        return;
      }
      final step = ((_tapBurstElapsedMs * _OiiaSpriteLoader.fps) / 1000.0)
          .floor()
          .clamp(0, _tapBurstFrames - 1);
      final frame = (_tapStartFrame + step) % _OiiaSpriteLoader.spinFrameCount;
      if (mounted) {
        setState(() => _currentFrame = frame);
      }
    }
  }

  void _handleTap() {
    if (_isDragging) return;

    final now = DateTime.now();
    final isRapidCombo =
        _lastTapAt != null && now.difference(_lastTapAt!).inMilliseconds < 360;
    _lastTapAt = now;

    if (isRapidCombo) {
      _tapStartFrame =
          (_tapStartFrame + _tapBurstFrames) % _OiiaSpriteLoader.spinFrameCount;
      _tapTiltDir = -_tapTiltDir;
    } else {
      _tapStartFrame = 0;
      _tapTiltDir = 1.0;
    }

    _tapBurstActive = true;
    _tapBurstElapsedMs = 0.0;
    _currentFrame = _tapStartFrame;

    unawaited(_safeInvoke('playWu'));
    _ensureTickerRunning();
    if (mounted) setState(() {});
  }

  void _startLongPressDrag(LongPressStartDetails details) {
    if (_isDragging) return;
    _tapBurstActive = false;
    _isDragging = true;
    _loopElapsedMs = 0.0;
    _lastLoopCycle = 0;
    _currentFrame = 0;
    _dragGlobalPos = details.globalPosition;

    unawaited(_safeInvoke('startLoop'));
    _insertDragOverlay();
    _ensureTickerRunning();
    if (mounted) setState(() {});
  }

  void _updateLongPressDrag(LongPressMoveUpdateDetails details) {
    if (!_isDragging) return;
    _dragGlobalPos = details.globalPosition;
    _dragOverlay?.markNeedsBuild();
  }

  void _endLongPressDrag() {
    if (!_isDragging) return;
    _isDragging = false;
    _removeDragOverlay();
    _currentFrame = _OiiaSpriteLoader.idleFrame;
    _stopTickerIfIdle();
    unawaited(_safeInvoke('stopLoop'));
    if (mounted) setState(() {});
  }

  void _insertDragOverlay() {
    _removeDragOverlay();
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    final entry = OverlayEntry(
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        const floatingSize = 148.0;
        const half = floatingSize / 2;

        // Keep the cat well ABOVE the touch point so the finger never obscures it
        const fingerClearance = 110.0;
        final minX = half + 8.0;
        final maxX = math.max(minX, mq.size.width - half - 8.0);
        final minY = mq.padding.top + half + 8.0;
        final maxY =
            math.max(minY, mq.size.height - mq.padding.bottom - half - 8.0);

        final cx = _dragGlobalPos.dx.clamp(minX, maxX);
        final preferredAboveY = _dragGlobalPos.dy - fingerClearance;
        final cy = preferredAboveY < minY
            ? (_dragGlobalPos.dy + fingerClearance).clamp(minY, maxY)
            : preferredAboveY.clamp(minY, maxY);

        return Positioned(
          left: cx - half,
          top: cy - half,
          width: floatingSize,
          height: floatingSize,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.86, end: 1.0),
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutBack,
              builder: (_, scale, child) => Transform.scale(
                scale: scale,
                child: child,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    bottom: 8,
                    child: Container(
                      width: 78,
                      height: 16,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(40),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 14,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                    ),
                  ),
                  _buildCatFrame(floatingSize),
                ],
              ),
            ),
          ),
        );
      },
    );

    _dragOverlay = entry;
    overlay.insert(entry);
  }

  void _removeDragOverlay() {
    _dragOverlay?.remove();
    _dragOverlay = null;
  }

  Widget _buildCatFrame(double dimension) {
    final sheet = _sheet;
    if (sheet == null) {
      return SizedBox(width: dimension, height: dimension);
    }
    return CustomPaint(
      size: Size.square(dimension),
      painter: _OiiaSpritePainter(sheet: sheet, frameIndex: _currentFrame),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _tapBurstActive
        ? (_tapBurstElapsedMs / _tapBurstDurationMs).clamp(0.0, 1.0)
        : 0.0;
    final popWave = _tapBurstActive ? math.sin(t * math.pi) : 0.0;
    final scale = 1.0 + 0.13 * popWave;
    final angle = _tapBurstActive ? _tapTiltDir * 0.11 * popWave : 0.0;

    return Center(
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            () => TapGestureRecognizer(),
            (TapGestureRecognizer instance) {
              instance.onTap = _handleTap;
            },
          ),
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: const Duration(milliseconds: 220),
            ),
            (LongPressGestureRecognizer instance) {
              instance.onLongPressStart = _startLongPressDrag;
              instance.onLongPressMoveUpdate = _updateLongPressDrag;
              instance.onLongPressEnd = (_) => _endLongPressDrag();
              instance.onLongPressCancel = _endLongPressDrag;
            },
          ),
        },
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 120),
            opacity: _isDragging ? 0.18 : 1.0,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  bottom: 2,
                  child: Container(
                    width: widget.size * 0.54,
                    height: 10,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
                Transform.rotate(
                  angle: angle,
                  child: Transform.scale(
                    scale: scale,
                    child: _buildCatFrame(widget.size),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OiiaSpritePainter extends CustomPainter {
  final ui.Image sheet;
  final int frameIndex;

  const _OiiaSpritePainter({
    required this.sheet,
    required this.frameIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final idx = frameIndex.clamp(0, _OiiaSpriteLoader.totalFrames - 1);
    final col = idx % _OiiaSpriteLoader.cols;
    final row = idx ~/ _OiiaSpriteLoader.cols;
    const fp = _OiiaSpriteLoader.framePx;

    final src = Rect.fromLTWH(col * fp, row * fp, fp, fp);
    final dst = Rect.fromLTWH(0, 0, size.width, size.height);

    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(sheet, src, dst, paint);
  }

  @override
  bool shouldRepaint(covariant _OiiaSpritePainter oldDelegate) =>
      oldDelegate.sheet != sheet || oldDelegate.frameIndex != frameIndex;
}
