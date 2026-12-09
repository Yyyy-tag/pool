import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';

/// Top-level isolate worker: decompresses Telegram GZIP `.tgs` bytes and parses
/// the Lottie vector composition completely off the UI thread (zero frame drops!).
LottieComposition _decodeTgsInIsolate(Uint8List raw) {
  final jsonBytes =
      (raw.length >= 2 && raw[0] == 0x1F && raw[1] == 0x8B)
          ? gzip.decode(raw)
          : raw;
  return LottieComposition.parseJsonBytes(jsonBytes);
}

class _DecodeJob {
  final String assetPath;
  final Completer<LottieComposition?> completer;

  _DecodeJob(this.assetPath, this.completer);
}

/// Concurrency-capped background isolate loader + in-memory cache for Telegram `.tgs`
/// vector avatars:
/// - Runs gzip + Lottie JSON parsing on background isolates (`compute`)
/// - Caps concurrency at 2 so opening an 18-avatar grid never spikes isolate creation
/// - Supports gentle idle pre-warming after ProfileScreen opens (zero cold-start cost)
class ShuichiTgsCache {
  static final Map<String, LottieComposition> _cache = {};
  static final Map<String, Future<LottieComposition?>> _inflight = {};
  static final Queue<_DecodeJob> _queue = Queue<_DecodeJob>();
  static int _activeWorkers = 0;
  static const int _maxConcurrentWorkers = 2;
  static Timer? _prewarmTimer;
  static int _prewarmEpoch = 0;

  static LottieComposition? peek(String assetPath) => _cache[assetPath];

  static Future<LottieComposition?> load(
    String assetPath, {
    bool highPriority = true,
  }) {
    final existing = _cache[assetPath];
    if (existing != null) return Future.value(existing);
    final pending = _inflight[assetPath];
    if (pending != null) return pending;

    final completer = Completer<LottieComposition?>();
    _inflight[assetPath] = completer.future;
    final job = _DecodeJob(assetPath, completer);
    if (highPriority) {
      _queue.addFirst(job);
    } else {
      _queue.addLast(job);
    }
    _pumpQueue();
    return completer.future;
  }

  static void _pumpQueue() {
    while (_activeWorkers < _maxConcurrentWorkers && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _activeWorkers++;
      unawaited(_runJob(job));
    }
  }

  static Future<void> _runJob(_DecodeJob job) async {
    try {
      final data = await rootBundle.load(job.assetPath);
      final raw = Uint8List.fromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final comp = await compute(_decodeTgsInIsolate, raw);
      _cache[job.assetPath] = comp;
      if (!job.completer.isCompleted) {
        job.completer.complete(comp);
      }
    } catch (_) {
      if (!job.completer.isCompleted) {
        job.completer.complete(null);
      }
    } finally {
      _inflight.remove(job.assetPath);
      _activeWorkers--;
      _pumpQueue();
    }
  }

  /// Gently decodes remaining avatars one-by-one on background isolates after
  /// ProfileScreen opens so tapping the avatar opens the picker instantaneously.
  static void startPrewarm(Iterable<String> assetPaths) {
    final pending = assetPaths.where((p) => !_cache.containsKey(p)).toList();
    if (pending.isEmpty) return;
    final epoch = ++_prewarmEpoch;
    _prewarmTimer?.cancel();
    int idx = 0;

    void step() {
      if (epoch != _prewarmEpoch || idx >= pending.length) return;
      final path = pending[idx++];
      load(path, highPriority: false).then((_) {
        if (epoch != _prewarmEpoch || idx >= pending.length) return;
        _prewarmTimer = Timer(const Duration(milliseconds: 24), step);
      });
    }

    _prewarmTimer = Timer(const Duration(milliseconds: 220), step);
  }

  /// Cancels any pending idle pre-warm timer cleanly (e.g. when ProfileScreen disposes).
  static void cancelPrewarm() {
    _prewarmEpoch++;
    _prewarmTimer?.cancel();
    _prewarmTimer = null;
  }
}

/// Crisp circular Telegram `.tgs` animated vector avatar:
/// - Clean outer border & inner `Padding` + `ClipOval` separation (zero dark edge bleeding)
/// - Isolated `RepaintBoundary` per avatar so animations never dirty sibling widgets
/// - Supports pausing playback (`animate: false`) during route/sheet transitions for locked 120fps!
class ShuichiTgsAvatar extends StatefulWidget {
  final String assetPath;
  final double size;
  final Color backgroundColor;
  final Color? borderColor;
  final double borderWidth;
  final double? innerPadding;
  final bool animate;
  final FrameRate frameRate;

  const ShuichiTgsAvatar({
    super.key,
    required this.assetPath,
    required this.size,
    this.backgroundColor = const Color(0xFFF3F6FB),
    this.borderColor,
    this.borderWidth = 1.0,
    this.innerPadding,
    this.animate = true,
    this.frameRate = FrameRate.max,
  });

  @override
  State<ShuichiTgsAvatar> createState() => _ShuichiTgsAvatarState();
}

class _ShuichiTgsAvatarState extends State<ShuichiTgsAvatar> {
  LottieComposition? _composition;

  @override
  void initState() {
    super.initState();
    _loadAsset(widget.assetPath);
  }

  @override
  void didUpdateWidget(covariant ShuichiTgsAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetPath != widget.assetPath) {
      _loadAsset(widget.assetPath);
    }
  }

  void _loadAsset(String path) {
    final cached = ShuichiTgsCache.peek(path);
    if (cached != null) {
      _composition = cached;
      return;
    }
    ShuichiTgsCache.load(path).then((comp) {
      if (mounted && widget.assetPath == path && comp != null) {
        setState(() => _composition = comp);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pad = widget.innerPadding ?? (widget.size * 0.10);
    final comp = _composition;
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.backgroundColor,
        border: widget.borderColor != null
            ? Border.all(
                color: widget.borderColor!,
                width: widget.borderWidth,
              )
            : null,
      ),
      padding: EdgeInsets.all(pad),
      child: comp == null
          ? const SizedBox.shrink()
          : ClipOval(
              child: Lottie(
                composition: comp,
                animate: widget.animate,
                frameRate: widget.frameRate,
                repeat: true,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                addRepaintBoundary: true,
              ),
            ),
    );
  }
}
