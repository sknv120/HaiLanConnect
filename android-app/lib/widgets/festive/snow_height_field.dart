import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import '../../theme/flclash_theme.dart';

enum SnowContourKind {
  /// Full capsule (height / 2 circular end-caps, matching FlNavigationDock & FlGlassBarButton).
  pill,

  /// Continuous G2 superellipse rounded card (exact Flutter RoundedSuperellipseBorder).
  superellipseCard,
}

/// One sampled point along the exact upper contour of a Flutter UI shape.
class ContourSample {
  final Offset point;
  final Offset outwardNormal;

  /// Smooth slope retention weight in [0, 1]: 1.0 on flat crown, tapers continuously to 0.0
  /// along steep curved shoulders so snow wraps naturally and feathers flush into the border.
  final double hold;

  /// Normalized arc progress [0..1] from left shoulder tip to right shoulder tip.
  final double t;

  const ContourSample({
    required this.point,
    required this.outwardNormal,
    required this.hold,
    required this.t,
  });
}

/// Cached exact top-contour polyline sampled directly from Flutter's real [FlShape] / [RRect]
/// outer path via [ui.PathMetric]. Eliminates approximation mismatch on superellipse shoulders.
class ExactTopContour {
  final List<ContourSample> samples;
  final double minX;
  final double maxX;

  const ExactTopContour({
    required this.samples,
    required this.minX,
    required this.maxX,
  });

  static final Map<int, ExactTopContour> _cache = {};

  static ExactTopContour resolve({
    required Size size,
    required SnowContourKind kind,
    required double cornerRadius,
    int sampleCount = 56,
  }) {
    final wKey = (size.width * 2).round();
    final hKey = (size.height * 2).round();
    final rKey = (cornerRadius * 2).round();
    final key = Object.hash(wKey, hKey, rKey, kind.index, sampleCount);
    final hit = _cache[key];
    if (hit != null) return hit;

    final built = _build(
      size: size,
      kind: kind,
      cornerRadius: cornerRadius,
      sampleCount: sampleCount,
    );
    if (_cache.length >= 40) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = built;
    return built;
  }

