import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../services/festive_service.dart';
import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';
import 'fl_card.dart';
import 'fl_controls.dart';

class FestiveBurstRequest {
  final Offset? normalizedOrigin;
  final int count;

  const FestiveBurstRequest({this.normalizedOrigin, this.count = 32});
}

/// Coordinates interactive festive bursts and brief wind flurries across pages
/// without triggering full widget rebuilds.
class FestiveEffectController extends ChangeNotifier {
  final List<FestiveBurstRequest> _pending = [];
  double _boostRequest = 0.0;
  int _tapCounter = 0;

  int nextTapIndex() => _tapCounter++;

  void triggerBurst({Offset? normalizedOrigin, int count = 34, bool boost = true}) {
    _pending.add(FestiveBurstRequest(normalizedOrigin: normalizedOrigin, count: count));
    if (boost) {
      _boostRequest = 1.0;
    }
    notifyListeners();
  }

  List<FestiveBurstRequest> takePendingBursts() {
    if (_pending.isEmpty) return const [];
    final copy = List<FestiveBurstRequest>.from(_pending);
    _pending.clear();
    return copy;
  }

  double takeBoostRequest() {
    final v = _boostRequest;
    _boostRequest = 0.0;
    return v;
  }
}

/// Non-interactive seasonal ambient particle and burst overlay.
/// Uses a single [RepaintBoundary] and [CustomPainter] driven by a [Ticker]
/// so scrolling stays smooth without rebuilding widgets.
class FestiveOverlay extends StatefulWidget {
  final FestiveThemeInfo? holiday;
  final bool enabled;
  final bool accentGlowActive;
  final FestiveEffectController controller;

  const FestiveOverlay({
    super.key,
    required this.holiday,
    required this.enabled,
    required this.accentGlowActive,
    required this.controller,
  });

  @override
  State<FestiveOverlay> createState() => _FestiveOverlayState();
}

