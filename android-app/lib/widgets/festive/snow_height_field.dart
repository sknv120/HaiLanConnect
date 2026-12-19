import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

enum SnowContourKind {
  /// Full capsule (height / 2 circular end-caps, matching FlNavigationDock).
  pill,

  /// Superellipse rounded top card (matching FlDashboardCard 34dp corners).
  superellipseCard,
}

/// 1D physical snow heightfield attached to a UI surface top contour.
/// Snow accumulates organically where flakes land, settles gently via double-buffered
/// Laplacian diffusion, and can be brushed away or shaken loose by user interaction.
class SnowHeightField {
  final int sampleCount;
  final Float32List heights;
  final Float32List _scratch;
  double maxHeight;

  bool _dirty = true;
  double _avgDepth = 0.0;
  double _smoothAccum = 0.0;

  static const List<double> _depositKernel = [
    0.06,
    0.24,
    0.70,
    1.00,
    0.70,
    0.24,
    0.06,
  ];

  SnowHeightField({
    this.sampleCount = 64,
    this.maxHeight = 14.5,
  })  : heights = Float32List(sampleCount),
        _scratch = Float32List(sampleCount);

  bool get isDirty => _dirty;
  double get averageDepth => _avgDepth;

  void markClean() => _dirty = false;

  /// Computes exact top-surface Y coordinate for a horizontal [x] on [rect].
  static double surfaceYForRect(
    Rect rect,
    double x, {
    required SnowContourKind kind,
    double cornerRadius = 34.0,
  }) {
    if (rect.width <= 0 || rect.height <= 0) return rect.top;
    if (kind == SnowContourKind.pill) {
      final r = math.min(rect.height * 0.5, rect.width * 0.5);
      final cx = x.clamp(rect.left + r, rect.right - r).toDouble();
      final dx = x - cx;
      return rect.top + r - math.sqrt(math.max(0.0, r * r - dx * dx));
    }
    // Superellipse (squircle, n ≈ 4.6 matching FlShape continuous rounded rectangle)
    final r = math.min(cornerRadius, math.min(rect.width * 0.45, rect.height * 0.45));
    final leftFlat = rect.left + r;
    final rightFlat = rect.right - r;
    if (x >= leftFlat && x <= rightFlat) return rect.top;
    final dx = x < leftFlat ? (leftFlat - x) : (x - rightFlat);
    final nx = (dx / math.max(r, 1.0)).clamp(0.0, 1.0);
    const n = 4.6;
    final ny = math.pow(math.max(0.0, 1.0 - math.pow(nx, n)), 1.0 / n).toDouble();
    return rect.top + r * (1.0 - ny);
  }

  /// Taper multiplier (0..1) reflecting how well snow sticks near steep curved corners.
  static double slopeHoldFactor(double t, SnowContourKind kind) {
    final edgeBand = kind == SnowContourKind.pill ? 0.105 : 0.085;
    if (t < edgeBand) {
      return Curves.easeOut.transform((t / edgeBand).clamp(0.0, 1.0));
    }
    if (t > 1.0 - edgeBand) {
      return Curves.easeOut.transform(((1.0 - t) / edgeBand).clamp(0.0, 1.0));
    }
    return 1.0;
  }

  /// Seeds a natural, gently undulating initial layer of snow so winter looks
  /// charming on first frame while leaving ample headroom to pile up noticeably deeper.
  void seedInitial({
    int seed = 20261219,
    double baseDepth = 2.6,
    SnowContourKind kind = SnowContourKind.pill,
  }) {
    final rng = math.Random(seed);
    final phaseA = rng.nextDouble() * math.pi * 2;
    final phaseB = rng.nextDouble() * math.pi * 2;
    final phaseC = rng.nextDouble() * math.pi * 2;

    for (int i = 0; i < sampleCount; i++) {
      final t = i / (sampleCount - 1);
      final hold = slopeHoldFactor(t, kind);
      final drift = 1.0 +
          0.32 * math.sin(t * math.pi * 2.6 + phaseA) +
          0.20 * math.sin(t * math.pi * 5.8 + phaseB) +
          0.11 * math.cos(t * math.pi * 10.2 + phaseC);
      heights[i] = (baseDepth * drift * hold).clamp(0.0, maxHeight * hold);
    }
    _recomputeAverage();
    _dirty = true;
  }

  /// Clears all snow back to zero (or a minimal dusting when [residual] > 0).
  void clear({double residual = 0.0}) {
    for (int i = 0; i < sampleCount; i++) {
      heights[i] = residual;
    }
    _recomputeAverage();
    _dirty = true;
  }

