import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'liquid_glass_shader.dart';

/// Specular rim highlight modes directly matching Kyant0's `HighlightStyle`.
enum LiquidHighlightStyle {
  /// Opposing 45° Fresnel diagonal glossy specular highlights (`HighlightStyle.Default`).
  specular,

  /// Top-left skylight bright bevel + bottom-right subtle shade (`HighlightStyle.Ambient`).
  ambient,

  /// Uniform luminous crystalline glass perimeter (`HighlightStyle.Plain`).
  plain,
}

/// Complete optical parameters for a [LiquidGlassSurface] powered by real-time
/// Impeller GLSL `ImageFilter.shader` refraction + ghost-free 25-tap Vogel blur.
@immutable
class LiquidGlassStyle {
  final double refractionHeight;
  final double refractionAmount;
  final bool depthEffect;
  final double chromaticAberration;
  final double blurRadius;
  final double saturation;
  final double brightness;
  final Color tintColor;
  final LiquidHighlightStyle highlightStyle;
  final double highlightAngleDeg;
  final double highlightFalloff;
  final double highlightAlpha;
  final double highlightWidth;
  final Color highlightColor;
  final double shadowBlur;
  final double shadowOpacity;
  final Offset shadowOffset;
  final double innerShadowBlur;
  final double innerShadowOpacity;

  const LiquidGlassStyle({
    this.refractionHeight = 16.0,
    this.refractionAmount = 22.0,
    this.depthEffect = false,
    this.chromaticAberration = 0.0,
    this.blurRadius = 4.5,
    this.saturation = 1.35,
    this.brightness = 0.05,
    this.tintColor = const Color(0x70FFFFFF),
    this.highlightStyle = LiquidHighlightStyle.specular,
    this.highlightAngleDeg = 45.0,
    this.highlightFalloff = 1.15,
    this.highlightAlpha = 0.94,
    this.highlightWidth = 1.35,
    this.highlightColor = Colors.white,
    this.shadowBlur = 22.0,
    this.shadowOpacity = 0.09,
    this.shadowOffset = const Offset(0, 7),
    this.innerShadowBlur = 0.0,
    this.innerShadowOpacity = 0.0,
  });

  /// Floating navigation dock — uniform silky hardware frosted glass (zero ghosting,
  /// zero edge text distortion, crisp 45° glass bevel & soft ambient shadow).
  static const LiquidGlassStyle dock = LiquidGlassStyle(
    refractionHeight: 0.0,
    refractionAmount: 0.0,
    depthEffect: false,
    chromaticAberration: 0.0,
    blurRadius: 11.5,
    saturation: 1.15,
    brightness: 0.03,
    tintColor: Color(0xB2FFFFFF),
    highlightStyle: LiquidHighlightStyle.specular,
    highlightAngleDeg: 45.0,
    highlightFalloff: 1.15,
    highlightAlpha: 0.96,
    highlightWidth: 1.35,
    shadowBlur: 24.0,
    shadowOpacity: 0.09,
    shadowOffset: Offset(0, 8),
  );

  /// Crystal-clear magnifying water droplet (BottomTabs / Slider / Toggle / Segmented lens).
  /// Pure real GLSL convex rim refraction + clean corner-only micro-dispersion (0 blur!).
  static const LiquidGlassStyle lensDroplet = LiquidGlassStyle(
    refractionHeight: 10.5,
    refractionAmount: 16.5,
    depthEffect: false,
    chromaticAberration: 0.65,
    blurRadius: 0.0,
    saturation: 1.24,
    brightness: 0.03,
    tintColor: Color(0x0BFFFFFF),
    highlightStyle: LiquidHighlightStyle.specular,
    highlightAngleDeg: 45.0,
    highlightFalloff: 1.10,
    highlightAlpha: 0.98,
    highlightWidth: 1.35,
    shadowBlur: 15.0,
    shadowOpacity: 0.12,
    shadowOffset: Offset(0, 4),
    innerShadowBlur: 5.5,
    innerShadowOpacity: 0.08,
  );

