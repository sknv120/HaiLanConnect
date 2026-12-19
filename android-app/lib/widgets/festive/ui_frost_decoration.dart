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

/// Wraps a UI surface (card or glass button) so winter frost crystals cling directly
/// to the widget's own corners/edges and snow accumulates organically along its top arc.
/// Renders zero overhead when winter effects are inactive.
class FestiveUiFrostWrapper extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final scope = FestiveUiFrostScope.maybeOf(context);
    if (scope == null || !scope.active) {
      return child;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _UiElementFrostPainter(
                repaint: scope.frostProgress,
                progressListenable: scope.frostProgress,
                kind: kind,
                cornerRadius: cornerRadius,
                intensity: scope.intensity,
                isDark: isDark,
                pureBlack: scope.pureBlack,
                seed: seed,
                allowIcicles: allowIcicles,
                snowScale: snowScale,
              ),
            ),
          ),
        ),
      ],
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
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 18 || size.height < 18) return;
    final progress = progressListenable.value.clamp(0.0, 1.0);
    final frostGrowth = (0.38 + progress * 0.62).clamp(0.0, 1.0);
    final rect = Offset.zero & size;

    final isPill = kind == UiFrostKind.glassPillButton;
    final effectiveR = isPill
        ? math.min(size.height * 0.5, size.width * 0.5)
        : math.min(cornerRadius, math.min(size.width * 0.45, size.height * 0.45));
    final borderRadius = BorderRadius.circular(effectiveR);
    final superClip = borderRadius.toRSuperellipse(rect);

    // 1. Clipped UI-bound crystallization & frozen rim inside the widget's exact contour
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
      superClip: superClip,
    );
    canvas.restore();

    // 2. Sculpted accumulating snow cap perched directly on the widget's top arc (unclipped upward!)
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
    required RSuperellipse superClip,
  }) {
    final iceBlue = isDark
        ? (pureBlack ? const Color(0xFF8CCBF4) : const Color(0xFF9AD8FF))
        : const Color(0xFF4F9AD0);
    final iceWhite = isDark ? const Color(0xFFF0FAFF) : const Color(0xFFFFFFFF);
    final opacityScale = intensity.frostOpacityScale;

    // 1a. Cool crystalline frost glaze hugging top rim & outer corners of the UI widget
    final topGlazeH = isPill
        ? size.height * 0.56
        : math.min(size.height * 0.34, 42.0 * intensity.frostSizeScale);
    final glazeAlpha = ((isDark ? (pureBlack ? 0.14 : 0.20) : 0.22) * growth * opacityScale)
        .clamp(0.0, 0.38);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, topGlazeH),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, topGlazeH),
          [
            iceBlue.withValues(alpha: glazeAlpha),
            iceWhite.withValues(alpha: glazeAlpha * 0.32),
            iceBlue.withValues(alpha: 0.0),
          ],
          const [0.0, 0.42, 1.0],
        ),
    );

    // 1b. Frosted crystalline corner rime tucked cleanly inside the widget's top-left & top-right corners
    final cornerW = isPill
        ? math.min(size.width * 0.42, 26.0 * intensity.frostSizeScale)
        : math.min(size.width * 0.24, 58.0 * intensity.frostSizeScale);
    final cornerH = isPill
        ? math.min(size.height * 0.68, 28.0 * intensity.frostSizeScale)
        : math.min(size.height * 0.42, 52.0 * intensity.frostSizeScale);

    final cornerAlpha = ((isDark ? (pureBlack ? 0.48 : 0.64) : 0.72) * opacityScale)
        .clamp(0.22, 0.88);
    final haloPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final spinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    // Top-left & top-right frosted widget corners (plus subtle bottom corners on large cards)
    final corners = <({Offset origin, double sx, double sy, double w, double h, double weight})>[
      (origin: Offset.zero, sx: 1.0, sy: 1.0, w: cornerW, h: cornerH, weight: 1.0),
      (origin: Offset(size.width, 0), sx: -1.0, sy: 1.0, w: cornerW, h: cornerH, weight: 1.0),
      if (!isPill && size.height >= 86) ...[
        (
          origin: Offset(0, size.height),
          sx: 1.0,
          sy: -1.0,
          w: cornerW * 0.62,
          h: cornerH * 0.56,
          weight: 0.58,
        ),
        (
          origin: Offset(size.width, size.height),
          sx: -1.0,
          sy: -1.0,
          w: cornerW * 0.62,
          h: cornerH * 0.56,
          weight: 0.58,
        ),
      ],
    ];

    for (final c in corners) {
      canvas.save();
      canvas.translate(c.origin.dx, c.origin.dy);
      canvas.scale(c.sx, c.sy);

      // Soft frosted corner ice pocket
      final pocketR = math.max(c.w, c.h) * (0.72 + growth * 0.22);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, c.w, c.h),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            pocketR,
            [
              iceWhite.withValues(alpha: cornerAlpha * c.weight * (isDark ? 0.26 : 0.38)),
              iceBlue.withValues(alpha: cornerAlpha * c.weight * (isDark ? 0.22 : 0.30)),
              iceBlue.withValues(alpha: 0.0),
            ],
            const [0.0, 0.45, 1.0],
          ),
      );

      // Delicate feathered crystal veins growing inside the corner pocket
      for (final seg in _cornerPlumes) {
        if (seg.order > growth) continue;
        final reveal = ((growth - seg.order) / 0.16).clamp(0.0, 1.0);
        final sx = seg.start.dx * c.w;
        final sy = seg.start.dy * c.h;
        final ex = seg.end.dx * c.w;
        final ey = seg.end.dy * c.h;
        final alpha = (seg.density * reveal * cornerAlpha * c.weight * (isPill ? 0.65 : 0.80))
            .clamp(0.0, 0.85);
        final wPx = math.max(0.65, seg.width * math.min(c.w, c.h) * 1.15);

        haloPaint
          ..strokeWidth = wPx + (isDark ? 1.4 : 1.8)
          ..color = iceBlue.withValues(alpha: alpha * (isDark ? 0.36 : 0.52));
        canvas.drawLine(Offset(sx, sy), Offset(ex, ey), haloPaint);

        spinePaint
          ..strokeWidth = wPx
          ..color = Color.lerp(iceBlue, iceWhite, seg.facet)!.withValues(alpha: alpha);
        canvas.drawLine(Offset(sx, sy), Offset(ex, ey), spinePaint);
      }

      canvas.restore();
    }

    // 1c. Crisp frozen-glass crystalline border rim hugging the entire widget outline
    final rimAlpha = ((isDark ? (pureBlack ? 0.42 : 0.56) : 0.64) * growth * opacityScale)
        .clamp(0.18, 0.82);
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isPill ? 1.35 : 1.45
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        [
          iceWhite.withValues(alpha: rimAlpha * (isDark ? 0.92 : 0.96)),
          iceBlue.withValues(alpha: rimAlpha * 0.72),
          iceBlue.withValues(alpha: rimAlpha * 0.24),
          iceBlue.withValues(alpha: rimAlpha * 0.45),
        ],
        const [0.0, 0.26, 0.70, 1.0],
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
          FestiveIntensity.subtle => 6.4,
          FestiveIntensity.balanced => 9.8,
          FestiveIntensity.vivid => 13.4,
        },
      UiFrostKind.groupedCard => switch (intensity) {
          FestiveIntensity.subtle => 5.0,
          FestiveIntensity.balanced => 7.6,
          FestiveIntensity.vivid => 10.6,
        },
      UiFrostKind.glassPillButton => switch (intensity) {
          FestiveIntensity.subtle => 3.8,
          FestiveIntensity.balanced => 5.6,
          FestiveIntensity.vivid => 7.4,
        },
    };

    final maxH = baseCap * snowScale;
    final depth = ((isPill ? 1.4 : 2.0) + progress * (maxH - (isPill ? 1.8 : 2.6)))
        .clamp(0.9, maxH * 0.90);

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