  static ExactTopContour _build({
    required Size size,
    required SnowContourKind kind,
    required double cornerRadius,
    required int sampleCount,
  }) {
    final rect = Offset.zero & size;
    final effectiveR = kind == SnowContourKind.pill
        ? math.min(size.height * 0.5, size.width * 0.5)
        : math.min(cornerRadius, math.min(size.width * 0.48, size.height * 0.48));

    final Path outerPath;
    if (kind == SnowContourKind.pill) {
      outerPath = Path()
        ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(effectiveR)));
    } else {
      outerPath = FlShape.all(effectiveR).getOuterPath(rect);
    }

    final metrics = outerPath.computeMetrics().toList();
    if (metrics.isEmpty) {
      return const ExactTopContour(samples: [], minX: 0, maxX: 0);
    }
    final metric = metrics.first;
    final totalLen = metric.length;
    if (totalLen <= 1.0) {
      return const ExactTopContour(samples: [], minX: 0, maxX: 0);
    }

    // Dense path walk (~1.25dp step, finer on compact buttons) to capture exact G2 squircle curvature
    final denseCount = (totalLen / (size.width <= 72 ? 0.85 : 1.5)).round().clamp(96, 520);
    final center = rect.center;
    final rawUpper = <({Offset p, Offset n, double hold})>[];

    // Threshold for how far down the curved shoulders snow wraps before feathering cleanly to zero:
    // compact circular buttons wrap down to ~34 deg from crown; pills & cards wrap gently into shoulder curve
    final bool isCompactCircle = kind == SnowContourKind.pill && size.width <= 60.0;
    final minUpNormal = isCompactCircle ? 0.52 : 0.34;
    final maxShoulderY = isCompactCircle
        ? rect.top + effectiveR * 0.62
        : rect.top + math.min(effectiveR * 0.88, size.height * 0.46);

    for (int i = 0; i < denseCount; i++) {
      final d = (i / denseCount) * totalLen;
      final tan = metric.getTangentForOffset(d);
      if (tan == null) continue;
      final p = tan.position;
      if (p.dy > maxShoulderY) continue;

      final v = tan.vector;
      // Candidate perpendiculars; pick the one pointing AWAY from rect.center (true outward normal)
      var nx = v.dy;
      var ny = -v.dx;
      final toOutsideX = p.dx - center.dx;
      final toOutsideY = p.dy - center.dy;
      if (nx * toOutsideX + ny * toOutsideY < 0) {
        nx = -nx;
        ny = -ny;
      }
      final nLen = math.sqrt(nx * nx + ny * ny);
      if (nLen < 1e-5) continue;
      nx /= nLen;
      ny /= nLen;

      // Only keep upward-facing upper surface where snow physically rests (ny is negative = upward)
      final upDot = -ny;
      if (upDot < minUpNormal) continue;

      // Continuous smooth slope falloff: 1.0 across flat top, feathers cleanly to 0.0 at steep ends
      final slopeNorm = ((upDot - minUpNormal) / (1.0 - minUpNormal)).clamp(0.0, 1.0);
      final hold = math.pow(slopeNorm, 0.72).toDouble();
      rawUpper.add((p: p, n: Offset(nx, ny), hold: hold));
    }

    if (rawUpper.length < 4) {
      return const ExactTopContour(samples: [], minX: 0, maxX: 0);
    }

    // Sort monotonically left -> right along the upper arc
    rawUpper.sort((a, b) => a.p.dx.compareTo(b.p.dx));

    // Resample cleanly to exact [sampleCount] points by linear index interpolation along sorted arc
    final resampled = <ContourSample>[];
    final lastRaw = rawUpper.length - 1;
    for (int i = 0; i < sampleCount; i++) {
      final t = i / (sampleCount - 1);
      final f = t * lastRaw;
      final i0 = f.floor().clamp(0, lastRaw);
      final i1 = math.min(lastRaw, i0 + 1);
      final frac = f - i0;
      final a = rawUpper[i0];
      final b = rawUpper[i1];

      final px = a.p.dx + (b.p.dx - a.p.dx) * frac;
      final py = a.p.dy + (b.p.dy - a.p.dy) * frac;
      var nx = a.n.dx + (b.n.dx - a.n.dx) * frac;
      var ny = a.n.dy + (b.n.dy - a.n.dy) * frac;
      final len = math.sqrt(nx * nx + ny * ny);
      if (len > 1e-5) {
        nx /= len;
        ny /= len;
      }

      // Extra smooth tip pinch on the outermost 9% so ends merge imperceptibly into the rim
      final edgeTaper = math.min(
        (t / 0.09).clamp(0.0, 1.0),
        ((1.0 - t) / 0.09).clamp(0.0, 1.0),
      );
      final smoothEdge = edgeTaper * edgeTaper * (3.0 - 2.0 * edgeTaper);
      final rawHold = a.hold + (b.hold - a.hold) * frac;
      final hold = (rawHold * smoothEdge).clamp(0.0, 1.0);

      resampled.add(
        ContourSample(
          point: Offset(px, py),
          outwardNormal: Offset(nx, ny),
          hold: hold,
          t: t,
        ),
      );
    }

    return ExactTopContour(
      samples: resampled,
      minX: resampled.first.point.dx,
      maxX: resampled.last.point.dx,
    );
  }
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

  /// Analytic top-surface Y coordinate for fast snowflake trajectory collision checks.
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
    final edgeBand = kind == SnowContourKind.pill ? 0.12 : 0.11;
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
          0.30 * math.sin(t * math.pi * 2.5 + phaseA) +
          0.18 * math.sin(t * math.pi * 5.6 + phaseB) +
          0.10 * math.cos(t * math.pi * 9.8 + phaseC);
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
      final fillRatio = (heights[idx] / math.max(localMax, 0.1)).clamp(0.0, 1.0);
      final gain = mass * _depositKernel[k + 3] * hold * (1.0 - fillRatio * 0.40);
      heights[idx] = math.min(localMax, heights[idx] + gain);
    }
    _recomputeAverage();
    _dirty = true;
  }

  /// Gently diffuses snow laterally (~12Hz) so piles settle into soft organic drifts.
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

  /// Brushes snow away around normalized horizontal coordinate [t].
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

