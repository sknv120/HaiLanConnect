import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import '../../services/festive_service.dart';
import 'festive_quality.dart';

class _DecorParticle {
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

  _DecorParticle({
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

class _BurstSpark {
  double x;
  double y;
  double prevX;
  double prevY;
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
  final bool trail;

  _BurstSpark({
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
    required this.trail,
  })  : prevX = x,
        prevY = y;
}

/// Layered festive renderer for non-winter holidays sharing the same architecture:
/// ambient corner/top motifs + swaying physics accents + trail fireworks / ambient particles.
class OtherHolidaysScene {
  final math.Random _rng;
  final List<_DecorParticle> _ambient = [];
  final List<_BurstSpark> _sparks = [];

  FestiveThemeInfo _holiday;
  FestiveIntensity _intensity;
  Size _viewport = Size.zero;
  int _activeTabIndex = 0;

  double _clockSec = 0.0;
  double _flurryBoost = 0.0;
  double _swayAngle = 0.0;
  double _swayVelocity = 0.0;
  double _fireworkCooldown = 2.6;

  OtherHolidaysScene({
    required FestiveThemeInfo holiday,
    int seed = 20261219,
    FestiveIntensity intensity = FestiveIntensity.balanced,
  })  : _rng = math.Random(seed),
        _holiday = holiday,
        _intensity = intensity {
    _seedAmbient();
  }

  void updateConfig(FestiveThemeInfo holiday, FestiveIntensity intensity) {
    final kindChanged = _holiday.kind != holiday.kind;
    final intensityChanged = _intensity != intensity;
    _holiday = holiday;
    _intensity = intensity;
    if (kindChanged || intensityChanged) {
      _ambient.clear();
      if (kindChanged) _sparks.clear();
      _seedAmbient();
    }
  }

  void setActiveTab(int tabIndex) => _activeTabIndex = tabIndex;

  void ensureViewport(Size size) {
    _viewport = size;
  }

  void applyDeterministicSnapshot(Duration elapsed, Size viewport) {
    _viewport = viewport;
    _clockSec = elapsed.inMilliseconds / 1000.0;
  }

  void handlePointer(Offset position, {required bool isMove}) {
    if (_viewport.isEmpty) return;
    // Gently nudge hanging lanterns / corner bamboo leaves when user touches upper band
    if (position.dy < _viewport.height * 0.45) {
      final dir = position.dx < _viewport.width * 0.5 ? 1.0 : -1.0;
      _swayVelocity = (_swayVelocity + dir * (isMove ? 0.55 : 0.95)).clamp(-2.8, 2.8);
    }
  }

  void triggerCelebrate({Offset? normalizedOrigin, int count = 34, bool boost = true}) {
    final w = _viewport.width > 0 ? _viewport.width : 412.0;
    final h = _viewport.height > 0 ? _viewport.height : 915.0;
    final norm = normalizedOrigin ?? const Offset(0.5, 0.28);
    final ox = norm.dx.clamp(0.08, 0.92) * w;
    final oy = norm.dy.clamp(0.08, 0.80) * h;
    if (boost) {
      _flurryBoost = math.min(1.6, _flurryBoost + 1.0);
      _swayVelocity = (_swayVelocity + 1.8).clamp(-3.2, 3.2);
    }
    _spawnFireworkBurst(Offset(ox, oy), count: count);
  }

  void _seedAmbient() {
    final baseCount = switch (_intensity) {
      FestiveIntensity.subtle => 16,
      FestiveIntensity.balanced => 24,
      FestiveIntensity.vivid => 34,
    };
    final upward = _holiday.kind == FestiveKind.springFestival ||
        _holiday.kind == FestiveKind.midAutumn ||
        _holiday.kind == FestiveKind.halloween;
    for (int i = 0; i < baseCount; i++) {
      final colors = _holiday.particleColors;
      final depth = 0.45 + _rng.nextDouble() * 0.55;
      final speed = switch (_holiday.kind) {
        FestiveKind.springFestival => 0.026 + _rng.nextDouble() * 0.032,
        FestiveKind.midAutumn => 0.022 + _rng.nextDouble() * 0.028,
        FestiveKind.dragonBoat => 0.038 + _rng.nextDouble() * 0.040,
        FestiveKind.newYear || FestiveKind.nationalDay => 0.040 + _rng.nextDouble() * 0.044,
        FestiveKind.halloween => 0.024 + _rng.nextDouble() * 0.032,
        FestiveKind.winterSnow => 0.04,
      };
      _ambient.add(
        _DecorParticle(
          nx: _rng.nextDouble(),
          ny: _rng.nextDouble(),
          vy: (upward ? -speed : speed) * depth,
          driftAmp: 0.014 + _rng.nextDouble() * 0.024,
          driftFreq: 0.55 + _rng.nextDouble() * 0.90,
          phase: _rng.nextDouble() * math.pi * 2,
          size: (4.2 + _rng.nextDouble() * 5.8) * depth,
          rotation: _rng.nextDouble() * math.pi * 2,
          rotSpeed: (_rng.nextDouble() - 0.5) * 1.4,
          opacity: (0.28 + _rng.nextDouble() * 0.42) * depth,
          color: colors[_rng.nextInt(colors.length)],
          variant: _rng.nextInt(3),
        ),
      );
    }
  }

  void _spawnFireworkBurst(Offset origin, {required int count}) {
    const maxSparks = 110;
    final colors = _holiday.particleColors;
    final isLantern = _holiday.kind == FestiveKind.springFestival ||
        _holiday.kind == FestiveKind.midAutumn;
    final isFirework = _holiday.kind == FestiveKind.newYear ||
        _holiday.kind == FestiveKind.nationalDay;

    for (int i = 0; i < count; i++) {
      if (_sparks.length >= maxSparks) _sparks.removeAt(0);
      final angle = (math.pi * 2 * i / count) + (_rng.nextDouble() - 0.5) * 0.28;
      final speed = (isFirework ? 130.0 : 100.0) + _rng.nextDouble() * (isFirework ? 160.0 : 130.0);
      _sparks.add(
        _BurstSpark(
          x: origin.dx,
          y: origin.dy,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - (isLantern ? 70.0 : 40.0),
          gravity: isLantern ? -34.0 : 210.0,
          drag: 0.948,
          size: 3.0 + _rng.nextDouble() * 4.4,
          life: 0.0,
          maxLife: 1.05 + _rng.nextDouble() * 0.70,
          rotation: _rng.nextDouble() * math.pi * 2,
          rotSpeed: (_rng.nextDouble() - 0.5) * 4.5,
          color: colors[_rng.nextInt(colors.length)],
          trail: isFirework || _rng.nextDouble() < 0.45,
        ),
      );
    }
  }

  void tick(double dt) {
    _clockSec += dt;
    if (_flurryBoost > 0.001) {
      _flurryBoost = math.max(0.0, _flurryBoost - dt * 0.60);
    }

    // Damped spring pendulum for hanging lanterns / corner leaves
    final springForce = -11.5 * _swayAngle - 2.2 * _swayVelocity;
    _swayVelocity += springForce * dt;
    _swayAngle = (_swayAngle + _swayVelocity * dt).clamp(-0.42, 0.42);

    // Occasional soft ambient firework starburst in top corners on New Year / National Day
    if ((_holiday.kind == FestiveKind.newYear || _holiday.kind == FestiveKind.nationalDay) &&
        _viewport.width > 120 &&
        _activeTabIndex != 2) {
      _fireworkCooldown -= dt;
      if (_fireworkCooldown <= 0) {
        _fireworkCooldown = switch (_intensity) {
          FestiveIntensity.subtle => 6.2,
          FestiveIntensity.balanced => 4.2,
          FestiveIntensity.vivid => 2.8,
        };
        final leftSide = _rng.nextBool();
        final fx = leftSide
            ? _viewport.width * (0.14 + _rng.nextDouble() * 0.14)
            : _viewport.width * (0.72 + _rng.nextDouble() * 0.14);
        final fy = 64.0 + _rng.nextDouble() * 88.0;
        _spawnFireworkBurst(Offset(fx, fy), count: 16);
      }
    }

    final speedMult = 1.0 + _flurryBoost * 1.35;
    final upward = _holiday.kind == FestiveKind.springFestival ||
        _holiday.kind == FestiveKind.midAutumn ||
        _holiday.kind == FestiveKind.halloween;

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

    for (int i = _sparks.length - 1; i >= 0; i--) {
      final s = _sparks[i];
      s.life += dt;
      if (s.life >= s.maxLife) {
        _sparks.removeAt(i);
        continue;
      }
      s.prevX = s.x;
      s.prevY = s.y;
      final damp = math.pow(s.drag, dt * 60.0).toDouble();
      s.vx *= damp;
      s.vy = s.vy * damp + s.gravity * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      s.rotation += s.rotSpeed * dt;
    }
  }

  void paint(
    Canvas canvas,
    Size size, {
    required bool isDark,
    required bool pureBlack,
    required bool accentGlowActive,
    required double safeTop,
  }) {
    if (size.isEmpty) return;

    // 1. Subtle top seasonal aura (skipped in pureBlack to preserve OLED blacks)
    if (!pureBlack) {
      final glowAlpha = (accentGlowActive
              ? (isDark ? 0.18 : 0.14)
              : (isDark ? 0.10 : 0.08)) *
          _intensity.frostOpacityScale;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, safeTop + 124),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, safeTop + 124),
            [
              _holiday.secondaryGlowColor.withValues(alpha: glowAlpha.clamp(0.0, 0.30)),
              _holiday.accentColor.withValues(alpha: (glowAlpha * 0.38).clamp(0.0, 0.16)),
              _holiday.accentColor.withValues(alpha: 0.0),
            ],
            const [0.0, 0.45, 1.0],
          ),
      );
    }