class _FestiveOverlayState extends State<FestiveOverlay>
    with SingleTickerProviderStateMixin {
  static const int _ambientCount = 24;
  static const int _maxBurstParticles = 96;

  final math.Random _rng = math.Random(20261219);
  final List<_AmbientParticle> _ambient = [];
  final List<_BurstParticle> _bursts = [];
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);

  Ticker? _ticker;
  Duration _lastElapsed = Duration.zero;
  double _clockSec = 0.0;
  double _flurryBoost = 0.0;
  Size _viewport = Size.zero;
  bool _tickerModeEnabled = true;

  bool get _isActive => widget.enabled && widget.holiday != null;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onEffectRequested);
    _seedAmbient();
  }

  @override
  void didUpdateWidget(covariant FestiveOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onEffectRequested);
      widget.controller.addListener(_onEffectRequested);
    }
    if (oldWidget.holiday?.kind != widget.holiday?.kind) {
      _ambient.clear();
      _bursts.clear();
      _seedAmbient();
    }
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeEnabled = TickerMode.valuesOf(context).enabled;
    _syncTicker();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onEffectRequested);
    _ticker?.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _syncTicker() {
    final shouldTick = _isActive && _tickerModeEnabled;
    if (shouldTick) {
      if (_ticker == null) {
        _lastElapsed = Duration.zero;
        _ticker = createTicker(_onTick)..start();
      } else if (!_ticker!.isActive) {
        _lastElapsed = Duration.zero;
        _ticker!.start();
      }
    } else {
      _ticker?.stop();
      _lastElapsed = Duration.zero;
    }
  }

  void _seedAmbient() {
    final holiday = widget.holiday;
    if (holiday == null) return;
    _ambient.clear();
    final upward = holiday.kind == FestiveKind.springFestival ||
        holiday.kind == FestiveKind.midAutumn ||
        holiday.kind == FestiveKind.halloween;
    for (int i = 0; i < _ambientCount; i++) {
      _ambient.add(_spawnAmbient(holiday, randomY: true, upward: upward));
    }
  }

  _AmbientParticle _spawnAmbient(
    FestiveThemeInfo holiday, {
    required bool randomY,
    required bool upward,
  }) {
    final colors = holiday.particleColors;
    final color = colors[_rng.nextInt(colors.length)];
    final depth = 0.45 + _rng.nextDouble() * 0.55;
    final baseSpeed = switch (holiday.kind) {
      FestiveKind.winterSnow => 0.045 + _rng.nextDouble() * 0.055,
      FestiveKind.springFestival => 0.032 + _rng.nextDouble() * 0.038,
      FestiveKind.midAutumn => 0.028 + _rng.nextDouble() * 0.032,
      FestiveKind.dragonBoat => 0.050 + _rng.nextDouble() * 0.050,
      FestiveKind.newYear || FestiveKind.nationalDay => 0.055 + _rng.nextDouble() * 0.055,
      FestiveKind.halloween => 0.032 + _rng.nextDouble() * 0.040,
    };
    return _AmbientParticle(
      nx: _rng.nextDouble(),
      ny: randomY ? _rng.nextDouble() : (upward ? 1.06 : -0.06),
      vy: (upward ? -baseSpeed : baseSpeed) * depth,
      driftAmp: 0.012 + _rng.nextDouble() * 0.022,
      driftFreq: 0.55 + _rng.nextDouble() * 0.95,
      phase: _rng.nextDouble() * math.pi * 2,
      size: (4.2 + _rng.nextDouble() * 6.5) * depth,
      rotation: _rng.nextDouble() * math.pi * 2,
      rotSpeed: (_rng.nextDouble() - 0.5) * 1.4,
      opacity: (0.28 + _rng.nextDouble() * 0.42) * depth,
      color: color,
      variant: _rng.nextInt(3),
    );
  }

  void _onEffectRequested() {
    if (!_isActive) {
      widget.controller.takePendingBursts();
      widget.controller.takeBoostRequest();
      return;
    }
    final holiday = widget.holiday!;
    final requests = widget.controller.takePendingBursts();
    final boost = widget.controller.takeBoostRequest();
    if (boost > 0) {
      _flurryBoost = math.min(1.8, _flurryBoost + boost);
    }
    for (final req in requests) {
      _spawnBurst(holiday, req.normalizedOrigin ?? const Offset(0.82, 0.10), req.count);
    }
    _paintTick.value++;
  }

  void _spawnBurst(FestiveThemeInfo holiday, Offset normOrigin, int count) {
    final w = _viewport.width > 0 ? _viewport.width : 400.0;
    final h = _viewport.height > 0 ? _viewport.height : 840.0;
    final ox = normOrigin.dx.clamp(0.08, 0.92) * w;
    final oy = normOrigin.dy.clamp(0.06, 0.85) * h;
    final colors = holiday.particleColors;
    final isSnow = holiday.kind == FestiveKind.winterSnow;
    final isLantern = holiday.kind == FestiveKind.springFestival ||
        holiday.kind == FestiveKind.midAutumn;

    for (int i = 0; i < count; i++) {
      if (_bursts.length >= _maxBurstParticles) {
        _bursts.removeAt(0);
      }
      final angle = (math.pi * 2 * i / count) + (_rng.nextDouble() - 0.5) * 0.35;
      final speed = (isSnow ? 95.0 : 145.0) + _rng.nextDouble() * (isSnow ? 150.0 : 210.0);
      final vx = math.cos(angle) * speed;
      final vy = math.sin(angle) * speed - (isLantern ? 90.0 : 55.0);
      _bursts.add(
        _BurstParticle(
          x: ox,
          y: oy,
          vx: vx,
          vy: vy,
          gravity: isLantern ? -38.0 : (isSnow ? 120.0 : 290.0),
          drag: isSnow ? 0.965 : 0.952,
          size: 3.4 + _rng.nextDouble() * 5.2,
          life: 0.0,
          maxLife: 1.15 + _rng.nextDouble() * 0.75,
          rotation: _rng.nextDouble() * math.pi * 2,
          rotSpeed: (_rng.nextDouble() - 0.5) * 5.0,
          color: colors[_rng.nextInt(colors.length)],
          sparkle: _rng.nextBool(),
        ),
      );
    }
  }

  void _onTick(Duration elapsed) {
    if (!_isActive) return;
    final dtRaw = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    final dt = dtRaw.clamp(0.001, 0.05);
    _clockSec += dt;

    if (_flurryBoost > 0.001) {
      _flurryBoost = math.max(0.0, _flurryBoost - dt * 0.65);
    }

    final holiday = widget.holiday!;
    final speedMult = 1.0 + _flurryBoost * 1.45;
    final upward = holiday.kind == FestiveKind.springFestival ||
        holiday.kind == FestiveKind.midAutumn ||
        holiday.kind == FestiveKind.halloween;

    for (final p in _ambient) {
      p.ny += p.vy * speedMult * dt;
      p.nx += math.sin(_clockSec * p.driftFreq + p.phase) * p.driftAmp * dt;
      p.rotation += p.rotSpeed * dt;

      if (p.nx < -0.05) p.nx += 1.10;
      if (p.nx > 1.05) p.nx -= 1.10;

      if (!upward && p.ny > 1.08) {
        p.ny = -0.06;
        p.nx = _rng.nextDouble();
      } else if (upward && p.ny < -0.08) {
        p.ny = 1.06;
        p.nx = _rng.nextDouble();
      }
    }

    for (int i = _bursts.length - 1; i >= 0; i--) {
      final b = _bursts[i];
      b.life += dt;
      if (b.life >= b.maxLife) {
        _bursts.removeAt(i);
        continue;
      }
      final damp = math.pow(b.drag, dt * 60.0).toDouble();
      b.vx *= damp;
      b.vy = b.vy * damp + b.gravity * dt;
      b.x += b.vx * dt;
      b.y += b.vy * dt;
      b.rotation += b.rotSpeed * dt;
    }

    _paintTick.value++;
  }

  @override
  Widget build(BuildContext context) {
    final holiday = widget.holiday;
    if (!widget.enabled || holiday == null) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final safeTop = MediaQuery.paddingOf(context).top;
    final glowAlpha = widget.accentGlowActive
        ? (isDark ? 0.22 : 0.16)
        : (isDark ? 0.11 : 0.08);

    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            _viewport = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: [
                // Subtle seasonal ambient top aura (never obscures text or cards)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: safeTop + 132,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          holiday.secondaryGlowColor.withValues(alpha: glowAlpha),
                          holiday.accentColor.withValues(alpha: glowAlpha * 0.42),
                          holiday.accentColor.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),
                ),

                // Ambient + interactive burst particle canvas
                CustomPaint(
                  painter: _FestiveParticlePainter(
                    repaint: _paintTick,
                    holiday: holiday,
                    isDark: isDark,
                    ambient: _ambient,
                    bursts: _bursts,
                    clockSec: () => _clockSec,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AmbientParticle {
  double nx;
  double ny;
  final double vy;
  final double driftAmp;
  final double driftFreq;
  final double phase;
  final double size;
  double rotation;
  final double rotSpeed;
  final double opacity;
  final Color color;
  final int variant;

  _AmbientParticle({
    required this.nx,
    required this.ny,
    required this.vy,
    required this.driftAmp,
    required this.driftFreq,
    required this.phase,
    required this.size,
    required this.rotation,
    required this.rotSpeed,
    required this.opacity,
    required this.color,
    required this.variant,
  });
}

class _BurstParticle {
  double x;
  double y;
  double vx;
  double vy;
  final double gravity;
  final double drag;
  final double size;
  double life;
  final double maxLife;
  double rotation;
  final double rotSpeed;
  final Color color;
  final bool sparkle;

  _BurstParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.gravity,
    required this.drag,
    required this.size,
    required this.life,
    required this.maxLife,
    required this.rotation,
    required this.rotSpeed,
    required this.color,
    required this.sparkle,
  });
}

