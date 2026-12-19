import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';
import 'festive/ui_frost_decoration.dart';

part 'liquid_glass_host.dart';

const _kGlassShaderAsset = 'shaders/hailan_glass.frag';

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

/// Optical style parameters for a [LiquidGlassPane].
@immutable
class LiquidGlassStyle {
  final Color tint;
  final double blur;
  final double bevel;
  final double refraction;
  final double saturation;
  final double brightness;
  final double dispersion;
  final double endShade;
  final double rim;
  final double hairline;

  const LiquidGlassStyle({
    required this.tint,
    this.blur = 8.0,
    this.bevel = 15.0,
    this.refraction = 22.0,
    this.saturation = 1.9,
    this.brightness = 1.02,
    this.dispersion = 0.0,
    this.endShade = 0.0,
    this.rim = 0.56,
    this.hairline = 0.30,
  });

  /// Eases optical refraction, tint, dispersion and rim smoothly from bare air (0)
  /// to full glass (1) without wrapping panes inside an OpacityLayer.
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
      endShade: endShade * amount,
      rim: rim * amount,
      hairline: hairline * amount,
    );
  }

  /// Floating navigation pill dock: luminous frosted crystal glass with bold edge bevel
  /// refraction so scrolling cards visibly bend along the curved glass rim.
  factory LiquidGlassStyle.pill(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return dark
        ? const LiquidGlassStyle(
            tint: Color(0x6E252832),
            blur: 9.0,
            bevel: 17.0,
            refraction: 26.0,
            saturation: 1.95,
            brightness: 1.14,
            dispersion: 0.0,
            rim: 0.46,
            hairline: 0.42,
          )
        : const LiquidGlassStyle(
            tint: Color(0x7CF7F8FC),
            blur: 9.0,
            bevel: 17.0,
            refraction: 26.0,
            saturation: 1.95,
            brightness: 1.03,
            dispersion: 0.0,
            rim: 0.74,
            hairline: 0.34,
          );
  }

  /// Floating top-bar circular/pill buttons and floating command bar.
  factory LiquidGlassStyle.regular(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return dark
        ? const LiquidGlassStyle(
            tint: Color(0x782A2E39),
            blur: 7.0,
            bevel: 14.0,
            refraction: 22.0,
            saturation: 2.05,
            brightness: 1.12,
            dispersion: 0.0,
            rim: 0.44,
            hairline: 0.44,
          )
        : const LiquidGlassStyle(
            tint: Color(0x82FFFFFF),
            blur: 7.0,
            bevel: 14.0,
            refraction: 22.0,
            saturation: 1.90,
            brightness: 1.03,
            dispersion: 0.0,
            rim: 0.68,
            hairline: 0.30,
          );
  }

  /// Status-tinted liquid glass pill (e.g. live server status in AppBar).
  factory LiquidGlassStyle.tinted(ColorScheme scheme, Color color) {
    final dark = scheme.brightness == Brightness.dark;
    return LiquidGlassStyle(
      tint: color.withValues(alpha: dark ? 0.66 : 0.76),
      blur: 6.0,
      bevel: 12.0,
      refraction: 16.0,
      saturation: 1.35,
      brightness: dark ? 1.06 : 1.01,
      dispersion: 0.0,
      rim: dark ? 0.34 : 0.50,
      hairline: dark ? 0.36 : 0.28,
    );
  }

  /// Clear outward-magnifying liquid droplet lens (dragged dock pill / held switch thumb).
  factory LiquidGlassStyle.lens(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return LiquidGlassStyle(
      tint: dark ? const Color(0x22FFFFFF) : const Color(0x1CFFFFFF),
      blur: 0.0,
      bevel: 6.5,
      refraction: -5.2,
      saturation: 1.15,
      brightness: dark ? 1.24 : 1.04,
      dispersion: 4.5,
      endShade: 0.045,
      rim: dark ? 0.52 : 0.80,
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
          endShade == other.endShade &&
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
        endShade,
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
    if (program != null || _failed) {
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

  static Future<void> preload() async {
    if (program != null || _failed) return;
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
    await _pending;
  }

  static void release(VoidCallback onReady) => _listeners.remove(onReady);
}

/// Zero-BackdropFilter Liquid Glass pane rendered from [HaiLanGlassHost]'s cached
/// offscreen backdrop atlas.
///
/// Benefits over BackdropFilter + ImageFilter.compose:
/// - Single-pass draw call with strict atlas-slot UV clamping (zero cyan/purple edge seams)
/// - Quantized 32px atlas + downsampled blur + dirty-key cache (locked 120fps on 8 Elite)
/// - Zero setState on pointer move (touch glow repaints via lightweight CustomPainter listenable)
class LiquidGlassPane extends StatefulWidget {
  final Widget child;
  final LiquidGlassStyle style;
  final double borderRadius;
  final List<BoxShadow> shadows;
  final EdgeInsetsGeometry padding;
  final bool interactiveGlow;

  /// Optional grouping token: panes sharing a [group] never force a second capture level.
  final Object? group;

  /// Inflates the cached backdrop capture slot around this pane (in dp) so scaling/bouncing
  /// under [ElasticPress] reuses the exact same capture without re-blurring on every frame.
  final double holdPadding;

  /// Optional explicit local hold rect (e.g. dock droplet holding the full dock bounds).
  final Rect? holdRect;

  /// Pre-compiles the Liquid Glass fragment shader (useful before golden/preview renders).
  static Future<void> preloadShader() => _GlassShaderLoader.preload();

  const LiquidGlassPane({
    super.key,
    required this.child,
    required this.style,
    this.borderRadius = FlCorner.full,
    this.shadows = const [],
    this.padding = EdgeInsets.zero,
    this.interactiveGlow = true,
    this.group,
    this.holdPadding = 0.0,
    this.holdRect,
  });

  @override
  State<LiquidGlassPane> createState() => _LiquidGlassPaneState();
}

class _LiquidGlassPaneState extends State<LiquidGlassPane>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glowCtrl;
  final ValueNotifier<Offset?> _touchNotifier = ValueNotifier<Offset?>(null);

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
    _glowCtrl.dispose();
    _touchNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glassOn = LiquidGlassScope.of(context);
    final highQuality = LiquidGlassScope.highQualityOf(context);
    final scheme = Theme.of(context).colorScheme;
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

    Widget content = _GlassSurfaceWidget(
      style: widget.style,
      borderRadius: effectiveRadius,
      shadows: widget.shadows,
      program: program,
      highQuality: highQuality,
      group: widget.group,
      holdPadding: widget.holdPadding,
      holdRect: widget.holdRect,
      child: ClipRSuperellipse(
        borderRadius: effectiveRadius,
        child: CustomPaint(
          foregroundPainter: _SpecularGlassForegroundPainter(
            borderRadius: effectiveRadius,
            style: widget.style,
            glowAnim: _glowCtrl,
            touchNotifier: _touchNotifier,
            interactiveGlow: widget.interactiveGlow,
            isDark: scheme.brightness == Brightness.dark,
          ),
          child: Padding(
            padding: widget.padding,
            child: widget.child,
          ),
        ),
      ),
    );

    if (widget.interactiveGlow) {
      content = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          _touchNotifier.value = e.localPosition;
          _glowCtrl.forward();
        },
        onPointerMove: (e) {
          // Mutating ValueNotifier repaints only the CustomPainter — zero widget rebuilds!
          if (_glowCtrl.value > 0.001) {
            _touchNotifier.value = e.localPosition;
          }
        },
        onPointerUp: (_) => _glowCtrl.reverse(),
        onPointerCancel: (_) => _glowCtrl.reverse(),
        child: content,
      );
    }

    return content;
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
    _paintOuterShadows(canvas, Offset.zero & size, borderRadius, shadows);
  }

  @override
  bool shouldRepaint(_OuterSuperellipseShadowPainter old) =>
      old.borderRadius != borderRadius || !listEquals(old.shadows, shadows);
}

