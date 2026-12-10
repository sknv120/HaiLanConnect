import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class ChartSeries {
  final String label;
  final List<double> values;
  final Color color;
  final bool fillArea;

  const ChartSeries({
    required this.label,
    required this.values,
    required this.color,
    this.fillArea = true,
  });
}

/// FlClash v0.9.5 tranquil sparkline chart:
/// - 1D Gaussian smoothing (`sigma = 1.5`) before clamped non-overshooting Catmull-Rom curves
/// - Smooth `340ms Curves.easeOutCubic` temporal interpolation as live samples arrive
/// - Zero grid lines or axis noise; optional full-bleed background mode
class MetricLineChart extends StatefulWidget {
  final List<ChartSeries> series;
  final double minY;
  final double maxY;
  final double height;
  final double strokeWidth;
  final double fillAlpha;
  final bool bleed;

  const MetricLineChart({
    super.key,
    required this.series,
    this.minY = 0,
    this.maxY = 100,
    this.height = 84,
    this.strokeWidth = 2.0,
    this.fillAlpha = 0.16,
    this.bleed = true,
  });

  @override
  State<MetricLineChart> createState() => _MetricLineChartState();
}

class _MetricLineChartState extends State<MetricLineChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  List<List<double>> _lastRaw = const [];
  List<List<double>> _from = const [];
  List<List<double>> _to = const [];

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      value: 1.0,
    );
    _lastRaw = widget.series.map((s) => List<double>.of(s.values)).toList();
    _to = _lastRaw.map(_gaussianSmooth).toList();
    _from = _to;
  }

  @override
  void didUpdateWidget(MetricLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    bool changed = widget.series.length != _lastRaw.length;
    if (!changed) {
      for (int i = 0; i < widget.series.length; i++) {
        if (!listEquals(widget.series[i].values, _lastRaw[i])) {
          changed = true;
          break;
        }
      }
    }
    if (changed) {
      _lastRaw = widget.series.map((s) => List<double>.of(s.values)).toList();
      final next = _lastRaw.map(_gaussianSmooth).toList();
      _from = _interpolated(Curves.easeOutCubic.transform(_anim.value));
      _to = next;
      _anim.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  List<List<double>> _interpolated(double t) {
    final result = <List<double>>[];
    for (int s = 0; s < _to.length; s++) {
      final dst = _to[s];
      final src = s < _from.length ? _from[s] : dst;
      if (dst.isEmpty) {
        result.add(const []);
        continue;
      }
      if (src.isEmpty || t >= 0.999) {
        result.add(dst);
        continue;
      }
      final n = dst.length;
      final out = List<double>.filled(n, 0);
      for (int i = 0; i < n; i++) {
        final srcIdx = src.length == 1
            ? 0.0
            : (i / math.max(n - 1, 1)) * (src.length - 1);
        final lo = srcIdx.floor().clamp(0, src.length - 1);
        final hi = srcIdx.ceil().clamp(0, src.length - 1);
        final frac = srcIdx - lo;
        final srcVal = lerpDouble(src[lo], src[hi], frac)!;
        out[i] = lerpDouble(srcVal, dst[i], t)!;
      }
      result.add(out);
    }
    return result;
  }

  /// 1D Gaussian smoothing kernel (sigma = 1.5, radius 4), matching `prism_ui/lib/line_chart.dart`.
  static List<double> _gaussianSmooth(List<double> raw) {
    final n = raw.length;
    if (n <= 2) return List<double>.from(raw);
    const radius = 4;
    const sigma = 1.5;
    final weights = List<double>.generate(
      radius + 1,
      (d) => math.exp(-(d * d) / (2 * sigma * sigma)),
    );
    final out = List<double>.filled(n, 0);
    for (int i = 0; i < n; i++) {
      double sum = 0;
      double wSum = 0;
      for (int d = -radius; d <= radius; d++) {
        final j = (i + d).clamp(0, n - 1);
        final w = weights[d.abs()];
        sum += raw[j] * w;
        wSum += w;
      }
      out[i] = sum / wSum;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: _anim,
          builder: (context, _) {
            final t = Curves.easeOutCubic.transform(_anim.value);
            final current = _interpolated(t);
            return CustomPaint(
              painter: _FlSparklinePainter(
                smoothed: current,
                colors: widget.series.map((s) => s.color).toList(),
                fills: widget.series.map((s) => s.fillArea).toList(),
                minY: widget.minY,
                maxY: widget.maxY,
                strokeWidth: widget.strokeWidth,
                fillAlpha: widget.fillAlpha,
                bleed: widget.bleed ? 3.0 : 0.0,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FlSparklinePainter extends CustomPainter {
  final List<List<double>> smoothed;
  final List<Color> colors;
  final List<bool> fills;
  final double minY;
  final double maxY;
  final double strokeWidth;
  final double fillAlpha;
  final double bleed;

  const _FlSparklinePainter({
    required this.smoothed,
    required this.colors,
    required this.fills,
    required this.minY,
    required this.maxY,
    required this.strokeWidth,
    required this.fillAlpha,
    required this.bleed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || smoothed.isEmpty) return;
    final topPad = strokeWidth + 4.0;
    final bottomY = size.height + bleed;
    final yMax = bleed > 0 ? bottomY : size.height - 4.0;
    final usableH = math.max(8.0, yMax - topPad);
    final leftX = -bleed;
    final rightX = size.width + bleed;
    final spanX = rightX - leftX;
    final range = math.max(0.001, maxY - minY);

    for (int s = smoothed.length - 1; s >= 0; s--) {
      final vals = smoothed[s];
      if (vals.isEmpty) continue;
      final color = colors[s];
      final fillArea = fills[s];

      final pts = <Offset>[];
      if (vals.length == 1) {
        final norm = ((vals.first - minY) / range).clamp(0.0, 1.0);
        final y = topPad + usableH * (1.0 - norm);
        pts.add(Offset(leftX, y));
        pts.add(Offset(rightX, y));
      } else {
        final step = spanX / (vals.length - 1);
        for (int i = 0; i < vals.length; i++) {
          final norm = ((vals[i] - minY) / range).clamp(0.0, 1.0);
          pts.add(Offset(leftX + i * step, topPad + usableH * (1.0 - norm)));
        }
      }

      // Clamped non-overshooting Catmull-Rom cubic slopes
      final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 0; i < pts.length - 1; i++) {
        final p0 = pts[math.max(0, i - 1)];
        final p1 = pts[i];
        final p2 = pts[i + 1];
        final p3 = pts[math.min(pts.length - 1, i + 2)];

        final dx = p2.dx - p1.dx;
        final dy = p2.dy - p1.dy;
        final m1 = ((p2.dy - p0.dy) * 0.5).clamp(-3 * dy.abs(), 3 * dy.abs());
        final m2 = ((p3.dy - p1.dy) * 0.5).clamp(-3 * dy.abs(), 3 * dy.abs());

        final c1 = Offset(
          p1.dx + dx / 3,
          (p1.dy + m1 / 3).clamp(topPad, yMax),
        );
        final c2 = Offset(
          p2.dx - dx / 3,
          (p2.dy - m2 / 3).clamp(topPad, yMax),
        );
        linePath.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
      }

      if (fillArea) {
        final fillPath = Path.from(linePath)
          ..lineTo(pts.last.dx, bottomY)
          ..lineTo(pts.first.dx, bottomY)
          ..close();

        final gradient = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: fillAlpha),
            color.withValues(alpha: 0.0),
          ],
        );
        canvas.drawPath(
          fillPath,
          Paint()..shader = gradient.createShader(Offset.zero & size),
        );
      }

      canvas.drawPath(
        linePath,
        Paint()
          ..color = color
          ..strokeWidth = strokeWidth
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(_FlSparklinePainter old) {
    if (old.minY != minY ||
        old.maxY != maxY ||
        old.strokeWidth != strokeWidth ||
        old.fillAlpha != fillAlpha ||
        old.bleed != bleed ||
        old.smoothed.length != smoothed.length ||
        !listEquals(old.colors, colors)) {
      return true;
    }
    for (int i = 0; i < smoothed.length; i++) {
      if (!listEquals(old.smoothed[i], smoothed[i])) return true;
    }
    return false;
  }
}
