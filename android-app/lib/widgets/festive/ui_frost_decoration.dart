import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/festive_service.dart';
import 'festive_textures.dart';
import 'snow_height_field.dart';
import 'winter_scene.dart';

enum UiFrostKind {
  /// Large superellipse dashboard cards (e.g. Hero server card, CPU, Heatmap, Memory).
  dashboardCard,

  /// Inset-grouped list cards (e.g. Settings & Players groups).
  groupedCard,

  /// Floating circular or pill Liquid Glass top-bar buttons.
  glassPillButton,
}

/// Propagates active winter UI icing & physical dock snow state down to cards,
/// top-bar glass buttons, and [FlNavigationDock] without causing per-frame widget rebuilds.
class FestiveUiFrostScope extends InheritedWidget {
  final bool active;
  final FestiveIntensity intensity;
  final bool pureBlack;
  final ValueListenable<double> frostProgress;
  final SnowHeightField? dockSnow;
  final ValueListenable<int>? dockPaintTick;
  final double Function()? dockFrostGrowth;
  final double Function()? dockTimeSec;
  final List<FrostMeltSpot> Function()? dockMeltSpots;
  final ValueChanged<Rect?>? onDockRectChanged;

  const FestiveUiFrostScope({
    super.key,
    required this.active,
    required this.intensity,
    required this.pureBlack,
    required this.frostProgress,
    this.dockSnow,
    this.dockPaintTick,
    this.dockFrostGrowth,
    this.dockTimeSec,
    this.dockMeltSpots,
    this.onDockRectChanged,
    required super.child,
  });

  static FestiveUiFrostScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FestiveUiFrostScope>();

  @override
  bool updateShouldNotify(FestiveUiFrostScope oldWidget) =>
      active != oldWidget.active ||
      intensity != oldWidget.intensity ||
      pureBlack != oldWidget.pureBlack ||
      frostProgress != oldWidget.frostProgress ||
      dockSnow != oldWidget.dockSnow ||
      dockPaintTick != oldWidget.dockPaintTick;
}

/// Wraps a UI surface (card or glass button) using [CustomPaint.foregroundPainter] so
/// layout constraints stay 100% identical while winter frost crystals cling directly to
/// the widget's corners/edges and snow wraps naturally along its exact [PathMetric] contour.
class FestiveUiFrostWrapper extends StatefulWidget {
  final Widget child;
  final UiFrostKind kind;
  final double cornerRadius;
  final int seed;
  final bool allowIcicles;
  final double snowScale;

  const FestiveUiFrostWrapper({
    super.key,
    required this.child,
    required this.kind,
    required this.cornerRadius,
    this.seed = 20261219,
    this.allowIcicles = false,
    this.snowScale = 1.0,
  });

  @override
  State<FestiveUiFrostWrapper> createState() => _FestiveUiFrostWrapperState();
}

class _FestiveUiFrostWrapperState extends State<FestiveUiFrostWrapper> {
  List<ui.FragmentShader>? _cornerShaders;

  @override
  void dispose() {
    final shaders = _cornerShaders;
    _cornerShaders = null;
    if (shaders != null) {
      for (final s in shaders) {
        s.dispose();
      }
    }
    super.dispose();
  }

  List<ui.FragmentShader>? _ensureShaders() {
    if (!FestiveWinterAssets.isShaderReady) return null;
    _cornerShaders ??= List<ui.FragmentShader>.generate(
      2,
      (_) => FestiveWinterAssets.frostProgram!.fragmentShader(),
    );
    return _cornerShaders;
  }

  @override
  Widget build(BuildContext context) {
    final scope = FestiveUiFrostScope.maybeOf(context);
    if (scope == null || !scope.active) {
      return widget.child;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      foregroundPainter: _UiElementFrostPainter(
        repaint: scope.frostProgress,
        progressListenable: scope.frostProgress,
        kind: widget.kind,
        cornerRadius: widget.cornerRadius,
        intensity: scope.intensity,
        isDark: isDark,
        pureBlack: scope.pureBlack,
        seed: widget.seed,
        allowIcicles: widget.allowIcicles,
        snowScale: widget.snowScale,
        ensureShaders: _ensureShaders,
      ),
      child: widget.child,
    );
  }
}

