import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/festive_service.dart';
import 'festive_textures.dart';
import 'snow_height_field.dart';

enum UiFrostKind {
  /// Large superellipse dashboard cards (e.g. Hero server card, CPU, Heatmap, Memory).
  dashboardCard,

  /// Inset-grouped list cards (e.g. Settings & Players groups).
  groupedCard,

  /// Floating circular or pill Liquid Glass top-bar buttons.
  glassPillButton,
}

/// Propagates active winter UI icing/snow state down to UI cards and glass buttons
/// without causing per-frame widget rebuilds.
class FestiveUiFrostScope extends InheritedWidget {
  final bool active;
  final FestiveIntensity intensity;
  final bool pureBlack;
  final ValueListenable<double> frostProgress;

  const FestiveUiFrostScope({
    super.key,
    required this.active,
    required this.intensity,
    required this.pureBlack,
    required this.frostProgress,
    required super.child,
  });

  static FestiveUiFrostScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FestiveUiFrostScope>();

  @override
  bool updateShouldNotify(FestiveUiFrostScope oldWidget) =>
      active != oldWidget.active ||
      intensity != oldWidget.intensity ||
      pureBlack != oldWidget.pureBlack ||
      frostProgress != oldWidget.frostProgress;
}

/// Wraps a UI surface (card or glass button) using [CustomPaint.foregroundPainter] so
/// layout constraints stay 100% identical while winter frost crystals cling directly to
/// the widget's corners/edges and snow accumulates naturally along its top contour.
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
  // 2 dedicated FragmentShader instances (left & right frosted corners of this widget)
  // so uniform buffers never collide and native handles stay valid through rasterization.
  List<ui.FragmentShader>? _cornerShaders;

  @override
  void dispose() {
    _disposeShaders();
    super.dispose();
  }

  void _disposeShaders() {
    final shaders = _cornerShaders;
    _cornerShaders = null;
    if (shaders != null) {
      for (final s in shaders) {
        s.dispose();
      }
    }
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
    final borderRadius = BorderRadius.circular(effectiveR);
    final superClip = borderRadius.toRSuperellipse(rect);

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

    // 2. Sculpted accumulating snow cap perched cleanly along the widget's top arc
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

    // 1a. Soft icy top frost sheen hugging only the upper lip of the widget
    final topGlazeH = isPill
        ? size.height * 0.44
        : math.min(size.height * 0.22, 26.0 * intensity.frostSizeScale);
    final glazeAlpha = ((isDark ? (pureBlack ? 0.12 : 0.18) : 0.20) * growth * opacityScale)
        .clamp(0.0, 0.34);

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

    // 1b. Realistic crystalline frost tucked tightly into the widget's rounded outer corners
    //     (strictly outside inner 18dp text/icon padding so titles, badges & icons stay razor-sharp!)
    final cornerW = isPill
        ? math.min(size.width * 0.38, 22.0 * intensity.frostSizeScale)
        : math.min(size.width * 0.19, 48.0 * intensity.frostSizeScale);
    final cornerH = isPill
        ? math.min(size.height * 0.56, 22.0 * intensity.frostSizeScale)
        : math.min(size.height * 0.34, 42.0 * intensity.frostSizeScale);

    final cornerOpacity = ((isDark ? (pureBlack ? 0.48 : 0.62) : 0.68) * opacityScale)
        .clamp(0.24, 0.84);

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
      // Hair-thin Canvas frost crystal fallback (properly scaled stroke widths!)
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

    // 1c. Crisp frozen-glass crystalline border rim hugging the entire widget outline
    final rimAlpha = ((isDark ? (pureBlack ? 0.44 : 0.58) : 0.68) * growth * opacityScale)
        .clamp(0.20, 0.86);
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isPill ? 1.3 : 1.5
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        [
          iceWhite.withValues(alpha: rimAlpha * (isDark ? 0.92 : 0.98)),
          iceBlue.withValues(alpha: rimAlpha * 0.78),
          iceBlue.withValues(alpha: rimAlpha * 0.28),
          iceBlue.withValues(alpha: rimAlpha * 0.52),
        ],
        const [0.0, 0.24, 0.68, 1.0],
      );

    if (isPill) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(0.7), Radius.circular(math.max(0, effectiveR - 0.7))),
        rimPaint,
      );
    } else {
      canvas.drawRSuperellipse(
        BorderRadius.circular(math.max(0, effectiveR - 0.7)).toRSuperellipse(rect.deflate(0.7)),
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
    final samples = isPill ? 24 : 48;
    final contour = isPill ? SnowContourKind.pill : SnowContourKind.superellipseCard;
    final baseCap = switch (kind) {
      UiFrostKind.dashboardCard => switch (intensity) {
          FestiveIntensity.subtle => 5.6,
          FestiveIntensity.balanced => 8.6,
          FestiveIntensity.vivid => 12.2,
        },
      UiFrostKind.groupedCard => switch (intensity) {
          FestiveIntensity.subtle => 4.6,
          FestiveIntensity.balanced => 7.0,
          FestiveIntensity.vivid => 9.8,
        },
      UiFrostKind.glassPillButton => switch (intensity) {
          FestiveIntensity.subtle => 2.8,
          FestiveIntensity.balanced => 4.2,
          FestiveIntensity.vivid => 5.8,
        },
    };

    final maxH = baseCap * snowScale;
    final depth = ((isPill ? 1.2 : 1.8) + progress * (maxH - (isPill ? 1.5 : 2.2)))
        .clamp(0.8, maxH * 0.90);

    final field = SnowHeightField(sampleCount: samples, maxHeight: maxH);
    field.seedInitial(
      seed: seed,
      baseDepth: depth,
      kind: contour,
    );

    // For compact pill buttons, shift snow cap slightly upward (-1.2dp) so top-bar labels/icons stay 100% clear
    if (isPill) {
      canvas.save();
      canvas.translate(0, -1.2);
    }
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
    if (isPill) {
      canvas.restore();
    }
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