  /// Translucent crystal pill / jelly refresh & sync capsule / toast.
  static const LiquidGlassStyle pill = LiquidGlassStyle(
    refractionHeight: 10.0,
    refractionAmount: 15.0,
    depthEffect: false,
    chromaticAberration: 0.25,
    blurRadius: 4.2,
    saturation: 1.32,
    brightness: 0.04,
    tintColor: Color(0x64FFFFFF),
    highlightStyle: LiquidHighlightStyle.specular,
    highlightAngleDeg: 45.0,
    highlightFalloff: 1.15,
    highlightAlpha: 0.95,
    highlightWidth: 1.30,
    shadowBlur: 16.0,
    shadowOpacity: 0.09,
    shadowOffset: Offset(0, 5),
  );

  /// Floating Liquid Glass modal bottom sheet & dialog (single-pass Vogel frost, zero flash!).
  static const LiquidGlassStyle modal = LiquidGlassStyle(
    refractionHeight: 18.0,
    refractionAmount: 24.0,
    depthEffect: false,
    chromaticAberration: 0.0,
    blurRadius: 5.5,
    saturation: 1.24,
    brightness: 0.06,
    tintColor: Color(0xCCFFFFFF),
    highlightStyle: LiquidHighlightStyle.specular,
    highlightAngleDeg: 45.0,
    highlightFalloff: 1.20,
    highlightAlpha: 0.94,
    highlightWidth: 1.35,
    shadowBlur: 28.0,
    shadowOpacity: 0.12,
    shadowOffset: Offset(0, 10),
  );

  /// Elevated focal glass panel (e.g. Login card).
  static const LiquidGlassStyle panel = LiquidGlassStyle(
    refractionHeight: 16.0,
    refractionAmount: 22.0,
    depthEffect: false,
    chromaticAberration: 0.0,
    blurRadius: 5.0,
    saturation: 1.24,
    brightness: 0.05,
    tintColor: Color(0xD4FFFFFF),
    highlightStyle: LiquidHighlightStyle.specular,
    highlightAngleDeg: 45.0,
    highlightFalloff: 1.2,
    highlightAlpha: 0.94,
    highlightWidth: 1.35,
    shadowBlur: 24.0,
    shadowOpacity: 0.09,
    shadowOffset: Offset(0, 8),
  );