class _UiElementFrostPainter extends CustomPainter {
  final ValueListenable<double> progressListenable;
  final UiFrostKind kind;
  final double cornerRadius;
  final FestiveIntensity intensity;
  final bool isDark;
  final bool pureBlack;
  final int seed;
  final bool allowIcicles;
  final double snowScale;
  final List<ui.FragmentShader>? Function() ensureShaders;

  static final List<FrostBranchSegment> _cornerPlumes =
      FestiveWinterAssets.generateCornerFrostBranches(1.0, seed: 20261219);

  _UiElementFrostPainter({
    required super.repaint,
    required this.progressListenable,
    required this.kind,
    required this.cornerRadius,
    required this.intensity,
    required this.isDark,
    required this.pureBlack,
    required this.seed,
    required this.allowIcicles,
    required this.snowScale,
    required this.ensureShaders,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 18 || size.height < 18) return;
    final progress = progressListenable.value.clamp(0.0, 1.0);
    final frostGrowth = (0.40 + progress * 0.60).clamp(0.0, 1.0);
    final rect = Offset.zero & size;

    final isPill = kind == UiFrostKind.glassPillButton;
    final effectiveR = isPill
        ? math.min(size.height * 0.5, size.width * 0.5)
        : math.min(cornerRadius, math.min(size.width * 0.45, size.height * 0.45));
    final superClip = BorderRadius.circular(effectiveR).toRSuperellipse(rect);

    // 1. Clipped UI-bound crystallization & frozen glass rim strictly inside the widget's contour
    canvas.save();
    if (isPill) {
      canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(effectiveR)));
    } else {
      canvas.clipRSuperellipse(superClip);
    }

    _paintUiFrostInterior(
      canvas,
      size,
      rect: rect,
      growth: frostGrowth,
      isPill: isPill,
      effectiveR: effectiveR,
    );
    canvas.restore();

    // 2. Exact PathMetric naturally-wrapped snow cap anchored flush onto the real top contour
    //    (zero artificial upward translate — base embeds ~0.8dp inside glass rim with zero gap!)
    _paintUiSnowCap(
      canvas,
      size,
      rect: rect,
      progress: progress,
      isPill: isPill,
      effectiveR: effectiveR,
    );
  }

  void _paintUiFrostInterior(
    Canvas canvas,
    Size size, {
    required Rect rect,
    required double growth,
    required bool isPill,
    required double effectiveR,
  }) {
    final iceBlue = isDark
        ? (pureBlack ? const Color(0xFF8CCBF4) : const Color(0xFF9AD8FF))
        : const Color(0xFF509AD0);
    final iceWhite = isDark ? const Color(0xFFF0FAFF) : const Color(0xFFFFFFFF);
    final opacityScale = intensity.frostOpacityScale;

    final topGlazeH = isPill
        ? size.height * 0.42
        : math.min(size.height * 0.20, 24.0 * intensity.frostSizeScale);
    final glazeAlpha = ((isDark ? (pureBlack ? 0.12 : 0.17) : 0.19) * growth * opacityScale)
        .clamp(0.0, 0.32);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, topGlazeH),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, topGlazeH),
          [
            iceBlue.withValues(alpha: glazeAlpha),
            iceWhite.withValues(alpha: glazeAlpha * 0.28),
            iceBlue.withValues(alpha: 0.0),
          ],
          const [0.0, 0.42, 1.0],
        ),
    );

    final cornerW = isPill
        ? math.min(size.width * 0.36, 20.0 * intensity.frostSizeScale)
        : math.min(size.width * 0.18, 46.0 * intensity.frostSizeScale);
    final cornerH = isPill
        ? math.min(size.height * 0.54, 20.0 * intensity.frostSizeScale)
        : math.min(size.height * 0.32, 40.0 * intensity.frostSizeScale);

    final cornerOpacity = ((isDark ? (pureBlack ? 0.46 : 0.60) : 0.66) * opacityScale)
        .clamp(0.22, 0.82);

    final patches = <({Rect rect, double code})>[
      (rect: Rect.fromLTWH(0, 0, cornerW, cornerH), code: 0.0),
      (rect: Rect.fromLTWH(size.width - cornerW, 0, cornerW, cornerH), code: 1.0),
    ];

    final shaders = ensureShaders();
    if (shaders != null && FestiveWinterAssets.frostDataImage != null) {
      final frostImg = FestiveWinterAssets.frostDataImage!;
      for (int i = 0; i < patches.length; i++) {
        final pr = patches[i].rect;
        final shader = shaders[i];
        shader
          ..setImageSampler(0, frostImg)
          ..setFloat(0, pr.left)
          ..setFloat(1, pr.top)
          ..setFloat(2, pr.width)
          ..setFloat(3, pr.height)
          ..setFloat(4, growth)
          ..setFloat(5, (seed % 97) * 0.13)
          ..setFloat(6, cornerOpacity)
          ..setFloat(7, patches[i].code)
          ..setFloat(8, iceBlue.r)
          ..setFloat(9, iceBlue.g)
          ..setFloat(10, iceBlue.b)
          ..setFloat(11, isDark ? 1.0 : 0.0)
          ..setFloat(12, iceWhite.r)
          ..setFloat(13, iceWhite.g)
          ..setFloat(14, iceWhite.b)
          ..setFloat(15, pureBlack ? 0.65 : 1.0);
        for (int s = 0; s < 4; s++) {
          final slot = 16 + s * 4;
          shader
            ..setFloat(slot, -999.0)
            ..setFloat(slot + 1, -999.0)
            ..setFloat(slot + 2, 1.0)
            ..setFloat(slot + 3, 0.0);
        }
        canvas.drawRect(pr, Paint()..shader = shader);
      }
    } else {
      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;
      final spinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;

      for (final p in patches) {
        final pr = p.rect;
        final flipX = p.code == 1.0;
        canvas.save();
        canvas.translate(flipX ? pr.right : pr.left, pr.top);
        canvas.scale(flipX ? -1.0 : 1.0, 1.0);

        final pocketR = math.max(pr.width, pr.height) * (0.68 + growth * 0.20);
        canvas.drawRect(
          Rect.fromLTWH(0, 0, pr.width, pr.height),
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              pocketR,
              [
                iceBlue.withValues(alpha: cornerOpacity * (isDark ? 0.30 : 0.36)),
                iceBlue.withValues(alpha: 0.0),
              ],
            ),
        );

        for (final seg in _cornerPlumes) {
          if (seg.order > growth) continue;
          final reveal = ((growth - seg.order) / 0.16).clamp(0.0, 1.0);
          final sx = seg.start.dx * pr.width;
          final sy = seg.start.dy * pr.height;
          final ex = seg.end.dx * pr.width;
          final ey = seg.end.dy * pr.height;
          final alpha = (seg.density * reveal * cornerOpacity * 0.72).clamp(0.0, 0.80);
          final wPx = (seg.width * math.min(pr.width, pr.height) * 1.4).clamp(0.55, 1.35);

          haloPaint
            ..strokeWidth = wPx + 1.0
            ..color = iceBlue.withValues(alpha: alpha * (isDark ? 0.35 : 0.48));
          canvas.drawLine(Offset(sx, sy), Offset(ex, ey), haloPaint);

          spinePaint
            ..strokeWidth = wPx
            ..color = Color.lerp(iceBlue, iceWhite, seg.facet)!.withValues(alpha: alpha);
          canvas.drawLine(Offset(sx, sy), Offset(ex, ey), spinePaint);
        }
        canvas.restore();
      }
    }

    final rimAlpha = ((isDark ? (pureBlack ? 0.42 : 0.56) : 0.66) * growth * opacityScale)
        .clamp(0.20, 0.84);
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isPill ? 1.25 : 1.45
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        [
          iceWhite.withValues(alpha: rimAlpha * (isDark ? 0.90 : 0.96)),
          iceBlue.withValues(alpha: rimAlpha * 0.76),
          iceBlue.withValues(alpha: rimAlpha * 0.26),
          iceBlue.withValues(alpha: rimAlpha * 0.50),
        ],
        const [0.0, 0.24, 0.68, 1.0],
      );

    if (isPill) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(0.65), Radius.circular(math.max(0, effectiveR - 0.65))),
        rimPaint,
      );
    } else {
      canvas.drawRSuperellipse(
        BorderRadius.circular(math.max(0, effectiveR - 0.65)).toRSuperellipse(rect.deflate(0.65)),
        rimPaint,
      );
    }
  }

  void _paintUiSnowCap(
    Canvas canvas,
    Size size, {
    required Rect rect,
    required double progress,
    required bool isPill,
    required double effectiveR,
  }) {
    final samples = isPill ? 28 : 52;
    final contour = isPill ? SnowContourKind.pill : SnowContourKind.superellipseCard;
    final baseCap = switch (kind) {
      UiFrostKind.dashboardCard => switch (intensity) {
          FestiveIntensity.subtle => 5.4,
          FestiveIntensity.balanced => 8.4,
          FestiveIntensity.vivid => 11.8,
        },
      UiFrostKind.groupedCard => switch (intensity) {
          FestiveIntensity.subtle => 4.4,
          FestiveIntensity.balanced => 6.8,
          FestiveIntensity.vivid => 9.6,
        },
      UiFrostKind.glassPillButton => switch (intensity) {
          FestiveIntensity.subtle => 2.6,
          FestiveIntensity.balanced => 3.9,
          FestiveIntensity.vivid => 5.4,
        },
    };

    final maxH = baseCap * snowScale;
    final depth = ((isPill ? 1.2 : 1.9) + progress * (maxH - (isPill ? 1.5 : 2.3)))
        .clamp(0.8, maxH * 0.90);

    final field = SnowHeightField(sampleCount: samples, maxHeight: maxH);
    field.seedInitial(
      seed: seed,
      baseDepth: depth,
      kind: contour,
    );

    SnowCapRenderer.paintSnowCap(
      canvas,
      rect: rect,
      field: field,
      kind: contour,
      cornerRadius: effectiveR,
      isDark: isDark,
      pureBlack: pureBlack,
      drawIcicles: allowIcicles && !isPill && progress >= 0.35,
    );
  }

  @override
  bool shouldRepaint(covariant _UiElementFrostPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.cornerRadius != cornerRadius ||
      oldDelegate.intensity != intensity ||
      oldDelegate.isDark != isDark ||
      oldDelegate.pureBlack != pureBlack ||
      oldDelegate.seed != seed ||
      oldDelegate.allowIcicles != allowIcicles ||
      oldDelegate.snowScale != snowScale;
}