    // 2. Signature Holiday Corner & Edge Motifs
    _paintCornerSignature(canvas, size, isDark: isDark, safeTop: safeTop);

    // 3. Ambient particles (dialed down on Console tab)
    final isConsole = _activeTabIndex == 2;
    final paint = Paint()..isAntiAlias = true;
    for (int i = 0; i < _ambient.length; i++) {
      if (isConsole && i.isOdd) continue;
      final p = _ambient[i];
      final x = p.nx * size.width;
      final y = p.ny * size.height;
      final edgeFade = y < 26
          ? (y / 26).clamp(0.0, 1.0)
          : (y > size.height - 42 ? ((size.height - y) / 42).clamp(0.0, 1.0) : 1.0);
      final twinkle = 0.80 + 0.20 * math.sin(_clockSec * 2.1 + p.phase);
      final alpha = (p.opacity * edgeFade * twinkle * (isDark ? 0.90 : 0.78)).clamp(0.0, 1.0);
      if (alpha <= 0.02) continue;

      canvas.save();
      canvas.translate(x, y);
      switch (_holiday.kind) {
        case FestiveKind.springFestival:
          if (p.variant == 0) {
            _drawMiniLantern(canvas, paint, p.size * 1.1, p.color, alpha);
          } else {
            canvas.rotate(p.rotation);
            _drawFourPointStar(canvas, paint, p.size * 0.72, p.color, alpha * 0.9);
          }
          break;
        case FestiveKind.midAutumn:
          if (p.variant == 0) {
            _drawSkyLantern(canvas, paint, p.size * 1.15, p.color, alpha);
          } else {
            canvas.rotate(p.rotation);
            _drawOsmanthusPetal(canvas, paint, p.size * 0.78, p.color, alpha);
          }
          break;
        case FestiveKind.dragonBoat:
          canvas.rotate(p.rotation);
          _drawLeaf(canvas, paint, p.size * 1.15, p.color, alpha);
          break;
        case FestiveKind.newYear:
        case FestiveKind.nationalDay:
          canvas.rotate(p.rotation);
          if (p.variant == 0) {
            _drawFourPointStar(canvas, paint, p.size * 0.86, p.color, alpha);
          } else {
            paint
              ..style = PaintingStyle.fill
              ..color = p.color.withValues(alpha: alpha * 0.85);
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset.zero, width: p.size * 1.35, height: p.size * 0.44),
                Radius.circular(p.size * 0.2),
              ),
              paint,
            );
          }
          break;
        case FestiveKind.halloween:
          canvas.rotate(p.rotation);
          if (p.variant == 0) {
            _drawFourPointStar(canvas, paint, p.size * 0.78, p.color, alpha);
          } else {
            paint
              ..style = PaintingStyle.fill
              ..shader = ui.Gradient.radial(
                Offset.zero,
                p.size * 0.75,
                [p.color.withValues(alpha: alpha), p.color.withValues(alpha: 0.0)],
              );
            canvas.drawCircle(Offset.zero, p.size * 0.75, paint);
            paint.shader = null;
          }
          break;
        case FestiveKind.winterSnow:
          break;
      }
      canvas.restore();
    }

    // 4. Firework / Celebration Spark Trails
    for (final s in _sparks) {
      final progress = (s.life / s.maxLife).clamp(0.0, 1.0);
      final alpha = Curves.easeOut.transform(1.0 - progress).clamp(0.0, 1.0);
      if (alpha <= 0.02) continue;

      if (s.trail) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.2, s.size * 0.46 * (1.0 - progress * 0.4))
          ..color = s.color.withValues(alpha: alpha * 0.86);
        canvas.drawLine(Offset(s.prevX, s.prevY), Offset(s.x, s.y), paint);
      }

      canvas.save();
      canvas.translate(s.x, s.y);
      canvas.rotate(s.rotation);
      _drawFourPointStar(canvas, paint, s.size * (1.05 - progress * 0.35), s.color, alpha);
      canvas.restore();
    }
  }

  void _paintCornerSignature(
    Canvas canvas,
    Size size, {
    required bool isDark,
    required double safeTop,
  }) {
    final sway = _swayAngle + math.sin(_clockSec * 1.45) * 0.055;
    final scale = _intensity.frostSizeScale;
    final paint = Paint()..isAntiAlias = true;

    switch (_holiday.kind) {
      case FestiveKind.springFestival:
        // Left & right hanging silk palace lanterns with golden caps & swaying tassels
        _drawPalaceLantern(
          canvas,
          paint,
          anchor: Offset(26.0, safeTop + 2.0),
          cordLen: 16.0 * scale,
          radius: 13.0 * scale,
          sway: sway,
          isDark: isDark,
        );
        _drawPalaceLantern(
          canvas,
          paint,
          anchor: Offset(size.width - 26.0, safeTop + 2.0),
          cordLen: 22.0 * scale,
          radius: 11.0 * scale,
          sway: -sway * 0.85,
          isDark: isDark,
        );
        break;

      case FestiveKind.midAutumn:
        // Luminous jade-gold full moon & drifting cloud wisp in upper-right sky
        final moonCenter = Offset(size.width - 42.0, safeTop + 36.0);
        final moonR = 20.0 * scale;
        paint
          ..style = PaintingStyle.fill
          ..shader = ui.Gradient.radial(
            moonCenter,
            moonR * 2.5,
            [
              const Color(0xFFFDE68A).withValues(alpha: isDark ? 0.34 : 0.24),
              const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.12 : 0.08),
              const Color(0x00FDE68A),
            ],
            const [0.0, 0.45, 1.0],
          );
        canvas.drawCircle(moonCenter, moonR * 2.5, paint);
        paint
          ..shader = ui.Gradient.radial(
            moonCenter + Offset(-moonR * 0.25, -moonR * 0.25),
            moonR * 1.2,
            [
              const Color(0xFFFFFBEB).withValues(alpha: isDark ? 0.85 : 0.72),
              const Color(0xFFFDE68A).withValues(alpha: isDark ? 0.65 : 0.50),
            ],
          );
        canvas.drawCircle(moonCenter, moonR, paint);
        paint.shader = null;
        break;

      case FestiveKind.dragonBoat:
        // Corner swaying bamboo / zongzi leaves at top left & right
        for (final right in const [false, true]) {
          canvas.save();
          canvas.translate(right ? size.width : 0.0, safeTop * 0.5);
          if (right) canvas.scale(-1.0, 1.0);
          canvas.rotate(sway * 0.4);
          for (int i = 0; i < 3; i++) {
            canvas.save();
            canvas.rotate(0.28 + i * 0.34);
            _drawLeaf(
              canvas,
              paint,
              (24.0 - i * 4.5) * scale,
              i == 1 ? const Color(0xFF059669) : const Color(0xFF10B981),
              isDark ? 0.42 : 0.34,
            );
            canvas.restore();
          }
          canvas.restore();
        }
        break;

      case FestiveKind.halloween:
        // Crisp corner spiderwebs at top-left & top-right
        _drawCornerWeb(canvas, paint, Offset.zero, 76.0 * scale, flipX: false, isDark: isDark);
        _drawCornerWeb(
          canvas,
          paint,
          Offset(size.width, 0),
          76.0 * scale,
          flipX: true,
          isDark: isDark,
        );
        break;

      case FestiveKind.newYear:
      case FestiveKind.nationalDay:
      case FestiveKind.winterSnow:
        break;
    }
  }

  void _drawPalaceLantern(
    Canvas canvas,
    Paint paint, {
    required Offset anchor,
    required double cordLen,
    required double radius,
    required double sway,
    required bool isDark,
  }) {
    canvas.save();
    canvas.translate(anchor.dx, anchor.dy);
    canvas.rotate(sway);

    // Gold hanging cord
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFFF59E0B).withValues(alpha: 0.72);
    canvas.drawLine(Offset.zero, Offset(0, cordLen), paint);

    final bodyCenter = Offset(0, cordLen + radius * 0.95);
    // Soft warm glow halo
    paint
      ..style = PaintingStyle.fill
      ..shader = ui.Gradient.radial(
        bodyCenter,
        radius * 2.2,
        [
          const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.30 : 0.18),
          const Color(0x00DC2626),
        ],
      );
    canvas.drawCircle(bodyCenter, radius * 2.2, paint);

    // 3D silk lantern body
    paint.shader = ui.Gradient.radial(
      bodyCenter + Offset(-radius * 0.25, -radius * 0.2),
      radius * 1.4,
      const [
        Color(0xE8FDE047),
        Color(0xE6EF4444),
        Color(0xDC991B1B),
      ],
      const [0.0, 0.45, 1.0],
    );
    final bodyRect = Rect.fromCenter(center: bodyCenter, width: radius * 2.15, height: radius * 1.72);
    canvas.drawRRect(RRect.fromRectAndRadius(bodyRect, Radius.circular(radius * 0.82)), paint);
    paint.shader = null;

    // Gold top & bottom rim caps
    paint.color = const Color(0xFFFBBF24).withValues(alpha: 0.90);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: bodyCenter + Offset(0, -radius * 0.88), width: radius * 0.95, height: 3.0),
        const Radius.circular(1.5),
      ),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: bodyCenter + Offset(0, radius * 0.88), width: radius * 0.82, height: 2.8),
        const Radius.circular(1.4),
      ),
      paint,
    );

    // Swaying silk tassel with secondary lag angle
    final tasselTop = bodyCenter + Offset(0, radius * 1.0);
    final tasselTip = tasselTop + Offset(math.sin(sway * 1.45) * 6.0, radius * 1.15);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFDC2626).withValues(alpha: 0.82);
    canvas.drawLine(tasselTop, tasselTip, paint);
    canvas.restore();
  }

  void _drawCornerWeb(
    Canvas canvas,
    Paint paint,
    Offset corner,
    double radius, {
    required bool flipX,
    required bool isDark,
  }) {
    canvas.save();
    canvas.translate(corner.dx, corner.dy);
    if (flipX) canvas.scale(-1.0, 1.0);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = (isDark ? const Color(0xFFC4B5FD) : const Color(0xFF7C3AED))
          .withValues(alpha: isDark ? 0.34 : 0.24);

    const spokes = 5;
    for (int i = 0; i < spokes; i++) {
      final a = (math.pi * 0.5) * (i / (spokes - 1));
      canvas.drawLine(Offset.zero, Offset(math.cos(a) * radius, math.sin(a) * radius), paint);
    }
    for (final frac in const [0.32, 0.58, 0.84]) {
      final r = radius * frac;
      final path = Path();
      for (int i = 0; i < spokes; i++) {
        final a = (math.pi * 0.5) * (i / (spokes - 1));
        final pt = Offset(math.cos(a) * r, math.sin(a) * r);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          final prevA = (math.pi * 0.5) * ((i - 1) / (spokes - 1));
          final midA = (a + prevA) * 0.5;
          final sagR = r * 0.86;
          path.quadraticBezierTo(
            math.cos(midA) * sagR,
            math.sin(midA) * sagR,
            pt.dx,
            pt.dy,
          );
        }
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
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

  void _drawMiniLantern(Canvas canvas, Paint paint, double s, Color color, double alpha) {
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.88);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: s * 1.15, height: s * 0.90),
        Radius.circular(s * 0.42),
      ),
      paint,
    );
    paint.color = const Color(0xFFFDE047).withValues(alpha: alpha * 0.90);
    canvas.drawRect(Rect.fromCenter(center: Offset(0, -s * 0.48), width: s * 0.5, height: s * 0.14), paint);
    canvas.drawRect(Rect.fromCenter(center: Offset(0, s * 0.48), width: s * 0.42, height: s * 0.12), paint);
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
    paint.color = const Color(0xFFFFFBEB).withValues(alpha: alpha * 0.90);
    canvas.drawCircle(Offset(0, s * 0.26), s * 0.16, paint);
  }

  void _drawOsmanthusPetal(Canvas canvas, Paint paint, double s, Color color, double alpha) {
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.88);
    for (int i = 0; i < 4; i++) {
      canvas.save();
      canvas.rotate(i * math.pi * 0.5);
      canvas.drawOval(Rect.fromCenter(center: Offset(0, -s * 0.45), width: s * 0.52, height: s * 0.72), paint);
      canvas.restore();
    }
  }

  void _drawLeaf(Canvas canvas, Paint paint, double s, Color color, double alpha) {
    final path = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(s * 0.55, s * 0.5, 0, s * 1.65)
      ..quadraticBezierTo(-s * 0.55, s * 0.5, 0, 0)
      ..close();
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.86);
    canvas.drawPath(path, paint);
  }
}