  LiquidGlassStyle copyWith({
    double? refractionHeight,
    double? refractionAmount,
    bool? depthEffect,
    double? chromaticAberration,
    double? blurRadius,
    double? saturation,
    double? brightness,
    Color? tintColor,
    LiquidHighlightStyle? highlightStyle,
    double? highlightAngleDeg,
    double? highlightFalloff,
    double? highlightAlpha,
    double? highlightWidth,
    Color? highlightColor,
    double? shadowBlur,
    double? shadowOpacity,
    Offset? shadowOffset,
    double? innerShadowBlur,
    double? innerShadowOpacity,
  }) {
    return LiquidGlassStyle(
      refractionHeight: refractionHeight ?? this.refractionHeight,
      refractionAmount: refractionAmount ?? this.refractionAmount,
      depthEffect: depthEffect ?? this.depthEffect,
      chromaticAberration: chromaticAberration ?? this.chromaticAberration,
      blurRadius: blurRadius ?? this.blurRadius,
      saturation: saturation ?? this.saturation,
      brightness: brightness ?? this.brightness,
      tintColor: tintColor ?? this.tintColor,
      highlightStyle: highlightStyle ?? this.highlightStyle,
      highlightAngleDeg: highlightAngleDeg ?? this.highlightAngleDeg,
      highlightFalloff: highlightFalloff ?? this.highlightFalloff,
      highlightAlpha: highlightAlpha ?? this.highlightAlpha,
      highlightWidth: highlightWidth ?? this.highlightWidth,
      highlightColor: highlightColor ?? this.highlightColor,
      shadowBlur: shadowBlur ?? this.shadowBlur,
      shadowOpacity: shadowOpacity ?? this.shadowOpacity,
      shadowOffset: shadowOffset ?? this.shadowOffset,
      innerShadowBlur: innerShadowBlur ?? this.innerShadowBlur,
      innerShadowOpacity: innerShadowOpacity ?? this.innerShadowOpacity,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LiquidGlassStyle &&
        other.refractionHeight == refractionHeight &&
        other.refractionAmount == refractionAmount &&
        other.depthEffect == depthEffect &&
        other.chromaticAberration == chromaticAberration &&
        other.blurRadius == blurRadius &&
        other.saturation == saturation &&
        other.brightness == brightness &&
        other.tintColor == tintColor &&
        other.highlightStyle == highlightStyle &&
        other.highlightAngleDeg == highlightAngleDeg &&
        other.highlightFalloff == highlightFalloff &&
        other.highlightAlpha == highlightAlpha &&
        other.highlightWidth == highlightWidth &&
        other.highlightColor == highlightColor &&
        other.shadowBlur == shadowBlur &&
        other.shadowOpacity == shadowOpacity &&
        other.shadowOffset == shadowOffset &&
        other.innerShadowBlur == innerShadowBlur &&
        other.innerShadowOpacity == innerShadowOpacity;
  }

  @override
  int get hashCode => Object.hashAll([
        refractionHeight,
        refractionAmount,
        depthEffect,
        chromaticAberration,
        blurRadius,
        saturation,
        brightness,
        tintColor,
        highlightStyle,
        highlightAngleDeg,
        highlightFalloff,
        highlightAlpha,
        highlightWidth,
        highlightColor,
        shadowBlur,
        shadowOpacity,
        shadowOffset,
        innerShadowBlur,
        innerShadowOpacity,
      ]);
}

/// Real-time GPU-refracting Liquid Glass surface backed by single-pass Impeller
/// `ui.ImageFilter.shader` (`shaders/liquid_glass.frag`) with graceful Skia/test
/// fallback. Never uses `ImageFilter.compose`, preventing modal flicker & gray
/// cutoff artifacts while delivering genuine live optical refraction everywhere.
class LiquidGlassSurface extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final LiquidGlassStyle style;
  final EdgeInsetsGeometry? padding;
  final Offset pressPosition;
  final double pressProgress;
  final Listenable? repaint;
  final bool useShader;

  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.style = LiquidGlassStyle.panel,
    this.padding,
    this.pressPosition = Offset.zero,
    this.pressProgress = 0.0,
    this.repaint,
    this.useShader = true,
  });

  @override
  Widget build(BuildContext context) {
    final flutterView = View.maybeOf(context);
    final dpr = flutterView?.devicePixelRatio ??
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        1.0;
    final logicalFallback = MediaQuery.maybeSizeOf(context) ?? const Size(400, 860);
    final physicalScreen = (flutterView != null && !flutterView.physicalSize.isEmpty)
        ? flutterView.physicalSize
        : Size(logicalFallback.width * dpr, logicalFallback.height * dpr);
    // Auto-sync u_rect across route push/pop animations & ALL ancestor scroll views
    // (critical when a non-scrolling inner ReorderableListView sits inside an outer
    // scrolling ListView, as in NavbarSettingsScreen!).
    final rawRouteAnim = ModalRoute.of(context)?.animation;
    final routeAnim = identical(rawRouteAnim, repaint) ? null : rawRouteAnim;
    final scrollPositions = <Listenable>[];
    context.visitAncestorElements((ancestor) {
      if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
        final pos = (ancestor.state as ScrollableState).position;
        if (!identical(pos, repaint) &&
            !identical(pos, routeAnim) &&
            !scrollPositions.any((existing) => identical(existing, pos))) {
          scrollPositions.add(pos);
        }
      }
      return true;
    });

    return ValueListenableBuilder<bool>(
      valueListenable: LiquidGlassShaders.readyListenable,
      builder: (context, shaderReady, _) {
        final content = padding != null
            ? Padding(padding: padding!, child: child)
            : child;

        // Paint BackdropFilterLayer on a leaf sibling BEHIND `content` so child
        // LiquidGlassSurface widgets (e.g. LiquidSegmentedControl / LiquidToggle
        // inside showLiquidBottomSheet, LiquidDialogContainer, or LoginScreen) are
        // NEVER nested inside an ancestor BackdropFilterLayer subpass!
        final backdropLeaf = _LiquidGlassBackdropRenderWidget(
          borderRadius: borderRadius,
          style: style,
          dpr: dpr,
          physicalScreen: physicalScreen,
          shaderReady: useShader && shaderReady,
          useShader: useShader,
          pressPosition: pressPosition,
          pressProgress: pressProgress,
          repaint: repaint,
          routeAnim: routeAnim,
          scrollPositions: scrollPositions,
          child: const SizedBox.expand(),
        );

        final bool isLeafEmpty = padding == null &&
            child is SizedBox &&
            (child as SizedBox).child == null &&
            (child as SizedBox).width == double.infinity &&
            (child as SizedBox).height == double.infinity;

        Widget glass = ClipRRect(
          borderRadius: borderRadius,
          clipBehavior: Clip.antiAlias,
          child: isLeafEmpty
              ? backdropLeaf
              : Stack(
                  fit: StackFit.passthrough,
                  children: [
                    Positioned.fill(child: backdropLeaf),
                    content,
                  ],
                ),
        );

        if (style.shadowOpacity > 0.001 && style.shadowBlur > 0.1) {
          glass = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A)
                      .withValues(alpha: style.shadowOpacity),
                  blurRadius: style.shadowBlur,
                  spreadRadius: -2,
                  offset: style.shadowOffset,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: style.shadowOpacity * 0.35),
                  blurRadius: math.max(style.shadowBlur * 0.3, 3.0),
                  offset: Offset(0, style.shadowOffset.dy * 0.3),
                ),
              ],
            ),
            child: glass,
          );
        }

        return glass;
      },
    );
  }
}