class _FestiveParticlePainter extends CustomPainter {
  final FestiveThemeInfo holiday;
  final bool isDark;
  final List<_AmbientParticle> ambient;
  final List<_BurstParticle> bursts;
  final double Function() clockSec;

  _FestiveParticlePainter({
    required super.repaint,
    required this.holiday,
    required this.isDark,
    required this.ambient,
    required this.bursts,
    required this.clockSec,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = clockSec();
    final paint = Paint()..isAntiAlias = true;

    for (final p in ambient) {
      final x = p.nx * size.width;
      final y = p.ny * size.height;
      // Keep bottom dock & middle reading band ultra-clean while keeping edges lively
      final edgeFade = y < 28
          ? (y / 28).clamp(0.0, 1.0)
          : (y > size.height - 48
              ? ((size.height - y) / 48).clamp(0.0, 1.0)
              : 1.0);
      final twinkle = 0.78 + 0.22 * math.sin(t * 2.2 + p.phase);
      final alpha = (p.opacity * edgeFade * twinkle * (isDark ? 0.92 : 0.72)).clamp(0.0, 1.0);
      if (alpha <= 0.02) continue;

      final effectiveColor = (!isDark && holiday.kind == FestiveKind.winterSnow)
          ? Color.lerp(p.color, const Color(0xFF0284C7), 0.42)!
          : p.color;

      _drawAmbientShape(canvas, paint, holiday.kind, x, y, p.size, p.rotation, p.variant, effectiveColor, alpha);
    }

    for (final b in bursts) {
      final progress = (b.life / b.maxLife).clamp(0.0, 1.0);
      final alpha = Curves.easeOut.transform(1.0 - progress).clamp(0.0, 1.0);
      if (alpha <= 0.02) continue;
      final effectiveColor = (!isDark && holiday.kind == FestiveKind.winterSnow)
          ? Color.lerp(b.color, const Color(0xFF0284C7), 0.48)!
          : b.color;

      canvas.save();
      canvas.translate(b.x, b.y);
      canvas.rotate(b.rotation);
      if (holiday.kind == FestiveKind.winterSnow) {
        _drawSnowflake(canvas, paint, b.size * (1.0 - progress * 0.25), effectiveColor, alpha * 0.95);
      } else if (b.sparkle) {
        _drawFourPointStar(canvas, paint, b.size * (1.15 - progress * 0.35), effectiveColor, alpha * 0.95);
      } else {
        paint
          ..style = PaintingStyle.fill
          ..color = effectiveColor.withValues(alpha: alpha * 0.9);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: b.size * 1.4, height: b.size * 0.58),
            Radius.circular(b.size * 0.28),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  void _drawAmbientShape(
    Canvas canvas,
    Paint paint,
    FestiveKind kind,
    double x,
    double y,
    double size,
    double rotation,
    int variant,
    Color color,
    double alpha,
  ) {
    canvas.save();
    canvas.translate(x, y);
    switch (kind) {
      case FestiveKind.winterSnow:
        canvas.rotate(rotation);
        if (variant == 0) {
          _drawSnowflake(canvas, paint, size, color, alpha);
        } else {
          paint
            ..style = PaintingStyle.fill
            ..color = color.withValues(alpha: alpha * 0.85);
          canvas.drawCircle(Offset.zero, size * 0.34, paint);
        }
        break;

      case FestiveKind.springFestival:
        if (variant == 0) {
          _drawLantern(canvas, paint, size * 1.15, color, alpha);
        } else {
          canvas.rotate(rotation);
          _drawFourPointStar(canvas, paint, size * 0.72, color, alpha * 0.9);
        }
        break;

      case FestiveKind.midAutumn:
        if (variant == 0) {
          _drawSkyLantern(canvas, paint, size * 1.15, color, alpha);
        } else {
          canvas.rotate(rotation);
          _drawFourPointStar(canvas, paint, size * 0.72, color, alpha * 0.9);
        }
        break;

      case FestiveKind.dragonBoat:
        canvas.rotate(rotation);
        _drawLeaf(canvas, paint, size * 1.15, color, alpha);
        break;

      case FestiveKind.newYear:
      case FestiveKind.nationalDay:
        canvas.rotate(rotation);
        if (variant == 0) {
          _drawFourPointStar(canvas, paint, size * 0.85, color, alpha);
        } else {
          paint
            ..style = PaintingStyle.fill
            ..color = color.withValues(alpha: alpha * 0.85);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: size * 1.35, height: size * 0.45),
              Radius.circular(size * 0.2),
            ),
            paint,
          );
        }
        break;

      case FestiveKind.halloween:
        canvas.rotate(rotation);
        if (variant == 0) {
          _drawFourPointStar(canvas, paint, size * 0.8, color, alpha);
        } else {
          paint
            ..style = PaintingStyle.fill
            ..color = color.withValues(alpha: alpha * 0.75);
          canvas.drawCircle(Offset.zero, size * 0.38, paint);
        }
        break;
    }
    canvas.restore();
  }

