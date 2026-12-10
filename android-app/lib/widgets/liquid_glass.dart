import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';

const _kGlassShaderAsset = 'shaders/lianjie_glass.frag';

/// Controls whether Liquid Glass optical rendering is active across the app.
class LiquidGlassScope extends InheritedWidget {
  final bool enabled;
  final bool highQuality;

  const LiquidGlassScope({
    super.key,
    required this.enabled,
    this.highQuality = true,
    required super.child,
  });

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidGlassScope>()?.enabled ?? true;

  static bool highQualityOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidGlassScope>()?.highQuality ?? true;

  @override
  bool updateShouldNotify(LiquidGlassScope oldWidget) =>
      enabled != oldWidget.enabled || highQuality != oldWidget.highQuality;
}

/// Optical style parameters for a [LiquidGlassPane], tuned after FlClash v0.9.5 / iOS 27.
@immutable
class LiquidGlassStyle {
  final Color tint;
  final double blur;
  final double bevel;
  final double refraction;
  final double saturation;
  final double brightness;
  final double dispersion;
  final double rim;
  final double hairline;

  const LiquidGlassStyle({
    required this.tint,
    this.blur = 14.0,
    this.bevel = 18.0,
    this.refraction = 18.0,
    this.saturation = 1.9,
    this.brightness = 1.0,
    this.dispersion = 2.0,
    this.rim = 0.42,
    this.hairline = 0.30,
  });

  /// Eases optical refraction/tint/rim smoothly from bare air (0) to full glass (1),
  /// avoiding wrapping BackdropFilter inside an OpacityLayer (which breaks backdrop reading).
  LiquidGlassStyle scale(double t) {
    final amount = t.clamp(0.0, 1.0);
    return LiquidGlassStyle(
      tint: tint.withValues(alpha: tint.a * amount),
      blur: blur * amount,
      bevel: bevel,
      refraction: refraction * amount,
      saturation: 1.0 + (saturation - 1.0) * amount,
      brightness: 1.0 + (brightness - 1.0) * amount,
      dispersion: dispersion * amount,
      rim: rim * amount,
      hairline: hairline * amount,
    );
  }

  /// Floating navigation pill dock (luminous frosted glass + optical rim refraction).
  factory LiquidGlassStyle.pill(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return dark
        ? const LiquidGlassStyle(
            tint: Color(0x78252831),
            blur: 16.0,
            bevel: 18.0,
            refraction: 20.0,
            saturation: 1.95,
            brightness: 1.12,
            dispersion: 2.2,
            rim: 0.38,
            hairline: 0.38,
          )
        : const LiquidGlassStyle(
            tint: Color(0x8CF7F8FC),
            blur: 16.0,
            bevel: 18.0,
            refraction: 20.0,
            saturation: 2.05,
            brightness: 1.02,
            dispersion: 2.0,
            rim: 0.62,
            hairline: 0.32,
          );
  }

  /// Floating top-bar circular/pill buttons.
  factory LiquidGlassStyle.regular(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return dark
        ? const LiquidGlassStyle(
            tint: Color(0x8C2A2D37),
            blur: 14.0,
            bevel: 14.0,
            refraction: 16.0,
            saturation: 2.2,
            brightness: 1.10,
            dispersion: 1.8,
            rim: 0.36,
            hairline: 0.42,
          )
        : const LiquidGlassStyle(
            tint: Color(0x96FFFFFF),
            blur: 14.0,
            bevel: 14.0,
            refraction: 16.0,
            saturation: 2.0,
            brightness: 1.02,
            dispersion: 1.6,
            rim: 0.56,
            hairline: 0.28,
          );
  }

  /// Status-tinted liquid glass pill (e.g. live server status in AppBar).
  factory LiquidGlassStyle.tinted(ColorScheme scheme, Color color) {
    final dark = scheme.brightness == Brightness.dark;
    return LiquidGlassStyle(
      tint: color.withValues(alpha: dark ? 0.68 : 0.78),
      blur: 12.0,
      bevel: 12.0,
      refraction: 14.0,
      saturation: 1.4,
      brightness: dark ? 1.05 : 1.0,
      dispersion: 1.2,
      rim: dark ? 0.30 : 0.46,
      hairline: dark ? 0.35 : 0.26,
    );
  }