void _paintOuterShadows(
  Canvas canvas,
  Rect rect,
  BorderRadius borderRadius,
  List<BoxShadow> shadows,
) {
  if (shadows.isEmpty || rect.isEmpty) return;
  final clamped = _clampRadius(borderRadius, rect.size);
  final shape = FlShape.of(clamped);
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
      clamped.toRSuperellipse(
        rect.shift(shadow.offset).inflate(shadow.spreadRadius),
      ),
      shadow.toPaint(),
    );
  }
  canvas.restore();
}

BorderRadius _clampRadius(BorderRadius radius, Size size) {
  final limit = Radius.circular(size.shortestSide / 2);
  return BorderRadius.only(
    topLeft: radius.topLeft.clamp(maximum: limit),
    topRight: radius.topRight.clamp(maximum: limit),
    bottomLeft: radius.bottomLeft.clamp(maximum: limit),
    bottomRight: radius.bottomRight.clamp(maximum: limit),
  );
}

/// Widget-local directional specular rim highlight, crisp 0.67dp outer dark hairline,
/// and interactive touch-origin radial light bloom (repaints directly via listenable).
class _SpecularGlassForegroundPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final LiquidGlassStyle style;
  final Animation<double> glowAnim;
  final ValueListenable<Offset?> touchNotifier;
  final bool interactiveGlow;
  final bool isDark;

  _SpecularGlassForegroundPainter({
    required this.borderRadius,
    required this.style,
    required this.glowAnim,
    required this.touchNotifier,
    required this.interactiveGlow,
    required this.isDark,
  }) : super(
          repaint: interactiveGlow
              ? Listenable.merge([glowAnim, touchNotifier])
              : null,
        );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final clamped = _clampRadius(borderRadius, size);

    // 1. Directional top/bottom & corner specular sheen (1.25dp crisp core + soft inner tail)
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
            Colors.white.withValues(alpha: peak * 0.54),
          ],
          stops: const [0.0, 0.36, 0.68, 1.0],
        ).createShader(rect);
      canvas.drawRSuperellipse(
        clamped.toRSuperellipse(rect.deflate(0.75)),
        rimPaint,
      );

      final tailPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: peak * 0.24),
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: peak * 0.09),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect);
      canvas.drawRSuperellipse(
        clamped.toRSuperellipse(rect.deflate(2.0)),
        tailPaint,
      );
    }

    // 2. Crisp 0.67dp outer dark hairline defining glass silhouette
    if (style.hairline > 0.005) {
      canvas.drawRSuperellipse(
        clamped.toRSuperellipse(rect.deflate(0.33)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.67
          ..color = Colors.black.withValues(
            alpha: (style.hairline * (isDark ? 0.48 : 0.20)).clamp(0.0, 1.0),
          ),
      );
    }

    // 3. Interactive touch-origin radial light bloom
    final glowStrength = interactiveGlow ? glowAnim.value * 0.16 : 0.0;
    final touch = touchNotifier.value;
    if (glowStrength > 0.001 && touch != null) {
      final radius = math.max(size.longestSide * 0.65, 48.0);
      canvas.drawCircle(
        touch,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: glowStrength * 1.15),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: touch, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_SpecularGlassForegroundPainter old) =>
      old.style != style ||
      old.isDark != isDark ||
      old.interactiveGlow != interactiveGlow ||
      old.borderRadius != borderRadius;
}

/// Floating 44x44 circular/pill Liquid Glass AppBar action button with ElasticPress swell.
class FlGlassBarButton extends StatelessWidget {
  static const Object _barGroup = Object();

  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? tintColor;
  final Color? foregroundColor;

  const FlGlassBarButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.label,
    this.onTap,
    this.onLongPress,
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

    final button = ElasticPress(
      onTap: onTap,
      onLongPress: onLongPress,
      allowDragPull: true,
      maxScaleBoost: 0.14,
      child: SizedBox(
        height: 44,
        width: label == null ? 44 : null,
        child: FestiveUiFrostWrapper(
          kind: UiFrostKind.glassPillButton,
          cornerRadius: 22.0,
          seed: (tooltip.hashCode ^ icon.codePoint).abs(),
          allowIcicles: false,
          snowScale: label == null ? 0.88 : 1.0,
          child: LiquidGlassPane(
            style: style,
            borderRadius: FlCorner.full,
            shadows: FlShadows.dock(context),
            group: _barGroup,
            holdPadding: 12.0,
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

    if (onLongPress != null) {
      return Semantics(button: true, label: tooltip, child: button);
    }
    return Tooltip(message: tooltip, child: button);
  }
}