/// Renders a naturally wrapped, exact-contour snow cap using cached [ExactTopContour]
/// samples from Flutter's real [RoundedSuperellipseBorder] / capsule path:
/// - Grows strictly along local outward surface normals and feathers flush to 0 at steep shoulders
/// - Embeds base ~0.85dp inside the glass silhouette so zero floating gap can ever appear
/// - Clips contact shadow strictly INSIDE the UI shape so it presses realistically onto the glass
abstract final class SnowCapRenderer {
  // Icon-free tab gaps for 4-tab dock (icons at 0.125, 0.375, 0.625, 0.875)
  static const List<double> _dockOverhangAnchors = [0.245, 0.505, 0.755];
  static const List<double> _cardOverhangAnchors = [0.22, 0.54, 0.80];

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
    if (rect.width <= 14 || rect.height <= 10) return;
    if (field.averageDepth <= 0.12) return;

    final contour = ExactTopContour.resolve(
      size: rect.size,
      kind: kind,
      cornerRadius: cornerRadius,
      sampleCount: field.sampleCount,
    );
    final samples = contour.samples;
    if (samples.length < 4) return;

    final n = samples.length;
    final bool isCompactButton = kind == SnowContourKind.pill && rect.width <= 130.0;
    final overhangs = isCompactButton
        ? const <double>[0.48]
        : (kind == SnowContourKind.pill
            ? _dockOverhangAnchors
            : _cardOverhangAnchors);

    final topPts = List<Offset>.filled(n, Offset.zero);
    final botPts = List<Offset>.filled(n, Offset.zero);

    double minTopY = rect.top;
    double maxBotY = rect.top + 3.0;

    for (int i = 0; i < n; i++) {
      final s = samples[i];
      // Exact surface point shifted to [rect.topLeft]
      final px = rect.left + s.point.dx;
      final py = rect.top + s.point.dy;
      final nx = s.outwardNormal.dx;
      final ny = s.outwardNormal.dy;

      // Height scaled cleanly by real contour slope hold so snow wraps & feathers flush at shoulders
      final rawH = field.heightAtNormalized(s.t);
      final h = rawH * s.hold;

      // Grow snow crown mostly upward with natural contour-following normal component
      final growX = nx * h * 0.42;
      final growY = (ny * 0.68 - 0.32) * h;
      final topPt = Offset(px + growX, py + growY);

      // Embed base 0.7..1.1dp INSIDE the exact silhouette along inward normal (eliminates any gap!)
      // plus gentle natural wavy overhang lip on middle flat section (tapers to 0 at shoulders!)
      double embed = (0.75 + math.min(h * 0.14, 1.35)) * s.hold;
      if (!isCompactButton && h > 1.4) {
        // Gentle organic wave along inner snow drape
        final wave = 0.5 + 0.5 * math.sin(s.t * math.pi * 6.0 + 0.7);
        embed += wave * math.min(h * 0.14, 1.25) * s.hold;
      }
      for (final anchor in overhangs) {
        final d = ((s.t - anchor) / (isCompactButton ? 0.16 : 0.055)).abs();
        if (d < 1.0 && h > 1.6) {
          final bell = math.cos(d * math.pi * 0.5);
          embed += bell * bell * math.min(h * 0.24, isCompactButton ? 1.4 : 2.6) * s.hold;
        }
      }

      // Pin endpoints strictly on the real outline so tips feather seamlessly into the border
      final botPt = (i == 0 || i == n - 1)
          ? Offset(px, py)
          : Offset(px - nx * embed * 0.65, py - ny * embed);

      topPts[i] = (i == 0 || i == n - 1) ? Offset(px, py) : topPt;
      botPts[i] = botPt;

      if (topPts[i].dy < minTopY) minTopY = topPts[i].dy;
      if (botPts[i].dy > maxBotY) maxBotY = botPts[i].dy;
    }