  /// Returns interpolated snow height at normalized horizontal coordinate [t] in [0, 1].
  double heightAtNormalized(double t) {
    final clamped = t.clamp(0.0, 1.0);
    final f = clamped * (sampleCount - 1);
    final i0 = f.floor().clamp(0, sampleCount - 1);
    final i1 = math.min(sampleCount - 1, i0 + 1);
    final frac = f - i0;
    return heights[i0] * (1.0 - frac) + heights[i1] * frac;
  }

  /// Deposits snow mass at normalized position [t] using a 7-tap Gaussian kernel.
  /// Respects corner slope retention so edges taper naturally while drifts pile up deeper.
  void depositNormalized(
    double t,
    double mass, {
    SnowContourKind kind = SnowContourKind.pill,
  }) {
    if (mass <= 0) return;
    final center = (t.clamp(0.0, 1.0) * (sampleCount - 1)).round();
    for (int k = -3; k <= 3; k++) {
      final idx = center + k;
      if (idx < 0 || idx >= sampleCount) continue;
      final sampleT = idx / (sampleCount - 1);
      final hold = slopeHoldFactor(sampleT, kind);
      if (hold <= 0.02) continue;
      final localMax = maxHeight * hold;
      // Slightly faster growth while snow is still shallow, smooth asymptotic approach near cap
      final fillRatio = (heights[idx] / math.max(localMax, 0.1)).clamp(0.0, 1.0);
      final gain = mass * _depositKernel[k + 3] * hold * (1.0 - fillRatio * 0.42);
      heights[idx] = math.min(localMax, heights[idx] + gain);
    }
    _recomputeAverage();
    _dirty = true;
  }

  /// Gently diffuses snow laterally (~12Hz) so piles settle into soft organic drifts
  /// without eroding away over time.
  void stepSettle(
    double dt, {
    SnowContourKind kind = SnowContourKind.pill,
    double diffusionK = 0.042,
  }) {
    _smoothAccum += dt;
    if (_smoothAccum < 0.08) return;
    final passes = (_smoothAccum / 0.08).floor().clamp(1, 3);
    _smoothAccum -= passes * 0.08;

    for (int p = 0; p < passes; p++) {
      _scratch[0] = heights[0];
      _scratch[sampleCount - 1] = heights[sampleCount - 1];
      for (int i = 1; i < sampleCount - 1; i++) {
        final h = heights[i];
        final lap = heights[i - 1] + heights[i + 1] - 2.0 * h;
        final hold = slopeHoldFactor(i / (sampleCount - 1), kind);
        _scratch[i] = (h + diffusionK * lap).clamp(0.0, maxHeight * hold);
      }
      for (int i = 0; i < sampleCount; i++) {
        heights[i] = _scratch[i];
      }
    }
    _recomputeAverage();
    _dirty = true;
  }

  /// Brushes snow away around normalized horizontal coordinate [t] with normalized
  /// half-width [normRadius], removing up to [removeFraction] (0..1) of snow thickness.
  /// Returns the total snow mass dislodged so callers can spawn matching snow-crumb bursts.
  double brushNormalized(double t, double normRadius, double removeFraction) {
    if (normRadius <= 0 || removeFraction <= 0) return 0.0;
    double removed = 0.0;
    for (int i = 0; i < sampleCount; i++) {
      final sampleT = i / (sampleCount - 1);
      final dist = (sampleT - t).abs();
      if (dist > normRadius) continue;
      final falloff = math.cos((dist / normRadius) * math.pi * 0.5);
      final take = heights[i] * removeFraction * falloff * falloff;
      if (take > 0.01) {
        heights[i] = math.max(0.0, heights[i] - take);
        removed += take;
      }
    }
    if (removed > 0.01) {
      _recomputeAverage();
      _dirty = true;
    }
    return removed;
  }

  void _recomputeAverage() {
    double sum = 0.0;
    for (int i = 0; i < sampleCount; i++) {
      sum += heights[i];
    }
    _avgDepth = sum / sampleCount;
  }
}

/// Renders a tactile, sculpted 4-pass snow cap + overhangs + translucent icicles
/// that hugs a pill or superellipse top contour and stays crisp in Light, Dark, and Pure Black themes.
abstract final class SnowCapRenderer {
  // Tab-gap normalized horizontal anchors for 4-tab dock (icons sit at 0.125, 0.375, 0.625, 0.875)
  static const List<double> _dockOverhangAnchors = [0.245, 0.505, 0.755];
  static const List<double> _cardOverhangAnchors = [0.18, 0.52, 0.82];