class _LiquidGlassBackdropRenderWidget extends SingleChildRenderObjectWidget {
  final BorderRadius borderRadius;
  final LiquidGlassStyle style;
  final double dpr;
  final Size physicalScreen;
  final bool shaderReady;
  final bool useShader;
  final Offset pressPosition;
  final double pressProgress;
  final Listenable? repaint;
  final Listenable? routeAnim;
  final List<Listenable> scrollPositions;

  const _LiquidGlassBackdropRenderWidget({
    required this.borderRadius,
    required this.style,
    required this.dpr,
    required this.physicalScreen,
    required this.shaderReady,
    required this.useShader,
    required this.pressPosition,
    required this.pressProgress,
    required this.repaint,
    required this.routeAnim,
    required this.scrollPositions,
    required super.child,
  });

  @override
  _RenderLiquidGlassBackdrop createRenderObject(BuildContext context) {
    return _RenderLiquidGlassBackdrop(
      borderRadius: borderRadius,
      style: style,
      dpr: dpr,
      physicalScreen: physicalScreen,
      shaderReady: shaderReady,
      useShader: useShader,
      pressPosition: pressPosition,
      pressProgress: pressProgress,
      repaint: repaint,
      routeAnim: routeAnim,
      scrollPositions: scrollPositions,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiquidGlassBackdrop renderObject,
  ) {
    renderObject
      ..borderRadius = borderRadius
      ..style = style
      ..dpr = dpr
      ..physicalScreen = physicalScreen
      ..shaderReady = shaderReady
      ..useShader = useShader
      ..pressPosition = pressPosition
      ..pressProgress = pressProgress
      ..repaint = repaint
      ..routeAnim = routeAnim
      ..scrollPositions = scrollPositions;
  }
}

class _RenderLiquidGlassBackdrop extends RenderProxyBox {
  BorderRadius _borderRadius;
  LiquidGlassStyle _style;
  double _dpr;
  Size _physicalScreen;
  bool _shaderReady;
  bool _useShader;
  Offset _pressPosition;
  double _pressProgress;
  Listenable? _repaint;
  Listenable? _routeAnim;
  List<Listenable> _scrollPositions;

  ui.FragmentShader? _shader;

  _RenderLiquidGlassBackdrop({
    required this._borderRadius,
    required this._style,
    required this._dpr,
    required this._physicalScreen,
    required this._shaderReady,
    required this._useShader,
    required this._pressPosition,
    required this._pressProgress,
    required this._repaint,
    required this._routeAnim,
    required List<Listenable> scrollPositions,
  }) : _scrollPositions = List<Listenable>.of(scrollPositions);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint?.addListener(markNeedsPaint);
    _routeAnim?.addListener(markNeedsPaint);
    for (final s in _scrollPositions) {
      s.addListener(markNeedsPaint);
    }
  }

  @override
  void detach() {
    _repaint?.removeListener(markNeedsPaint);
    _routeAnim?.removeListener(markNeedsPaint);
    for (final s in _scrollPositions) {
      s.removeListener(markNeedsPaint);
    }
    super.detach();
  }

  set repaint(Listenable? v) {
    if (_repaint == v) return;
    if (attached) _repaint?.removeListener(markNeedsPaint);
    _repaint = v;
    if (attached) _repaint?.addListener(markNeedsPaint);
  }