  void _drawSnowflake(Canvas canvas, Paint paint, double r, Color color, double alpha) {
    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.0, r * 0.16)
      ..color = color.withValues(alpha: alpha);
    for (int i = 0; i < 3; i++) {
      final angle = i * math.pi / 3;
      final dx = math.cos(angle) * r;
      final dy = math.sin(angle) * r;
      canvas.drawLine(Offset(-dx, -dy), Offset(dx, dy), paint);
    }
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.85);
    canvas.drawCircle(Offset.zero, r * 0.22, paint);
  }

  void _drawFourPointStar(Canvas canvas, Paint paint, double r, Color color, double alpha) {
    final inner = r * 0.30;
    final path = Path()
      ..moveTo(0, -r)
      ..lineTo(inner, -inner)
      ..lineTo(r, 0)
      ..lineTo(inner, inner)
      ..lineTo(0, r)
      ..lineTo(-inner, inner)
      ..lineTo(-r, 0)
      ..lineTo(-inner, -inner)
      ..close();
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha);
    canvas.drawPath(path, paint);
  }

  void _drawLantern(Canvas canvas, Paint paint, double s, Color color, double alpha) {
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.88);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: s * 1.15, height: s * 0.92),
      Radius.circular(s * 0.42),
    );
    canvas.drawRRect(body, paint);
    paint.color = const Color(0xFFFDE047).withValues(alpha: alpha * 0.92);
    canvas.drawRect(Rect.fromCenter(center: Offset(0, -s * 0.50), width: s * 0.52, height: s * 0.14), paint);
    canvas.drawRect(Rect.fromCenter(center: Offset(0, s * 0.50), width: s * 0.44, height: s * 0.12), paint);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(0, s * 0.56), Offset(0, s * 0.88), paint);
  }

  void _drawSkyLantern(Canvas canvas, Paint paint, double s, Color color, double alpha) {
    final path = Path()
      ..moveTo(-s * 0.48, -s * 0.52)
      ..lineTo(s * 0.48, -s * 0.52)
      ..lineTo(s * 0.32, s * 0.48)
      ..lineTo(-s * 0.32, s * 0.48)
      ..close();
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.82);
    canvas.drawPath(path, paint);
    paint.color = const Color(0xFFFFFBEB).withValues(alpha: alpha * 0.9);
    canvas.drawCircle(Offset(0, s * 0.28), s * 0.16, paint);
  }

  void _drawLeaf(Canvas canvas, Paint paint, double s, Color color, double alpha) {
    final path = Path()
      ..moveTo(0, -s)
      ..quadraticBezierTo(s * 0.65, 0, 0, s)
      ..quadraticBezierTo(-s * 0.65, 0, 0, -s)
      ..close();
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.85);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _FestiveParticlePainter oldDelegate) =>
      oldDelegate.holiday.kind != holiday.kind || oldDelegate.isDark != isDark;
}