  static void paintSnowCap(
    Canvas canvas, {
    required Rect rect,
    required SnowHeightField field,
    required SnowContourKind kind,
    required bool isDark,
    required bool pureBlack,
    double cornerRadius = 34.0,
    bool drawIcicles = true,
  }) {
    if (rect.width <= 12 || rect.height <= 8) return;
    if (field.averageDepth <= 0.15) return;

    final n = field.sampleCount;
    final bool isCompactCircle = kind == SnowContourKind.pill && rect.width <= 64.0;
    final edgeStart = isCompactCircle
        ? 0.14
        : (kind == SnowContourKind.pill ? 0.035 : 0.025);
    final edgeEnd = 1.0 - edgeStart;

    final topPts = List<Offset>.filled(n, Offset.zero);
    final botPts = List<Offset>.filled(n, Offset.zero);
    final overhangs = isCompactCircle
        ? const <double>[0.50]
        : (kind == SnowContourKind.pill
            ? _dockOverhangAnchors
            : _cardOverhangAnchors);

    double minTopY = rect.top;
    double maxBotY = rect.top + 4.0;

    for (int i = 0; i < n; i++) {
      final frac = i / (n - 1);
      final t = edgeStart + (edgeEnd - edgeStart) * frac;
      final x = rect.left + rect.width * t;
      final baseY = SnowHeightField.surfaceYForRect(
        rect,
        x,
        kind: kind,
        cornerRadius: cornerRadius,
      );
      final h = field.heights[i];
      final topY = baseY - h;

      // Natural snow lip draping gently 1.2..4.2dp over glass edge with soft bumps at gap anchors
      double drape = h > 0.4 ? (1.1 + math.min(h * 0.20, 2.2)) : 0.0;
      for (int a = 0; a < overhangs.length; a++) {
        final anchor = overhangs[a];
        final d = ((t - anchor) / 0.048).abs();
        if (d < 1.0 && h > 1.8) {
          final bell = math.cos(d * math.pi * 0.5);
          drape += bell * bell * math.min(h * 0.34, 3.8);
        }
      }
      final botY = baseY + drape;
      topPts[i] = Offset(x, topY);
      botPts[i] = Offset(x, botY);
      if (topY < minTopY) minTopY = topY;
      if (botY > maxBotY) maxBotY = botY;
    }

    // Build smooth closed snow silhouette path using quadratic midpoint splines
    final bodyPath = Path()..moveTo(topPts.first.dx, topPts.first.dy);
    for (int i = 1; i < n - 1; i++) {
      final mid = Offset(
        (topPts[i].dx + topPts[i + 1].dx) * 0.5,
        (topPts[i].dy + topPts[i + 1].dy) * 0.5,
      );
      bodyPath.quadraticBezierTo(topPts[i].dx, topPts[i].dy, mid.dx, mid.dy);
    }
    bodyPath.lineTo(topPts.last.dx, topPts.last.dy);
    bodyPath.lineTo(botPts.last.dx, botPts.last.dy);
    for (int i = n - 2; i >= 1; i--) {
      final mid = Offset(
        (botPts[i].dx + botPts[i - 1].dx) * 0.5,
        (botPts[i].dy + botPts[i - 1].dy) * 0.5,
      );
      bodyPath.quadraticBezierTo(botPts[i].dx, botPts[i].dy, mid.dx, mid.dy);
    }
    bodyPath.lineTo(botPts.first.dx, botPts.first.dy);
    bodyPath.close();

    // Build separate top sheen curve & lower rim curve
    final topEdgePath = Path()..moveTo(topPts[2].dx, topPts[2].dy + 0.55);
    for (int i = 3; i < n - 3; i++) {
      final mid = Offset(
        (topPts[i].dx + topPts[i + 1].dx) * 0.5,
        (topPts[i].dy + topPts[i + 1].dy) * 0.5 + 0.55,
      );
      topEdgePath.quadraticBezierTo(topPts[i].dx, topPts[i].dy + 0.55, mid.dx, mid.dy);
    }

    final bottomEdgePath = Path()..moveTo(botPts[1].dx, botPts[1].dy);
    for (int i = 2; i < n - 2; i++) {
      final mid = Offset(
        (botPts[i].dx + botPts[i + 1].dx) * 0.5,
        (botPts[i].dy + botPts[i + 1].dy) * 0.5,
      );
      bottomEdgePath.quadraticBezierTo(botPts[i].dx, botPts[i].dy, mid.dx, mid.dy);
    }

    // Palette carefully tuned for crisp readability in Light, Dark, and Pure Black themes
    final Color topCol;
    final Color midCol;
    final Color botCol;
    final Color rimCol;
    final Color shadowCol;
    final Color sheenCol;
    if (!isDark) {
      topCol = const Color(0xFFFFFFFF);
      midCol = const Color(0xFFE3F3FF);
      botCol = const Color(0xFFA3CFEF);
      rimCol = const Color(0xC44A89BB);
      shadowCol = const Color(0x4D2A618D);
      sheenCol = const Color(0xFAFFFFFF);
    } else if (pureBlack) {
      topCol = const Color(0xFFE8F5FF);
      midCol = const Color(0xFFBEDCF2);
      botCol = const Color(0xFF77A8CC);
      rimCol = const Color(0x786BA6D1);
      shadowCol = const Color(0x70000000);
      sheenCol = const Color(0xD8F0FAFF);
    } else {
      topCol = const Color(0xFFF3FAFF);
      midCol = const Color(0xFFCDE7FA);
      botCol = const Color(0xFF83B6DB);
      rimCol = const Color(0x827CBDE9);
      shadowCol = const Color(0x66061A2A);
      sheenCol = const Color(0xEAFFFFFF);
    }

    // 1. Offset cool contact shadow beneath snow lip (zero expensive blur!)
    canvas.save();
    canvas.translate(0, 1.7);
    canvas.drawPath(
      bodyPath,
      Paint()
        ..style = PaintingStyle.fill
        ..color = shadowCol
        ..isAntiAlias = true,
    );
    canvas.restore();

    // 2. Delicate translucent crystal icicles hanging strictly in icon-free gaps once snow deepens
    if (drawIcicles && field.averageDepth >= 3.0) {
      _paintIcicles(
        canvas,
        rect: rect,
        field: field,
        anchors: overhangs,
        kind: kind,
        cornerRadius: cornerRadius,
        isDark: isDark,
      );
    }

    // 3. Sculpted 3-stop vertical snow body gradient
    final gradPaint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        Offset(0, minTopY),
        Offset(0, math.max(minTopY + 3.0, maxBotY)),
        [topCol, midCol, botCol],
        const [0.0, 0.56, 1.0],
      );
    canvas.drawPath(bodyPath, gradPaint);

