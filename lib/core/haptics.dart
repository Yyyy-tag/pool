import 'dart:async';

import 'package:flutter/services.dart';

/// Shared lightweight tactile feedback helper backed by MainActivity's native
/// Android Vibrator channel with clean cross-platform fallback.
class ShuichiHaptics {
  static const MethodChannel _channel =
      MethodChannel('cn.edu.hbwe.shuichi/oiia');

  /// Crisp 12ms micro-tick vibration (used on week slider ticks & avatar switching).
  static void tick() {
    unawaited(
      _channel.invokeMethod<bool>('tickVibrate').catchError((_) {
        HapticFeedback.selectionClick();
        return false;
      }),
    );
  }
}