/// Interactive festive greeting sheet allowing users to fire an extra celebration
/// burst and optionally toggle the seasonal holiday accent color without overwriting
/// their saved accent preference.
Future<void> showFestiveAccentSheet(
  BuildContext context, {
  required FestiveThemeInfo holiday,
  required bool accentEnabled,
  required ValueChanged<bool> onAccentChanged,
  required VoidCallback onCelebrate,
}) async {
  var localAccent = accentEnabled;
  await showFlBottomSheet<void>(
    context: context,
    title: holiday.name,
    subtitle: holiday.subtitle,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setInner) {
        final scheme = Theme.of(ctx).colorScheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(
                color: holiday.accentColor.withValues(alpha: 0.12),
                shape: FlShape.all(FlCorner.md),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: holiday.accentColor.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(holiday.icon, color: holiday.accentColor, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      holiday.greetings.first,
                      style: FlText.subheadline(ctx, emphasized: true).copyWith(height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FlGroupedCard(
              children: [
                FlPressSurface(
                  borderRadius: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  onTap: () {
                    final next = !localAccent;
                    setInner(() => localAccent = next);
                    onAccentChanged(next);
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: holiday.accentColor,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.palette_outlined, color: Colors.white, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '启用节日限定配色',
                              style: FlText.subheadline(ctx, emphasized: true),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '临时应用当前节日强调色与微光，关闭或节后自动恢复原主题',
                              style: FlText.caption(ctx),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      FlSwitch(
                        value: localAccent,
                        onChanged: (v) {
                          setInner(() => localAccent = v);
                          onAccentChanged(v);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElasticPress(
                onTap: () {
                  HapticFeedback.mediumImpact();
                  Navigator.pop(ctx);
                  onCelebrate();
                },
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: scheme.primary,
                    shape: FlShape.full,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(holiday.icon, size: 18, color: scheme.onPrimary),
                      const SizedBox(width: 8),
                      Text(
                        '点亮节日彩蛋',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