    // 4. Cold-blue lower contour stroke (gives Light Mode crisp icy separation!)
    canvas.drawPath(
      bottomEdgePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDark ? 0.85 : 1.05
        ..strokeCap = StrokeCap.round
        ..color = rimCol
        ..isAntiAlias = true,
    );

    // 5. Crisp white highlight glint along the snow crest
    canvas.drawPath(
      topEdgePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..strokeCap = StrokeCap.round
        ..color = sheenCol
        ..isAntiAlias = true,
    );
  }

  static void _paintIcicles(
    Canvas canvas, {
    required Rect rect,
    required SnowHeightField field,
    required List<double> anchors,
    required SnowContourKind kind,
    required double cornerRadius,
    required bool isDark,
  }) {
    final paint = Paint()..isAntiAlias = true;
    for (int i = 0; i < anchors.length; i++) {
      final t = anchors[i];
      final localH = field.heightAtNormalized(t);
      if (localH < 3.0) continue;

      final x = rect.left + rect.width * t;
      final baseY = SnowHeightField.surfaceYForRect(
        rect,
        x,
        kind: kind,
        cornerRadius: cornerRadius,
      );
      final icicleLen = ((localH - 2.2) * (i == 1 ? 1.12 : 0.85)).clamp(3.2, 10.5);
      final halfW = (1.6 + icicleLen * 0.14).clamp(1.6, 3.1);
      final topY = baseY + 1.2;
      final tipY = topY + icicleLen;

      final path = Path()
        ..moveTo(x - halfW, topY)
        ..quadraticBezierTo(x - halfW * 0.42, topY + icicleLen * 0.58, x, tipY)
        ..quadraticBezierTo(x + halfW * 0.42, topY + icicleLen * 0.58, x + halfW, topY)
        ..close();

      paint
        ..style = PaintingStyle.fill
        ..shader = ui.Gradient.linear(
          Offset(x, topY),
          Offset(x, tipY),
          isDark
              ? const [Color(0xD0DCF2FF), Color(0x888CC8EE), Color(0x55E8F7FF)]
              : const [Color(0xD8E8F6FF), Color(0xA67BB8E2), Color(0x705895C4)],
          const [0.0, 0.62, 1.0],
        );
      canvas.drawPath(path, paint);
      paint.shader = null;

      // Subtle cool outline + sparkling left specular edge
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = isDark ? const Color(0x75BCE4FF) : const Color(0x95528FBF);
      canvas.drawPath(path, paint);

      paint
        ..strokeWidth = 0.75
        ..color = Colors.white.withValues(alpha: isDark ? 0.82 : 0.92);
      canvas.drawLine(
        Offset(x - halfW * 0.35, topY + 0.8),
        Offset(x - 0.15, tipY - icicleLen * 0.28),
        paint,
      );
    }
  }
}