/// Renders GLSL crystalline ice frost AND live physical accumulating snowdrifts
/// DIRECTLY INSIDE [FlNavigationDock]'s own [Transform] & [AnimatedSlide] so the frost
/// and snow remain 100% pixel-locked to the real dock silhouette across all ROMs & drags.
class FestiveDockFrostLayer extends StatefulWidget {
  const FestiveDockFrostLayer({super.key});

  @override
  State<FestiveDockFrostLayer> createState() => _FestiveDockFrostLayerState();
}

class _FestiveDockFrostLayerState extends State<FestiveDockFrostLayer> {
  final GlobalKey _measureKey = GlobalKey();
  List<ui.FragmentShader>? _dockShaders;
  Rect? _lastReportedRect;
  bool _measureScheduled = false;

  @override
  void dispose() {
    final shaders = _dockShaders;
    _dockShaders = null;
    if (shaders != null) {
      for (final s in shaders) {
        s.dispose();
      }
    }
    super.dispose();
  }

  List<ui.FragmentShader>? _ensureShaders() {
    if (!FestiveWinterAssets.isShaderReady) return null;
    _dockShaders ??= List<ui.FragmentShader>.generate(
      2,
      (_) => FestiveWinterAssets.frostProgram!.fragmentShader(),
    );
    return _dockShaders;
  }