  /// Clear outward-magnifying liquid droplet lens (dragged dock pill / held switch thumb).
  factory LiquidGlassStyle.lens(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return LiquidGlassStyle(
      tint: dark ? const Color(0x28FFFFFF) : const Color(0x32FFFFFF),
      blur: 1.5,
      bevel: 9.0,
      refraction: -6.2,
      saturation: 1.28,
      brightness: dark ? 1.24 : 1.06,
      dispersion: 4.8,
      rim: dark ? 0.50 : 0.78,
      hairline: 0.42,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LiquidGlassStyle &&
          tint == other.tint &&
          blur == other.blur &&
          bevel == other.bevel &&
          refraction == other.refraction &&
          saturation == other.saturation &&
          brightness == other.brightness &&
          dispersion == other.dispersion &&
          rim == other.rim &&
          hairline == other.hairline;

  @override
  int get hashCode => Object.hash(
        tint,
        blur,
        bevel,
        refraction,
        saturation,
        brightness,
        dispersion,
        rim,
        hairline,
      );
}

abstract final class _GlassShaderLoader {
  static ui.FragmentProgram? program;
  static bool _failed = false;
  static Future<void>? _pending;
  static final Set<VoidCallback> _listeners = {};

  static ui.FragmentProgram? acquire(VoidCallback onReady) {
    if (program != null || _failed || !ui.ImageFilter.isShaderFilterSupported) {
      return program;
    }
    _listeners.add(onReady);
    _pending ??= ui.FragmentProgram.fromAsset(_kGlassShaderAsset).then(
      (loaded) {
        program = loaded;
        final cbs = _listeners.toList();
        _listeners.clear();
        for (final cb in cbs) {
          cb();
        }
      },
      onError: (_) {
        _failed = true;
        _listeners.clear();
      },
    );
    return null;
  }

  static void release(VoidCallback onReady) => _listeners.remove(onReady);
}

/// Real GLSL Liquid Glass pane (Impeller `ImageFilter.compose(shader, blur)`)
/// with cached FragmentShader lifecycle, widget-local specular rim/hairline/glow,
/// and graceful blur fallback.
class LiquidGlassPane extends StatefulWidget {
  final Widget child;
  final LiquidGlassStyle style;
  final double borderRadius;
  final List<BoxShadow> shadows;
  final EdgeInsetsGeometry padding;
  final bool interactiveGlow;

  const LiquidGlassPane({
    super.key,
    required this.child,
    required this.style,
    this.borderRadius = FlCorner.full,
    this.shadows = const [],
    this.padding = EdgeInsets.zero,
    this.interactiveGlow = true,
  });

  @override
  State<LiquidGlassPane> createState() => _LiquidGlassPaneState();
}

class _LiquidGlassPaneState extends State<LiquidGlassPane>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glowCtrl;
  ui.FragmentShader? _shader;
  Offset? _touchLocal;
  Size? _measuredSize;
  bool _measureScheduled = false;

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      final obj = context.findRenderObject();
      if (obj is RenderBox && obj.hasSize && obj.size != _measuredSize) {
        setState(() => _measuredSize = obj.size);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 360),
    );
    _GlassShaderLoader.acquire(_onShaderReady);
  }

  void _onShaderReady() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _GlassShaderLoader.release(_onShaderReady);
    _shader?.dispose();
    _shader = null;
    _glowCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glassOn = LiquidGlassScope.of(context);
    final highQuality = LiquidGlassScope.highQualityOf(context);
    final scheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final effectiveRadius = BorderRadius.circular(widget.borderRadius);

    // Clean floating opaque fallback when user disables Liquid Glass in settings
    if (!glassOn) {
      final solidFill = widget.style.tint.a > 0.72
          ? widget.style.tint.withValues(alpha: 1.0)
          : FlSurfaceLevel.floatingOf(scheme.brightness).colorOf(scheme);
      return CustomPaint(
        painter: _OuterSuperellipseShadowPainter(
          borderRadius: effectiveRadius,
          shadows: widget.shadows,
        ),
        child: Container(
          padding: widget.padding,
          decoration: ShapeDecoration(
            color: solidFill,
            shape: FlShape.of(effectiveRadius),
          ),
          child: widget.child,
        ),
      );
    }

    final program = highQuality ? _GlassShaderLoader.program : null;

    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        final hasW = constraints.hasBoundedWidth && constraints.maxWidth.isFinite;
        final hasH = constraints.hasBoundedHeight && constraints.maxHeight.isFinite;
        if (!hasW || !hasH) {
          _scheduleMeasure();
        }
        final wDp = hasW ? constraints.maxWidth : (_measuredSize?.width ?? 96.0);
        final hDp = hasH ? constraints.maxHeight : (_measuredSize?.height ?? 44.0);

        return AnimatedBuilder(
          animation: _glowCtrl,
          builder: (context, child) {
            final glowStrength =
                widget.interactiveGlow ? _glowCtrl.value * 0.16 : 0.0;

            ui.ImageFilter filter;
            bool usingShader = false;

            if (program != null && ui.ImageFilter.isShaderFilterSupported) {
              final shader = _shader ??= program.fragmentShader();
              final s = widget.style;
              // Float slots 0 & 1 are uSize (auto-populated by ImageFilter.shader)
              shader
                ..setFloat(2, dpr)
                ..setFloat(3, widget.borderRadius)
                ..setFloat(4, s.bevel)
                ..setFloat(5, s.refraction)
                ..setFloat(6, wDp)
                ..setFloat(7, hDp)
                ..setFloat(8, s.saturation)
                ..setFloat(9, s.brightness)
                ..setFloat(10, s.tint.r)
                ..setFloat(11, s.tint.g)
                ..setFloat(12, s.tint.b)
                ..setFloat(13, s.tint.a)
                ..setFloat(14, s.dispersion)
                ..setFloat(15, 0.0);

              final shaderFilter = ui.ImageFilter.shader(shader);
              if (s.blur > 0.25) {
                filter = ui.ImageFilter.compose(
                  outer: shaderFilter,
                  inner: ui.ImageFilter.blur(
                    sigmaX: s.blur,
                    sigmaY: s.blur,
                    tileMode: TileMode.clamp,
                  ),
                );
              } else {
                filter = shaderFilter;
              }
              usingShader = true;
            } else {
              final blurSigma = widget.style.blur;
              filter = ui.ImageFilter.blur(
                sigmaX: blurSigma,
                sigmaY: blurSigma,
                tileMode: TileMode.clamp,
              );
            }

            return ClipRSuperellipse(
              borderRadius: effectiveRadius,
              child: BackdropFilter(
                filter: filter,
                child: CustomPaint(
                  // Always paint exact widget-local specular rim, hairline & touch glow
                  foregroundPainter: _SpecularGlassForegroundPainter(
                    borderRadius: effectiveRadius,
                    style: widget.style,
                    touch: _touchLocal,
                    glowStrength: glowStrength,
                    isDark: scheme.brightness == Brightness.dark,
                  ),
                  child: Container(
                    padding: widget.padding,
                    color: usingShader ? Colors.transparent : widget.style.tint,
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: widget.child,
        );
      },
    );

    if (widget.interactiveGlow) {
      content = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          _touchLocal = e.localPosition;
          _glowCtrl.forward();
        },
        onPointerMove: (e) {
          _touchLocal = e.localPosition;
          if (_glowCtrl.value > 0) setState(() {});
        },
        onPointerUp: (_) => _glowCtrl.reverse(),
        onPointerCancel: (_) => _glowCtrl.reverse(),
        child: content,
      );
    }

    if (widget.shadows.isEmpty) return content;

    return CustomPaint(
      painter: _OuterSuperellipseShadowPainter(
        borderRadius: effectiveRadius,
        shadows: widget.shadows,
      ),
      child: content,
    );
  }
}