    // Build smooth closed organic snow silhouette via quadratic midpoint splines
    final bodyPath = Path()..moveTo(topPts.first.dx, topPts.first.dy);
    for (int i = 1; i < n - 1; i++) {
      final mid = Offset(
        (topPts[i].dx + topPts[i + 1].dx) * 0.5,
        (topPts[i].dy + topPts[i + 1].dy) * 0.5,
      );
      bodyPath.quadraticBezierTo(topPts[i].dx, topPts[i].dy, mid.dx, mid.dy);
    }
    bodyPath.lineTo(topPts.last.dx, topPts.last.dy);
    for (int i = n - 2; i >= 1; i--) {
      final mid = Offset(
        (botPts[i].dx + botPts[i - 1].dx) * 0.5,
        (botPts[i].dy + botPts[i - 1].dy) * 0.5,
      );
      bodyPath.quadraticBezierTo(botPts[i].dx, botPts[i].dy, mid.dx, mid.dy);
    }
    bodyPath.lineTo(botPts.first.dx, botPts.first.dy);
    bodyPath.close();

    // Separate top specular crest & inner contact rim curves (skip sharp tips)
    final startIdx = math.min(3, n - 2);
    final endIdx = math.max(startIdx + 1, n - 4);
    final topEdgePath = Path()..moveTo(topPts[startIdx].dx, topPts[startIdx].dy + 0.55);
    for (int i = startIdx + 1; i < endIdx; i++) {
      final mid = Offset(
        (topPts[i].dx + topPts[i + 1].dx) * 0.5,
        (topPts[i].dy + topPts[i + 1].dy) * 0.5 + 0.55,
      );
      topEdgePath.quadraticBezierTo(topPts[i].dx, topPts[i].dy + 0.55, mid.dx, mid.dy);
    }

    final bottomEdgePath = Path()..moveTo(botPts[startIdx].dx, botPts[startIdx].dy);
    for (int i = startIdx + 1; i < endIdx; i++) {
      final mid = Offset(
        (botPts[i].dx + botPts[i + 1].dx) * 0.5,
        (botPts[i].dy + botPts[i + 1].dy) * 0.5,
      );
      bottomEdgePath.quadraticBezierTo(botPts[i].dx, botPts[i].dy, mid.dx, mid.dy);
    }

    // Refined natural winter snow palette (soft glacial shading, readable on Light, Dark & Pure Black)
    final Color topCol;
    final Color midCol;
    final Color botCol;
    final Color rimCol;
    final Color shadowCol;
    final Color sheenCol;
    if (!isDark) {
      topCol = const Color(0xFFFFFFFF);
      midCol = const Color(0xFFEAF5FE);
      botCol = const Color(0xFFB4D6EF);
      rimCol = const Color(0xB85392C2);
      shadowCol = const Color(0x3B2B638E);
      sheenCol = const Color(0xFAFFFFFF);
    } else if (pureBlack) {
      topCol = const Color(0xFFEAF6FF);
      midCol = const Color(0xFFC2DEF4);
      botCol = const Color(0xFF7CAED2);
      rimCol = const Color(0x7874AFDA);
      shadowCol = const Color(0x6E000000);
      sheenCol = const Color(0xDCEDF8FF);
    } else {
      topCol = const Color(0xFFF5FBFF);
      midCol = const Color(0xFFD2EAFD);
      botCol = const Color(0xFF8BBCE0);
      rimCol = const Color(0x8884C3EC);
      shadowCol = const Color(0x60061B2B);
      sheenCol = const Color(0xEEFFFFFF);
    }