  void _scheduleDockRectReport(ValueChanged<Rect?>? callback) {
    if (callback == null || _measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      final ro = _measureKey.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) return;
      final topLeft = ro.localToGlobal(Offset.zero);
      final next = topLeft & ro.size;
      if (_lastReportedRect == null ||
          (_lastReportedRect!.left - next.left).abs() > 0.5 ||
          (_lastReportedRect!.top - next.top).abs() > 0.5 ||
          (_lastReportedRect!.width - next.width).abs() > 0.5 ||
          (_lastReportedRect!.height - next.height).abs() > 0.5) {
        _lastReportedRect = next;
        callback(next);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = FestiveUiFrostScope.maybeOf(context);
    if (scope == null || !scope.active || scope.dockSnow == null) {
      return const SizedBox.shrink();
    }

    _scheduleDockRectReport(scope.onDockRectChanged);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return IgnorePointer(
      child: KeyedSubtree(
        key: _measureKey,
        child: CustomPaint(
          painter: _DockFrostAndSnowPainter(
            repaint: scope.dockPaintTick ?? scope.frostProgress,
            dockSnow: scope.dockSnow!,
            intensity: scope.intensity,
            isDark: isDark,
            pureBlack: scope.pureBlack,
            frostGrowthProvider: scope.dockFrostGrowth ?? () => 0.72,
            timeSecProvider: scope.dockTimeSec ?? () => 0.0,
            meltSpotsProvider: scope.dockMeltSpots ?? () => const [],
            dockScreenOrigin: () => _lastReportedRect?.topLeft ?? Offset.zero,
            ensureShaders: _ensureShaders,
          ),
        ),
      ),
    );
  }
}

class _DockFrostAndSnowPainter extends CustomPainter {
  final SnowHeightField dockSnow;
  final FestiveIntensity intensity;
  final bool isDark;
  final bool pureBlack;
  final double Function() frostGrowthProvider;
  final double Function() timeSecProvider;
  final List<FrostMeltSpot> Function() meltSpotsProvider;
  final Offset Function() dockScreenOrigin;
  final List<ui.FragmentShader>? Function() ensureShaders;

