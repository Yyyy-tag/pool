import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Manages the compiled Impeller fragment shader (`shaders/liquid_glass.frag`)
/// ported from Kyant0/AndroidLiquidGlass.
///
/// Safe across every backend:
/// - On Impeller (Android Vulkan / OpenGLES & iOS Metal): real-time GPU
///   backdrop SDF lens refraction, 7-band chromatic dispersion, vibrancy,
///   single-pass Gaussian frosted blur, and Fresnel rim specular highlights.
/// - On Skia / headless `flutter test`: gracefully detects
///   `!ui.ImageFilter.isShaderFilterSupported` and falls back to frosted
///   `ImageFilter.blur` + Canvas specular bevel rendering without errors.
class LiquidGlassShaders {
  static const String _assetPath = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;
  static bool _failed = false;

  /// Notifies mounted [LiquidGlassSurface] widgets the moment the shader
  /// finishes asynchronous warmup on Frame 1.
  static final ValueNotifier<bool> readyListenable = ValueNotifier<bool>(false);

  static bool get isShaderSupported {
    try {
      return ui.ImageFilter.isShaderFilterSupported;
    } catch (_) {
      return false;
    }
  }

  static ui.FragmentProgram? get program => _program;

  static bool get isReady => _program != null && isShaderSupported;

  /// Non-blocking shader pre-warm called during app startup.
  static Future<void> warmUp() {
    if (_program != null || _failed) return Future<void>.value();
    if (!isShaderSupported) {
      _failed = true;
      return Future<void>.value();
    }
    return _loading ??= _loadInternal();
  }

  static Future<void> _loadInternal() async {
    try {
      final loaded = await ui.FragmentProgram.fromAsset(_assetPath);
      _program = loaded;
      readyListenable.value = true;
    } catch (_) {
      _failed = true;
    }
  }
}