  set routeAnim(Listenable? v) {
    if (_routeAnim == v) return;
    if (attached) _routeAnim?.removeListener(markNeedsPaint);
    _routeAnim = v;
    if (attached) _routeAnim?.addListener(markNeedsPaint);
  }

  set scrollPositions(List<Listenable> next) {
    if (_scrollPositions.length == next.length) {
      bool same = true;
      for (int i = 0; i < next.length; i++) {
        if (!identical(_scrollPositions[i], next[i])) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    if (attached) {
      for (final s in _scrollPositions) {
        s.removeListener(markNeedsPaint);
      }
    }
    _scrollPositions = List<Listenable>.of(next);
    if (attached) {
      for (final s in _scrollPositions) {
        s.addListener(markNeedsPaint);
      }
    }
  }

  set borderRadius(BorderRadius v) {
    if (_borderRadius == v) return;
    _borderRadius = v;
    markNeedsPaint();
  }

  set style(LiquidGlassStyle v) {
    if (_style == v) return;
    final hadLayer = _needsBackdropLayer;
    _style = v;
    if (hadLayer != _needsBackdropLayer) {
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  set dpr(double v) {
    if (_dpr == v) return;
    _dpr = v;
    markNeedsPaint();
  }

  set physicalScreen(Size v) {
    if (_physicalScreen == v) return;
    _physicalScreen = v;
    markNeedsPaint();
  }

  set shaderReady(bool v) {
    if (_shaderReady == v) return;
    _shaderReady = v;
    markNeedsPaint();
  }

  set useShader(bool v) {
    if (_useShader == v) return;
    final hadLayer = _needsBackdropLayer;
    _useShader = v;
    if (hadLayer != _needsBackdropLayer) {
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  set pressPosition(Offset v) {
    if (_pressPosition == v) return;
    _pressPosition = v;
    markNeedsPaint();
  }

  set pressProgress(double v) {
    if (_pressProgress == v) return;
    _pressProgress = v;
    markNeedsPaint();
  }

  double get _fallbackSigma => (_style.blurRadius * 1.4).clamp(0.0, 22.0);

  bool get _needsBackdropLayer => _useShader || _fallbackSigma > 0.25;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  bool get alwaysNeedsCompositing => child != null && _needsBackdropLayer;

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  ui.FragmentShader? _prepareShader(Rect globalRect) {
    if (!_shaderReady || !LiquidGlassShaders.isReady) return null;
    final program = LiquidGlassShaders.program;
    if (program == null) return null;

    _shader ??= program.fragmentShader();
    final s = _shader!;
    final d = _dpr;

    final physW = math.max(globalRect.width * d, 1.0);
    final physH = math.max(globalRect.height * d, 1.0);
    final maxR = math.min(physW, physH) * 0.5;

    final scaleX = size.width > 0.01 ? (globalRect.width / size.width) : 1.0;
    final scaleY = size.height > 0.01 ? (globalRect.height / size.height) : 1.0;
    final scaleAvg = (scaleX + scaleY) * 0.5;
    final dScaled = d * scaleAvg;

    final tl = (_borderRadius.topLeft.x * dScaled).clamp(0.0, maxR);
    final tr = (_borderRadius.topRight.x * dScaled).clamp(0.0, maxR);
    final br = (_borderRadius.bottomRight.x * dScaled).clamp(0.0, maxR);
    final bl = (_borderRadius.bottomLeft.x * dScaled).clamp(0.0, maxR);

    final hlStyleIdx = switch (_style.highlightStyle) {
      LiquidHighlightStyle.specular => 0.0,
      LiquidHighlightStyle.ambient => 1.0,
      LiquidHighlightStyle.plain => 2.0,
    };

    final tint = _style.tintColor;
    final hlCol = _style.highlightColor;

    // Slots 0..1: u_size (auto-overwritten by Impeller)
    s.setFloat(0, _physicalScreen.width);
    s.setFloat(1, _physicalScreen.height);
    // Slots 2..3: u_screenSize
    s.setFloat(2, _physicalScreen.width);
    s.setFloat(3, _physicalScreen.height);
    // Slots 4..7: u_rect (physical global left, top, width, height)
    s.setFloat(4, globalRect.left * d);
    s.setFloat(5, globalRect.top * d);
    s.setFloat(6, physW);
    s.setFloat(7, physH);
    // Slots 8..11: u_radii (TL, TR, BR, BL)
    s.setFloat(8, tl);
    s.setFloat(9, tr);
    s.setFloat(10, br);
    s.setFloat(11, bl);
    // Slots 12..15: u_lens (height, negative convex amount, depth, chromatic strength)
    s.setFloat(12, _style.refractionHeight * dScaled);
    s.setFloat(13, -_style.refractionAmount * dScaled);
    s.setFloat(14, _style.depthEffect ? 1.0 : 0.0);
    s.setFloat(15, _style.chromaticAberration);
    // Slots 16..19: u_optics (blurRadius, saturation, brightness, highlightStyle)
    s.setFloat(16, _style.blurRadius * d);
    s.setFloat(17, _style.saturation);
    s.setFloat(18, _style.brightness);
    s.setFloat(19, hlStyleIdx);
    // Slots 20..23: u_tint (r, g, b, a)
    s.setFloat(20, tint.r);
    s.setFloat(21, tint.g);
    s.setFloat(22, tint.b);
    s.setFloat(23, tint.a);
    // Slots 24..27: u_highlight (angleRad, falloff, alpha, strokeWidthPx)
    s.setFloat(24, _style.highlightAngleDeg * (math.pi / 180.0));
    s.setFloat(25, _style.highlightFalloff);
    s.setFloat(26, _style.highlightAlpha);
    s.setFloat(27, _style.highlightWidth * dScaled);
    // Slots 28..31: u_highlightColor (r, g, b, a)
    s.setFloat(28, hlCol.r);
    s.setFloat(29, hlCol.g);
    s.setFloat(30, hlCol.b);
    s.setFloat(31, hlCol.a);
    // Slots 32..35: u_press (localX, localY, progress, radiusPx)
    s.setFloat(32, _pressPosition.dx * scaleX * d);
    s.setFloat(33, _pressPosition.dy * scaleY * d);
    s.setFloat(34, _pressProgress);
    s.setFloat(35, math.min(physW, physH) * 1.45);

    return s;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || size.isEmpty) return;

    if (!_needsBackdropLayer) {
      layer = null;
      final rect = offset & size;
      final rrect = _borderRadius.toRRect(rect);
      _paintFallbackGlass(context.canvas, rect, rrect);
      super.paint(context, offset);
      if (_style.innerShadowOpacity > 0.004 && _style.innerShadowBlur > 0.1) {
        _paintInnerShadow(context.canvas, rrect);
      }
      if (_style.highlightAlpha > 0.01) {
        _paintFallbackRim(context.canvas, rect, rrect);
      }
      return;
    }

    final globalRect = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );

    final shader = _useShader ? _prepareShader(globalRect) : null;
    final bool usingShader = shader != null;

    final ui.ImageFilter filter;
    if (usingShader) {
      // Single-pass pure ImageFilter.shader (ZERO ImageFilter.compose -> zero flash!)
      filter = ui.ImageFilter.shader(shader);
    } else {
      final sigma = _fallbackSigma;
      filter = sigma > 0.25
          ? ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.clamp,
            )
          : ui.ImageFilter.matrix(Matrix4.identity().storage);
    }

    assert(needsCompositing);
    layer ??= BackdropFilterLayer();
    layer!
      ..filter = filter
      ..blendMode = BlendMode.srcOver;

    context.pushLayer(
      layer!,
      (innerCtx, innerOffset) {
        final rect = innerOffset & size;
        final rrect = _borderRadius.toRRect(rect);

        if (!usingShader) {
          _paintFallbackGlass(innerCtx.canvas, rect, rrect);
        }

        // Paint child (may push composited layers & rotate innerCtx.canvas!)
        super.paint(innerCtx, innerOffset);

        // Always access fresh innerCtx.canvas after child paint
        if (_style.innerShadowOpacity > 0.004 && _style.innerShadowBlur > 0.1) {
          _paintInnerShadow(innerCtx.canvas, rrect);
        }

        if (!usingShader && _style.highlightAlpha > 0.01) {
          _paintFallbackRim(innerCtx.canvas, rect, rrect);
        }
      },
      offset,
    );
  }

  void _paintFallbackGlass(Canvas canvas, Rect rect, RRect rrect) {
    final isClearDroplet = _style.blurRadius <= 0.25 && _style.tintColor.a < 0.35;
    if (_style.tintColor.a > 0.003) {
      canvas.drawRRect(rrect, Paint()..color = _style.tintColor);
    }
    final hl = _style.highlightAlpha;
    if (hl > 0.01) {
      final sheenPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.42, 0.56, 1.0],
          colors: [
            Colors.white.withValues(alpha: (isClearDroplet ? 0.44 : 0.34) * hl),
            Colors.white.withValues(alpha: (isClearDroplet ? 0.04 : 0.02) * hl),
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: (isClearDroplet ? 0.24 : 0.16) * hl),
          ],
        ).createShader(rect);
      canvas.drawRRect(rrect, sheenPaint);
    }

    if (_pressProgress > 0.005) {
      final glowCenter = rect.topLeft + _pressPosition;
      final glowRadius = math.max(size.shortestSide * 1.4, 1.0);
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.22 * _pressProgress),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: glowCenter, radius: glowRadius));
      canvas.drawRRect(rrect, glowPaint);
    }
  }

  void _paintFallbackRim(Canvas canvas, Rect rect, RRect rrect) {
    final alpha = _style.highlightAlpha.clamp(0.0, 1.0);
    final strokeW = _style.highlightWidth.clamp(0.8, 2.2);
    canvas.drawRRect(
      rrect.deflate(0.45),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = const Color(0xFF0F172A).withValues(alpha: 0.085 * alpha),
    );
    if (_style.chromaticAberration > 0.05) {
      final prismAlpha =
          (_style.chromaticAberration * 0.22 * alpha).clamp(0.0, 0.22);
      final prismPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW * 1.05
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF38BDF8).withValues(alpha: prismAlpha),
            Colors.white.withValues(alpha: 0.0),
            const Color(0xFFA78BFA).withValues(alpha: prismAlpha * 0.85),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect.deflate(strokeW * 0.9), prismPaint);
    }
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          _style.highlightColor.withValues(alpha: 0.96 * alpha),
          _style.highlightColor.withValues(alpha: 0.22 * alpha),
          _style.highlightColor.withValues(alpha: 0.78 * alpha),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(strokeW * 0.65), rimPaint);
  }

  void _paintInnerShadow(Canvas canvas, RRect rrect) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _style.innerShadowBlur * 0.85
      ..color = const Color(0xFF0F172A)
          .withValues(alpha: _style.innerShadowOpacity)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        _style.innerShadowBlur * 0.55,
      );
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRRect(rrect.inflate(_style.innerShadowBlur * 0.35), paint);
    canvas.restore();
  }
}