  static final List<FrostBranchSegment> _fallbackPlumes =
      FestiveWinterAssets.generateCornerFrostBranches(1.0, seed: 20261219);

  _DockFrostAndSnowPainter({
    required super.repaint,
    required this.dockSnow,
    required this.intensity,
    required this.isDark,
    required this.pureBlack,
    required this.frostGrowthProvider,
    required this.timeSecProvider,
    required this.meltSpotsProvider,
    required this.dockScreenOrigin,
    required this.ensureShaders,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 16 || size.height <= 12) return;
    final rect = Offset.zero & size;
    final r = size.height * 0.5;
    final capsule = RRect.fromRectAndRadius(rect, Radius.circular(r));
    final growth = frostGrowthProvider().clamp(0.0, 1.0);
    final timeSec = timeSecProvider();
    final meltSpots = meltSpotsProvider();
    final origin = dockScreenOrigin();

    final opacityScale = intensity.frostOpacityScale;
    final baseOpacity = ((isDark ? (pureBlack ? 0.56 : 0.72) : 0.80) * opacityScale)
        .clamp(0.24, 0.90);
    final iceBlue = isDark ? const Color(0xFF9CD8FF) : const Color(0xFF529AD0);
    final iceWhite = isDark ? const Color(0xFFF0FAFF) : const Color(0xFFFFFFFF);

    // 1. Clipped GLSL crystalline frost + frozen rim hugging the real dock capsule
    canvas.save();
    canvas.clipRRect(capsule);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.46),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height * 0.46),
          [
            iceBlue.withValues(alpha: baseOpacity * growth * (isDark ? 0.22 : 0.26)),
            iceBlue.withValues(alpha: 0.0),
          ],
        ),
    );

    final patchW = math.min(size.width * 0.33, 114.0 * intensity.frostSizeScale);
    final patches = <({Rect rect, double code})>[
      (rect: Rect.fromLTWH(0, 0, patchW, size.height), code: 0.0),
      (rect: Rect.fromLTWH(size.width - patchW, 0, patchW, size.height), code: 1.0),
    ];

    final shaders = ensureShaders();
    if (shaders != null && FestiveWinterAssets.frostDataImage != null) {
      final frostImg = FestiveWinterAssets.frostDataImage!;
      for (int pIdx = 0; pIdx < patches.length; pIdx++) {
        final pr = patches[pIdx].rect;
        final shader = shaders[pIdx];
        shader
          ..setImageSampler(0, frostImg)
          ..setFloat(0, pr.left)
          ..setFloat(1, pr.top)
          ..setFloat(2, pr.width)
          ..setFloat(3, pr.height)
          ..setFloat(4, growth)
          ..setFloat(5, timeSec)
          ..setFloat(6, baseOpacity)
          ..setFloat(7, patches[pIdx].code)
          ..setFloat(8, iceBlue.r)
          ..setFloat(9, iceBlue.g)
          ..setFloat(10, iceBlue.b)
          ..setFloat(11, isDark ? 1.0 : 0.0)
          ..setFloat(12, iceWhite.r)
          ..setFloat(13, iceWhite.g)
          ..setFloat(14, iceWhite.b)
          ..setFloat(15, pureBlack ? 0.65 : 1.0);

        for (int s = 0; s < 4; s++) {
          final slot = 16 + s * 4;
          if (s < meltSpots.length) {
            final m = meltSpots[s];
            // Convert screen-space melt spot into dock-local coordinates!
            shader
              ..setFloat(slot, m.x - origin.dx)
              ..setFloat(slot + 1, m.y - origin.dy)
              ..setFloat(slot + 2, m.radius)
              ..setFloat(slot + 3, m.strength);
          } else {
            shader
              ..setFloat(slot, -999.0)
              ..setFloat(slot + 1, -999.0)
              ..setFloat(slot + 2, 1.0)
              ..setFloat(slot + 3, 0.0);
          }
        }
        canvas.drawRect(pr, Paint()..shader = shader);
      }
    } else {
      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;
      final spinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;
      for (final patch in patches) {
        final pr = patch.rect;
        final flipX = patch.code == 1.0;
        canvas.save();
        canvas.translate(flipX ? pr.right : pr.left, pr.top);
        canvas.scale(flipX ? -1.0 : 1.0, 1.0);
        for (final seg in _fallbackPlumes) {
          if (seg.order > growth) continue;
          final reveal = ((growth - seg.order) / 0.14).clamp(0.0, 1.0);
          final sx = seg.start.dx * pr.width;
          final sy = seg.start.dy * pr.height;
          final ex = seg.end.dx * pr.width;
          final ey = seg.end.dy * pr.height;
          final alpha = (seg.density * reveal * baseOpacity * 0.78).clamp(0.0, 0.85);
          final wPx = (seg.width * math.min(pr.width, pr.height) * 1.3).clamp(0.55, 1.35);
          haloPaint
            ..strokeWidth = wPx + 1.0
            ..color = iceBlue.withValues(alpha: alpha * (isDark ? 0.36 : 0.50));
          canvas.drawLine(Offset(sx, sy), Offset(ex, ey), haloPaint);
          spinePaint
            ..strokeWidth = wPx
            ..color = Color.lerp(iceBlue, iceWhite, seg.facet)!.withValues(alpha: alpha);
          canvas.drawLine(Offset(sx, sy), Offset(ex, ey), spinePaint);
        }
        canvas.restore();
      }
    }

    // Crisp frozen crystalline rim stroke hugging the exact capsule outline
    final rimAlpha = (baseOpacity * growth * (isDark ? 0.70 : 0.78)).clamp(0.20, 0.86);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.75), Radius.circular(math.max(0.0, r - 0.75))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          [
            iceWhite.withValues(alpha: rimAlpha),
            iceBlue.withValues(alpha: rimAlpha * 0.72),
            iceBlue.withValues(alpha: rimAlpha * 0.45),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
    canvas.restore();

    // 2. Exact-contour physical accumulating snowdrifts + overhangs + icicles on dock top arc!
    SnowCapRenderer.paintSnowCap(
      canvas,
      rect: rect,
      field: dockSnow,
      kind: SnowContourKind.pill,
      isDark: isDark,
      pureBlack: pureBlack,
      drawIcicles: true,
    );
  }

  @override
  bool shouldRepaint(covariant _DockFrostAndSnowPainter oldDelegate) =>
      oldDelegate.dockSnow != dockSnow ||
      oldDelegate.intensity != intensity ||
      oldDelegate.isDark != isDark ||
      oldDelegate.pureBlack != pureBlack;
}