/// Paints soft shadows strictly OUTSIDE a superellipse (`PathFillType.evenOdd`)
/// so translucent glass panes never look greyed-out by their own shadow.
class _OuterSuperellipseShadowPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final List<BoxShadow> shadows;

  const _OuterSuperellipseShadowPainter({
    required this.borderRadius,
    required this.shadows,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (shadows.isEmpty || size.isEmpty) return;
    final rect = Offset.zero & size;
    final shape = FlShape.of(borderRadius);
    double reach = 0;
    for (final s in shadows) {
      reach = math.max(reach, s.offset.distance + s.spreadRadius + s.blurRadius * 2.5);
    }
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rect.inflate(reach))
          ..addPath(shape.getOuterPath(rect), Offset.zero),
      );
    for (final shadow in shadows) {
      canvas.drawRSuperellipse(
        borderRadius.toRSuperellipse(
          rect.shift(shadow.offset).inflate(shadow.spreadRadius),
        ),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterSuperellipseShadowPainter old) =>
      old.borderRadius != borderRadius || !listEquals(old.shadows, shadows);
}

/// Widget-local directional specular rim highlight, crisp 0.67dp outer dark hairline,
/// and interactive touch-origin radial light bloom (aligned pixel-exact to the superellipse).
class _SpecularGlassForegroundPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final LiquidGlassStyle style;
  final Offset? touch;
  final double glowStrength;
  final bool isDark;

  const _SpecularGlassForegroundPainter({
    required this.borderRadius,
    required this.style,
    required this.touch,
    required this.glowStrength,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;

    // 1. Directional top/bottom & corner specular sheen (1.2dp crisp core + soft inner tail)
    if (style.rim > 0.005) {
      final peak = (style.rim * (isDark ? 0.56 : 0.94)).clamp(0.0, 1.0);
      final rimPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: peak),
            Colors.white.withValues(alpha: peak * 0.16),
            Colors.white.withValues(alpha: peak * 0.10),
            Colors.white.withValues(alpha: peak * 0.52),
          ],
          stops: const [0.0, 0.36, 0.68, 1.0],
        ).createShader(rect);
      canvas.drawRSuperellipse(
        borderRadius.toRSuperellipse(rect.deflate(0.75)),
        rimPaint,
      );

      // Soft inner specular tail along top edge
      final tailPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: peak * 0.22),
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: peak * 0.08),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect);
      canvas.drawRSuperellipse(
        borderRadius.toRSuperellipse(rect.deflate(2.0)),
        tailPaint,
      );
    }

    // 2. Crisp 0.67dp outer dark hairline defining glass silhouette
    if (style.hairline > 0.005) {
      canvas.drawRSuperellipse(
        borderRadius.toRSuperellipse(rect.deflate(0.33)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.67
          ..color = Colors.black.withValues(
            alpha: (style.hairline * (isDark ? 0.48 : 0.20)).clamp(0.0, 1.0),
          ),
      );
    }

    // 3. Interactive touch-origin radial light bloom
    if (glowStrength > 0.001 && touch != null) {
      final radius = math.max(size.longestSide * 0.65, 48.0);
      canvas.drawCircle(
        touch!,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: glowStrength * 1.15),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: touch!, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_SpecularGlassForegroundPainter old) =>
      old.style != style ||
      old.glowStrength != glowStrength ||
      old.touch != touch ||
      old.isDark != isDark ||
      old.borderRadius != borderRadius;
}

/// Floating 44x44 circular/pill Liquid Glass AppBar action button with ElasticPress swell.
class FlGlassBarButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? tintColor;
  final Color? foregroundColor;

  const FlGlassBarButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.label,
    this.onTap,
    this.tintColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = tintColor != null
        ? LiquidGlassStyle.tinted(scheme, tintColor!)
        : LiquidGlassStyle.regular(scheme);
    final fg = foregroundColor ?? scheme.onSurface;

    return Tooltip(
      message: tooltip,
      child: ElasticPress(
        onTap: onTap,
        allowDragPull: true,
        maxScaleBoost: 0.14,
        child: SizedBox(
          height: 44,
          width: label == null ? 44 : null,
          child: LiquidGlassPane(
            style: style,
            borderRadius: FlCorner.full,
            shadows: FlShadows.dock(context),
            padding: label == null
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: fg),
                if (label != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    label!,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