/// High-performance zero-readback luminous white glass card for dense scrolling
/// lists so scrolling stays locked at 120fps on pure white porcelain surfaces.
class LiquidGlassCard extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tintColor;
  final Color? borderAccent;
  final double opacity;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const LiquidGlassCard({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.padding,
    this.margin,
    this.tintColor,
    this.borderAccent,
    this.opacity = 0.78,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final effOpacity = (opacity + 0.16).clamp(0.88, 1.0);
    final baseColor = (tintColor ?? Colors.white).withValues(alpha: effOpacity);
    final accent = borderAccent;

    final innerChild = Material(
      type: MaterialType.transparency,
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );

    Widget body = Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: baseColor,
        gradient: tintColor == null
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFFFFFFF),
                  Color(0xFFFCFDFE),
                ],
              )
            : null,
        border: Border.all(
          color: accent != null
              ? accent.withValues(alpha: 0.24)
              : const Color(0xFF0F172A).withValues(alpha: 0.065),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: (accent ?? const Color(0xFF0F172A)).withValues(alpha: 0.045),
            blurRadius: 14,
            spreadRadius: -2,
            offset: const Offset(0, 5),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: onTap != null || onLongPress != null
          ? Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: borderRadius,
                splashColor: (accent ?? Theme.of(context).colorScheme.primary)
                    .withValues(alpha: 0.08),
                highlightColor: Colors.white.withValues(alpha: 0.25),
                onTap: onTap,
                onLongPress: onLongPress,
                child: padding != null
                    ? Padding(padding: padding!, child: child)
                    : child,
              ),
            )
          : innerChild,
    );

    body = ClipRRect(borderRadius: borderRadius, child: body);

    if (margin != null) {
      return Padding(padding: margin!, child: body);
    }
    return body;
  }
}
