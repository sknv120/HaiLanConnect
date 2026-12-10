import 'dart:math' as math;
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

/// FlClash-inspired smooth Bezier real-time curve chart with translucent vertical gradient fill.
class MetricLineChart extends StatelessWidget {
  final List<ChartSeries> series;
  final double minY;
  final double maxY;
  final double height;
  final String unitSuffix;

  const MetricLineChart({
    super.key,
    required this.series,
    this.minY = 0,
    this.maxY = 100,
    this.height = 112,
    this.unitSuffix = '%',
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _SmoothAreaChartPainter(
              series: series,
              minY: minY,
              maxY: maxY,
              gridColor: scheme.outlineVariant.withValues(alpha: 0.35),
              labelColor: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              unitSuffix: unitSuffix,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: series.map((s) {
            final latest = s.values.isNotEmpty ? s.values.last : 0.0;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: s.color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${s.label} ${latest.toStringAsFixed(1)}$unitSuffix',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _SmoothAreaChartPainter extends CustomPainter {
  final List<ChartSeries> series;
  final double minY;
  final double maxY;
  final Color gridColor;
  final Color labelColor;
  final String unitSuffix;

  _SmoothAreaChartPainter({
    required this.series,
    required this.minY,
    required this.maxY,
    required this.gridColor,
    required this.labelColor,
    required this.unitSuffix,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double topPad = 8;
    const double bottomPad = 6;
    const double rightLabelWidth = 36;
    final double chartWidth = math.max(10, size.width - rightLabelWidth);
    final double chartHeight = math.max(10, size.height - topPad - bottomPad);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    // Draw 3 horizontal guide lines (max, mid, min)
    for (int i = 0; i <= 2; i++) {
      final t = i / 2.0;
      final y = topPad + chartHeight * t;
      canvas.drawLine(Offset(0, y), Offset(chartWidth, y), gridPaint);

      final labelVal = maxY - (maxY - minY) * t;
      final tp = TextPainter(
        text: TextSpan(
          text: '${labelVal.toStringAsFixed(0)}$unitSuffix',
          style: TextStyle(fontSize: 10, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: rightLabelWidth);
      tp.paint(canvas, Offset(chartWidth + 6, y - tp.height / 2));
    }

    final range = math.max(0.001, maxY - minY);

    for (final s in series) {
      if (s.values.isEmpty) continue;
      final points = <Offset>[];
      final count = s.values.length;

      if (count == 1) {
        final norm = ((s.values.first - minY) / range).clamp(0.0, 1.0);
        final y = topPad + chartHeight * (1.0 - norm);
        points.add(Offset(0, y));
        points.add(Offset(chartWidth, y));
      } else {
        final stepX = chartWidth / (count - 1);
        for (int i = 0; i < count; i++) {
          final norm = ((s.values[i] - minY) / range).clamp(0.0, 1.0);
          final x = i * stepX;
          final y = topPad + chartHeight * (1.0 - norm);
          points.add(Offset(x, y));
        }
      }

      final linePath = Path()..moveTo(points.first.dx, points.first.dy);
      for (int i = 0; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final midX = (p0.dx + p1.dx) / 2;
        linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      if (s.fillArea) {
        final fillPath = Path.from(linePath)
          ..lineTo(points.last.dx, topPad + chartHeight)
          ..lineTo(points.first.dx, topPad + chartHeight)
          ..close();

        final gradient = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            s.color.withValues(alpha: 0.26),
            s.color.withValues(alpha: 0.02),
          ],
        );

        final fillPaint = Paint()
          ..shader = gradient.createShader(
            Rect.fromLTWH(0, topPad, chartWidth, chartHeight),
          );
        canvas.drawPath(fillPath, fillPaint);
      }

      final strokePaint = Paint()
        ..color = s.color
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(linePath, strokePaint);

      // Glowing endpoint dot
      final last = points.last;
      canvas.drawCircle(last, 4.2, Paint()..color = s.color.withValues(alpha: 0.28));
      canvas.drawCircle(last, 2.4, Paint()..color = s.color);
    }
  }

  @override
  bool shouldRepaint(covariant _SmoothAreaChartPainter oldDelegate) => true;
}