    // 1. Interior-clipped soft contact shadow: presses snow visibly onto the glass/card
    //    WITHOUT ever leaking outside the rounded shoulders!
    final effectiveR = kind == SnowContourKind.pill
        ? math.min(rect.height * 0.5, rect.width * 0.5)
        : math.min(cornerRadius, math.min(rect.width * 0.48, rect.height * 0.48));
    canvas.save();
    if (kind == SnowContourKind.pill) {
      canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(effectiveR)));
    } else {
      canvas.clipRSuperellipse(BorderRadius.circular(effectiveR).toRSuperellipse(rect));
    }
    canvas.translate(0, 1.55);
    canvas.drawPath(
      bodyPath,
      Paint()
        ..style = PaintingStyle.fill
        ..color = shadowCol
        ..isAntiAlias = true,
    );
    canvas.restore();

    // 2. Delicate translucent crystal icicles tucked strictly inside icon-free gaps once snow deepens
    if (drawIcicles && !isCompactButton && field.averageDepth >= 3.2) {
      _paintIcicles(
        canvas,
        rect: rect,
        samples: samples,
        field: field,
        anchors: overhangs,
        isDark: isDark,
      );
    }

    // 3. Softly sculpted 3-stop vertical snow body gradient
    canvas.drawPath(
      bodyPath,
      Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(
          Offset(0, minTopY),
          Offset(0, math.max(minTopY + 3.0, maxBotY)),
          [topCol, midCol, botCol],
          const [0.0, 0.58, 1.0],
        ),
    );

    // 4. Delicate cool contact rim along the wrapped underside
    canvas.drawPath(
      bottomEdgePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDark ? 0.8 : 0.95
        ..strokeCap = StrokeCap.round
        ..color = rimCol
        ..isAntiAlias = true,
    );

    // 5. Crisp icy-white crest highlight
    canvas.drawPath(
      topEdgePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..strokeCap = StrokeCap.round
        ..color = sheenCol
        ..isAntiAlias = true,
    );
  }

  static void _paintIcicles(
    Canvas canvas, {
    required Rect rect,
    required List<ContourSample> samples,
    required SnowHeightField field,
    required List<double> anchors,
    required bool isDark,
  }) {
    final paint = Paint()..isAntiAlias = true;
    final last = samples.length - 1;
    for (int i = 0; i < anchors.length; i++) {
      final t = anchors[i];
      final localH = field.heightAtNormalized(t);
      if (localH < 3.2) continue;

      final s = samples[(t * last).round().clamp(0, last)];
      if (s.hold < 0.72) continue;
      final x = rect.left + s.point.dx;
      final topY = rect.top + s.point.dy + 1.1;
      final icicleLen = ((localH - 2.4) * (i == 1 ? 1.05 : 0.78)).clamp(3.0, 9.2);
      final halfW = (1.45 + icicleLen * 0.13).clamp(1.45, 2.75);
      final tipY = topY + icicleLen;

      final path = Path()
        ..moveTo(x - halfW, topY)
        ..quadraticBezierTo(x - halfW * 0.40, topY + icicleLen * 0.58, x, tipY)
        ..quadraticBezierTo(x + halfW * 0.40, topY + icicleLen * 0.58, x + halfW, topY)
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

      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = isDark ? const Color(0x72BCE4FF) : const Color(0x90528FBF);
      canvas.drawPath(path, paint);

      paint
        ..strokeWidth = 0.7
        ..color = Colors.white.withValues(alpha: isDark ? 0.80 : 0.90);
      canvas.drawLine(
        Offset(x - halfW * 0.34, topY + 0.7),
        Offset(x - 0.12, tipY - icicleLen * 0.28),
        paint,
      );
    }
  }
}
