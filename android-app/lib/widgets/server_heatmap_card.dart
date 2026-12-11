import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/system_metrics.dart';
import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';
import 'fl_card.dart';
import 'fl_controls.dart';

/// FlClash-styled interactive Server Activity & Load Heatmap card for the Dashboard.
/// Supports two views:
/// - Mode 0 (`7日活跃`): 7×12 weekly 2-hour activity/load heatmap (Mon..Sun × 00h..24h)
/// - Mode 1 (`实时负载`): 5×12 live rolling server load matrix (latest 60 telemetry samples)
/// Tapping any cell inspects its exact metrics with haptic feedback.
class ServerHeatmapCard extends StatefulWidget {
  final OverviewData? overview;
  final List<MetricSample> metricHistory;

  const ServerHeatmapCard({
    super.key,
    required this.overview,
    required this.metricHistory,
  });

  @override
  State<ServerHeatmapCard> createState() => _ServerHeatmapCardState();
}

class _ServerHeatmapCardState extends State<ServerHeatmapCard>
    with SingleTickerProviderStateMixin {
  static const _dayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static const _shortDays = ['一', '', '三', '', '五', '', '日'];
  static final _popSpring = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 420.0,
    ratio: 0.56,
  );

  late final SpringDriver _cellPop;
  int _mode = 0; // 0: 7日活跃, 1: 实时负载
  int? _selectedIndex;

  @override
  void initState() {
    super.initState();
    _cellPop = SpringDriver(this, 0.0);
  }

  @override
  void dispose() {
    _cellPop.dispose();
    super.dispose();
  }

  List<Color> _buildRamp(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final empty = FlSurfaceLevel.inset.colorOf(scheme);
    final base = FlSurfaceLevel.block.colorOf(scheme);
    return [
      empty,
      Color.alphaBlend(scheme.primary.withValues(alpha: isDark ? 0.25 : 0.20), base),
      Color.alphaBlend(scheme.primary.withValues(alpha: isDark ? 0.50 : 0.45), base),
      Color.alphaBlend(scheme.primary.withValues(alpha: isDark ? 0.76 : 0.72), base),
      scheme.primary,
    ];
  }

  List<WeeklyHeatmapCell> _resolveWeeklyCells() {
    final hm = widget.overview?.heatmap;
    if (hm != null && hm.weekly.length == 84) {
      return hm.weekly;
    }
    // Graceful fallback when connected to an older plugin without heatmap payload:
    // place live session intensity into the current day/2h slot.
    final now = DateTime.now();
    final curDay = now.weekday - 1;
    final curSlot = (now.hour ~/ 2).clamp(0, 11);
    final curCpu = widget.overview?.vps.systemCpuPercent ?? 0.0;
    final curPlayers = widget.overview?.server.onlinePlayers ?? 0;
    final curIntensity = (curCpu / 100.0).clamp(0.0, 1.0);

    return List<WeeklyHeatmapCell>.generate(84, (idx) {
      final day = idx ~/ 12;
      final slot = idx % 12;
      final isNow = day == curDay && slot == curSlot && widget.overview != null;
      return WeeklyHeatmapCell(
        day: day,
        slot: slot,
        intensity: isNow ? math.max(0.18, curIntensity) : 0.0,
        peakPlayers: isNow ? curPlayers : 0,
        avgCpu: isNow ? curCpu : 0.0,
        samples: isNow ? math.max(1, widget.metricHistory.length) : 0,
      );
    });
  }

  List<HeatmapPoint?> _resolveRecentCells() {
    const total = 60; // 5 rows x 12 cols
    final hm = widget.overview?.heatmap;
    final List<HeatmapPoint> src;
    if (hm != null && hm.recent.isNotEmpty) {
      src = hm.recent;
    } else {
      src = widget.metricHistory.map((m) {
        final score = ((m.systemCpu / 100.0) * 0.55 +
                (m.vpsRamPercent / 100.0) * 0.25 +
                ((20.0 - m.tps).clamp(0.0, 6.0) / 6.0) * 0.20)
            .clamp(0.0, 1.0);
        return HeatmapPoint(
          timestampMs: m.timestamp.millisecondsSinceEpoch,
          cpu: m.systemCpu,
          ram: m.vpsRamPercent,
          tps: m.tps,
          players: m.onlinePlayers,
          intensity: score,
        );
      }).toList();
    }

    final trimmed = src.length > total ? src.sublist(src.length - total) : src;
    final pad = total - trimmed.length;
    return [
      for (int i = 0; i < pad; i++) null,
      ...trimmed,
    ];
  }

  static String _fmtClock(int tsMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(tsMs);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _buildReadout({
    required List<WeeklyHeatmapCell> weekly,
    required List<HeatmapPoint?> recent,
  }) {
    if (_mode == 0) {
      if (_selectedIndex != null && _selectedIndex! >= 0 && _selectedIndex! < weekly.length) {
        final cell = weekly[_selectedIndex!];
        final startH = (cell.slot * 2).toString().padLeft(2, '0');
        final endH = ((cell.slot + 1) * 2).toString().padLeft(2, '0');
        final dayLabel = _dayLabels[cell.day.clamp(0, 6)];
        if (cell.samples <= 0) {
          return '$dayLabel $startH:00-$endH:00 · 暂无采样';
        }
        return '$dayLabel $startH:00-$endH:00 · 峰值 ${cell.peakPlayers}人 · CPU ${cell.avgCpu.toStringAsFixed(1)}%';
      }
      int maxPlayers = 0;
      WeeklyHeatmapCell? peakCell;
      for (final c in weekly) {
        if (c.samples > 0 && (peakCell == null || c.intensity > peakCell.intensity)) {
          peakCell = c;
        }
        if (c.peakPlayers > maxPlayers) maxPlayers = c.peakPlayers;
      }
      if (peakCell == null) {
        return '持续采集中 · 点击色块查看时段详情';
      }
      final peakH = (peakCell.slot * 2).toString().padLeft(2, '0');
      return '周峰值 $maxPlayers人 · 最热 ${_dayLabels[peakCell.day.clamp(0, 6)]} $peakH:00';
    } else {
      if (_selectedIndex != null && _selectedIndex! >= 0 && _selectedIndex! < recent.length) {
        final pt = recent[_selectedIndex!];
        if (pt == null) return '该槽位尚无历史采样';
        return '${_fmtClock(pt.timestampMs)} · CPU ${pt.cpu.toStringAsFixed(1)}% · RAM ${pt.ram.toStringAsFixed(0)}% · TPS ${pt.tps.toStringAsFixed(1)}';
      }
      final valid = recent.whereType<HeatmapPoint>().toList();
      if (valid.isEmpty) return '等待实时采样数据...';
      double peakCpu = 0;
      double sumCpu = 0;
      for (final p in valid) {
        if (p.cpu > peakCpu) peakCpu = p.cpu;
        sumCpu += p.cpu;
      }
      final avgCpu = sumCpu / valid.length;
      return '近 ${valid.length} 点 · 峰值 ${peakCpu.toStringAsFixed(1)}% · 均值 ${avgCpu.toStringAsFixed(1)}%';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = context.flStatus;
    final ramp = _buildRamp(scheme);
    final weekly = _resolveWeeklyCells();
    final recent = _resolveRecentCells();

    final rows = _mode == 0 ? 7 : 5;
    const cols = 12;

    final values = _mode == 0
        ? weekly.map((c) => c.samples > 0 ? c.intensity : -1.0).toList()
        : recent.map((p) => p == null ? -1.0 : p.intensity).toList();

    final alertFlags = _mode == 0
        ? List<bool>.filled(84, false)
        : recent
            .map((p) => p != null && (p.cpu >= 85.0 || p.tps < 17.5))
            .toList();

    final readout = _buildReadout(weekly: weekly, recent: recent);

    return FlDashboardCard(
      title: '负载热力图',
      icon: Icons.grid_view_rounded,
      trailing: FlConnectedButtonBar<int>(
        compact: true,
        items: const [
          (0, '7日活跃'),
          (1, '实时负载'),
        ],
        selected: _mode,
        onChanged: (next) {
          setState(() {
            _mode = next;
            _selectedIndex = null;
          });
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FlDashboardBlock(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Column(
              children: [
                // Top time axis header
                Padding(
                  padding: EdgeInsets.only(left: _mode == 0 ? 22 : 2, bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: _mode == 0
                        ? [
                            Text('00h', style: FlText.caption(context)),
                            Text('06h', style: FlText.caption(context)),
                            Text('12h', style: FlText.caption(context)),
                            Text('18h', style: FlText.caption(context)),
                            Text('24h', style: FlText.caption(context)),
                          ]
                        : [
                            Text('较早采样', style: FlText.caption(context)),
                            Text('按时间流向 →', style: FlText.caption(context)),
                            Text('最新', style: FlText.caption(context, emphasized: true, color: scheme.primary)),
                          ],
                  ),
                ),

                // Heatmap matrix with optional left weekday axis
                LayoutBuilder(
                  builder: (context, constraints) {
                    final axisW = _mode == 0 ? 20.0 : 0.0;
                    final gridW = math.max(120.0, constraints.maxWidth - axisW);
                    const gap = 4.0;
                    final cellSize = ((gridW - gap * (cols - 1)) / cols).clamp(10.0, 26.0);
                    final gridH = rows * cellSize + (rows - 1) * gap;

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_mode == 0)
                          SizedBox(
                            width: axisW,
                            height: gridH,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: List.generate(7, (r) {
                                return SizedBox(
                                  height: cellSize,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      _shortDays[r],
                                      style: FlText.caption(context).copyWith(fontSize: 10.5),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                        SizedBox(
                          width: gridW,
                          height: gridH,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (details) {
                              final dx = details.localPosition.dx;
                              final dy = details.localPosition.dy;
                              final stepX = (gridW + gap) / cols;
                              final stepY = cellSize + gap;
                              final c = (dx / stepX).floor().clamp(0, cols - 1);
                              final r = (dy / stepY).floor().clamp(0, rows - 1);
                              final idx = r * cols + c;
                              HapticFeedback.selectionClick();
                              final nextSel = _selectedIndex == idx ? null : idx;
                              setState(() {
                                _selectedIndex = nextSel;
                              });
                              if (nextSel != null) {
                                _cellPop.snapTo(0.0);
                                _cellPop.springTo(1.0, _popSpring, initialVelocity: 4.5);
                              } else {
                                _cellPop.springTo(0.0, _popSpring);
                              }
                            },
                            child: RepaintBoundary(
                              child: AnimatedBuilder(
                                animation: _cellPop,
                                builder: (context, _) => CustomPaint(
                                  size: Size(gridW, gridH),
                                  painter: _HeatmapGridPainter(
                                    rows: rows,
                                    cols: cols,
                                    gap: gap,
                                    values: values,
                                    alertFlags: alertFlags,
                                    ramp: ramp,
                                    alertColor: status.warn,
                                    selectedIndex: _selectedIndex,
                                    selectionPop: _cellPop.value,
                                    selectionRingColor: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Footer: selected cell readout + 5-step intensity legend
          Row(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      ...previousChildren,
                      if (currentChild != null) currentChild,
                    ],
                  ),
                  child: Text(
                    readout,
                    key: ValueKey<String>(readout),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FlText.caption(
                      context,
                      emphasized: _selectedIndex != null,
                      color: _selectedIndex != null
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('低', style: FlText.caption(context).copyWith(fontSize: 10.5)),
                  const SizedBox(width: 4),
                  for (int i = 0; i < ramp.length; i++) ...[
                    if (i > 0) const SizedBox(width: 2.5),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: ramp[i],
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  Text('高', style: FlText.caption(context).copyWith(fontSize: 10.5)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeatmapGridPainter extends CustomPainter {
  final int rows;
  final int cols;
  final double gap;
  final List<double> values;
  final List<bool> alertFlags;
  final List<Color> ramp;
  final Color alertColor;
  final int? selectedIndex;
  final double selectionPop;
  final Color selectionRingColor;

  const _HeatmapGridPainter({
    required this.rows,
    required this.cols,
    required this.gap,
    required this.values,
    required this.alertFlags,
    required this.ramp,
    required this.alertColor,
    required this.selectedIndex,
    required this.selectionPop,
    required this.selectionRingColor,
  });

  Color _colorFor(double v, bool isAlert) {
    if (isAlert) return alertColor;
    if (v < 0.0 || v <= 0.02) return ramp[0];
    if (v <= 0.26) return ramp[1];
    if (v <= 0.50) return ramp[2];
    if (v <= 0.74) return ramp[3];
    return ramp[4];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || rows <= 0 || cols <= 0) return;
    final cellW = (size.width - gap * (cols - 1)) / cols;
    final cellH = (size.height - gap * (rows - 1)) / rows;
    final radius = Radius.circular(math.min(cellW, cellH) * 0.28);
    final paint = Paint()..isAntiAlias = true;

    for (int r = 0; r < rows; r++) {
      final y = r * (cellH + gap);
      for (int c = 0; c < cols; c++) {
        final idx = r * cols + c;
        final x = c * (cellW + gap);
        final rect = Rect.fromLTWH(x, y, cellW, cellH);
        final val = idx < values.length ? values[idx] : -1.0;
        final isAlert = idx < alertFlags.length && alertFlags[idx];
        paint.color = _colorFor(val, isAlert);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);

        if (selectedIndex == idx) {
          final inflate = (selectionPop - 0.5).clamp(0.0, 1.0) * 1.6;
          final activeRect = rect.inflate(inflate);
          canvas.drawRRect(RRect.fromRectAndRadius(activeRect, radius), paint);
          canvas.drawRRect(
            RRect.fromRectAndRadius(activeRect.deflate(0.8), radius),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.9
              ..color = selectionRingColor
              ..isAntiAlias = true,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapGridPainter old) =>
      old.rows != rows ||
      old.cols != cols ||
      old.gap != gap ||
      old.selectedIndex != selectedIndex ||
      old.selectionPop != selectionPop ||
      old.selectionRingColor != selectionRingColor ||
      old.alertColor != alertColor ||
      !listEquals(old.values, values) ||
      !listEquals(old.alertFlags, alertFlags) ||
      !listEquals(old.ramp, ramp);
}
