import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import 'festive_quality.dart';
import 'festive_textures.dart';
import 'snow_height_field.dart';

class FrostMeltSpot {
  double x;
  double y;
  double radius;
  double age;
  final double holdDuration;
  final double refreezeDuration;

  FrostMeltSpot({
    required this.x,
    required this.y,
    required this.radius,
    this.age = 0.0,
    this.holdDuration = 0.45,
    this.refreezeDuration = 6.8,
  });

  double get strength {
    if (age <= holdDuration) return 1.0;
    final t = ((age - holdDuration) / refreezeDuration).clamp(0.0, 1.0);
    return Curves.easeInOut.transform(1.0 - t);
  }

  bool get isExpired => age >= holdDuration + refreezeDuration;
}

class _SnowFlake {
  double x;
  double y;
  double vx;
  double vy;
  double size;
  double rotation;
  double rotSpeed;
  double opacity;
  double phase;
  double depth; // 0 = far dust, 1 = mid collidable, 2 = foreground crystal
  int atlasIndex; // 0..5 ornate crystal, 6..7 bokeh disc
  bool canCollide;

  _SnowFlake({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.size,
    required this.rotation,
    required this.rotSpeed,
    required this.opacity,
    required this.phase,
    required this.depth,
    required this.atlasIndex,
    required this.canCollide,
  });
}

class _SnowCrumb {
  double x;
  double y;
  double vx;
  double vy;
  double size;
  double life;
  double maxLife;
  double rotation;
  double rotSpeed;
  bool crystal;

  _SnowCrumb({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.size,
    required this.life,
    required this.maxLife,
    required this.rotation,
    required this.rotSpeed,
    required this.crystal,
  });
}

/// Complete winter simulation & layered painter:
/// - L1: Screen-corner creeping frost (GLSL shader backed by procedural RGB data texture + Canvas fallback)
/// - L2: Physical 1D heightfield snow accumulation on floating dock (grows deeper over time + overhangs + icicles)
/// - L3: 3-depth parallax snowfall using batched Canvas.drawRawAtlas + soft wind field
/// - L4: Warm-finger frost melting, direct snow brushing, tab-switch snow shake, and gust bursts
class WinterFestiveScene {
  final math.Random _rng;
  final SnowHeightField dockSnow = SnowHeightField(sampleCount: 64, maxHeight: 14.5);
  final List<_SnowFlake> _flakes = [];
  final List<_SnowCrumb> _crumbs = [];
  final List<FrostMeltSpot> _meltSpots = [];

  // Cached fallback dendritic branches for Canvas mode (normalized in 0..1 space)
  late final List<FrostBranchSegment> _fallbackBranches =
      FestiveWinterAssets.generateCornerFrostBranches(1.0, seed: 20261219);

  // Reusable typed arrays for zero-allocation Canvas.drawRawAtlas batching
  Float32List _atlasTransforms = Float32List(0);
  Float32List _atlasRects = Float32List(0);
  Int32List _atlasColors = Int32List(0);

  // 4 dedicated FragmentShader instances (one per corner patch) so uniform buffers
  // never collide across drawRect calls and handles stay valid through rasterization.
  List<ui.FragmentShader>? _cornerShaders;

  Size _viewport = Size.zero;
  Rect? _dockRect;
  FestiveIntensity _intensity;
  int _activeTabIndex = 0;
  double _elapsedSec = 0.0;
  double _gustVelocity = 0.0;
  double _frostBoost = 0.0;
  bool _seeded = false;

  WinterFestiveScene({
    int seed = 20261219,
    FestiveIntensity intensity = FestiveIntensity.balanced,
  })  : _rng = math.Random(seed),
        _intensity = intensity {
    dockSnow.maxHeight = intensity.snowMaxHeight;
    dockSnow.seedInitial(
      seed: seed,
      baseDepth: 2.6 * intensity.snowDepositScale,
      kind: SnowContourKind.pill,
    );
  }

  void dispose() {
    final shaders = _cornerShaders;
    _cornerShaders = null;
    if (shaders != null) {
      for (final s in shaders) {
        s.dispose();
      }
    }
  }

  double get frostGrowth {
    // Starts visibly frosted (~44%) and slowly crystallizes to full lush tendrils (~100% over 75s)
    final base = 0.44 + 0.56 * (1.0 - math.exp(-_elapsedSec / 65.0));
    return (base + _frostBoost * 0.25).clamp(0.0, 1.0);
  }

  void setIntensity(FestiveIntensity next) {
    if (_intensity == next) return;
    _intensity = next;
    dockSnow.maxHeight = next.snowMaxHeight;
    if (_viewport.width > 0 && _viewport.height > 0) {
      _rebalanceFlakes();
    }
  }

  void setActiveTab(int tabIndex) {
    _activeTabIndex = tabIndex;
  }

  void setDockRect(Rect? rect) {
    _dockRect = rect;
  }

  void ensureViewport(Size size) {
    if (size.isEmpty) return;
    final changed = (_viewport.width - size.width).abs() > 2.0 ||
        (_viewport.height - size.height).abs() > 2.0;
    _viewport = size;
    if (!_seeded || changed) {
      _seeded = true;
      _rebalanceFlakes();
    }
  }

  /// Advances state to a deterministic fixed timestamp (used by golden preview tests).
  void applyDeterministicSnapshot(Duration elapsed, Size viewport, Rect? dockRect) {
    _viewport = viewport;
    _dockRect = dockRect;
    _elapsedSec = elapsed.inMilliseconds / 1000.0;
    _seeded = true;
    _rebalanceFlakes();
    // Simulate realistic settled drifts matching the fixed elapsed time
    final simulatedBase = (2.8 + math.min(_elapsedSec * 0.075, 5.2)) * _intensity.snowDepositScale;
    dockSnow.maxHeight = _intensity.snowMaxHeight;
    dockSnow.seedInitial(
      seed: 20261219,
      baseDepth: simulatedBase.clamp(2.2, dockSnow.maxHeight * 0.65),
      kind: SnowContourKind.pill,
    );
  }

  void _rebalanceFlakes() {
    _flakes.clear();
    final w = _viewport.width > 0 ? _viewport.width : 412.0;
    final h = _viewport.height > 0 ? _viewport.height : 915.0;

    for (int i = 0; i < _intensity.farSnowCount; i++) {
      _flakes.add(_spawnFlake(w, h, tier: 0, randomY: true));
    }
    for (int i = 0; i < _intensity.midSnowCount; i++) {
      _flakes.add(_spawnFlake(w, h, tier: 1, randomY: true));
    }
    for (int i = 0; i < _intensity.nearSnowCount; i++) {
      _flakes.add(_spawnFlake(w, h, tier: 2, randomY: true));
    }
  }

  _SnowFlake _spawnFlake(double w, double h, {required int tier, required bool randomY}) {
    // Foreground ornate crystals prefer outer edges so center cards/text stay crystal clear
    double x;
    if (tier == 2 && _rng.nextDouble() < 0.72) {
      x = _rng.nextBool()
          ? _rng.nextDouble() * w * 0.24
          : w * (0.76 + _rng.nextDouble() * 0.24);
    } else {
      x = _rng.nextDouble() * w;
    }

    final y = randomY ? _rng.nextDouble() * h : (-8.0 - _rng.nextDouble() * 28.0);
    if (tier == 0) {
      return _SnowFlake(
        x: x,
        y: y,
        vx: (_rng.nextDouble() - 0.5) * 6.0,
        vy: 12.0 + _rng.nextDouble() * 14.0,
        size: 1.4 + _rng.nextDouble() * 1.8,
        rotation: _rng.nextDouble() * math.pi * 2,
        rotSpeed: (_rng.nextDouble() - 0.5) * 0.6,
        opacity: 0.22 + _rng.nextDouble() * 0.24,
        phase: _rng.nextDouble() * math.pi * 2,
        depth: 0.35,
        atlasIndex: _rng.nextBool() ? 6 : 7,
        canCollide: false,
      );
    }
    if (tier == 1) {
      return _SnowFlake(
        x: x,
        y: y,
        vx: (_rng.nextDouble() - 0.5) * 10.0,
        vy: 28.0 + _rng.nextDouble() * 22.0,
        size: 3.4 + _rng.nextDouble() * 3.0,
        rotation: _rng.nextDouble() * math.pi * 2,
        rotSpeed: (_rng.nextDouble() - 0.5) * 1.3,
        opacity: 0.45 + _rng.nextDouble() * 0.32,
        phase: _rng.nextDouble() * math.pi * 2,
        depth: 0.72,
        atlasIndex: _rng.nextDouble() < 0.65 ? _rng.nextInt(6) : 6,
        canCollide: _rng.nextDouble() < 0.72,
      );
    }
    return _SnowFlake(
      x: x,
      y: y,
      vx: (_rng.nextDouble() - 0.5) * 14.0,
      vy: 44.0 + _rng.nextDouble() * 28.0,
      size: 7.5 + _rng.nextDouble() * 4.8,
      rotation: _rng.nextDouble() * math.pi * 2,
      rotSpeed: (_rng.nextDouble() - 0.5) * 1.1,
      opacity: 0.56 + _rng.nextDouble() * 0.30,
      phase: _rng.nextDouble() * math.pi * 2,
      depth: 1.0,
      atlasIndex: _rng.nextInt(6),
      canCollide: true,
    );
  }

  /// Registers a passive pointer touch/drag for warm-finger frost melting & snow brushing.
  void handlePointer(Offset position, {required bool isMove}) {
    if (_viewport.isEmpty) return;

    // 1. Warm-finger frost melting near screen corners / top & bottom frosted borders
    final cornerMarginX = 148.0 * _intensity.frostSizeScale;
    final cornerMarginY = 148.0 * _intensity.frostSizeScale;
    final nearCorner = (position.dx < cornerMarginX || position.dx > _viewport.width - cornerMarginX) &&
        (position.dy < cornerMarginY || position.dy > _viewport.height - cornerMarginY);
    final nearTopBottomEdge = position.dy < 36.0 || position.dy > _viewport.height - 32.0;

    if (nearCorner || nearTopBottomEdge) {
      // Update nearby spot or push a new one (cap at 4 active spots matching GLSL uniforms)
      FrostMeltSpot? closest;
      double bestDist = 26.0;
      for (final s in _meltSpots) {
        final d = (Offset(s.x, s.y) - position).distance;
        if (d < bestDist) {
          bestDist = d;
          closest = s;
        }
      }
      if (closest != null) {
        closest.x = position.dx;
        closest.y = position.dy;
        closest.age = 0.0;
        closest.radius = isMove ? 34.0 : 30.0;
      } else {
        if (_meltSpots.length >= 4) {
          _meltSpots.removeAt(0);
        }
        _meltSpots.add(
          FrostMeltSpot(
            x: position.dx,
            y: position.dy,
            radius: isMove ? 34.0 : 30.0,
          ),
        );
      }
    }

    // 2. Direct snow brushing along the floating bottom dock snow cap
    final dock = _dockRect;
    if (dock != null && dock.width > 12) {
      final brushZone = Rect.fromLTRB(
        dock.left - 8,
        dock.top - dockSnow.maxHeight - 10,
        dock.right + 8,
        dock.top + 18,
      );
      if (brushZone.contains(position)) {
        final normX = ((position.dx - dock.left) / dock.width).clamp(0.0, 1.0);
        final removed = dockSnow.brushNormalized(normX, 0.11, isMove ? 0.36 : 0.22);
        if (removed > 0.25) {
          final count = (removed * 1.4).round().clamp(3, 10);
          _spawnSnowCrumbs(position, count: count, upwardBoost: 55.0);
        }
      }
    }
  }

  /// Shakes snow gently loose from the floating dock around [normalizedX] on tab switch.
  void shakeDockSnow(double normalizedX, {double strength = 0.65}) {
    final dock = _dockRect;
    if (dock == null || dock.width <= 12) return;
    final removed = dockSnow.brushNormalized(
      normalizedX.clamp(0.05, 0.95),
      0.16,
      (0.24 * strength).clamp(0.08, 0.40),
    );
    final spawnCount = math.max(6, (removed * 1.8).round()).clamp(6, 16);
    final x = dock.left + dock.width * normalizedX.clamp(0.05, 0.95);
    final baseY = SnowHeightField.surfaceYForRect(dock, x, kind: SnowContourKind.pill);
    _spawnSnowCrumbs(
      Offset(x, baseY - 2.0),
      count: spawnCount,
      upwardBoost: 72.0,
    );
  }

  /// Triggers an interactive winter gust + crystal burst + brief frost bloom.
  void triggerCelebrate({Offset? normalizedOrigin, int count = 34, bool boost = true}) {
    final w = _viewport.width > 0 ? _viewport.width : 412.0;
    final h = _viewport.height > 0 ? _viewport.height : 915.0;
    final origin = normalizedOrigin != null
        ? Offset(normalizedOrigin.dx.clamp(0.08, 0.92) * w, normalizedOrigin.dy.clamp(0.08, 0.85) * h)
        : Offset(w * 0.5, h * 0.28);
    if (boost) {
      _gustVelocity = (_rng.nextBool() ? 1.0 : -1.0) * 68.0;
      _frostBoost = 1.0;
    }
    _spawnSnowCrumbs(origin, count: count, upwardBoost: 90.0, wideBurst: true);
  }

  /// Brushes off accumulated snow and briefly melts corner frost (triggered from Settings).
  void clearSnowAndFrost() {
    final dock = _dockRect;
    if (dock != null && dock.width > 12) {
      for (int i = 0; i < 4; i++) {
        final t = 0.16 + i * 0.22;
        _spawnSnowCrumbs(
          Offset(dock.left + dock.width * t, dock.top),
          count: 5,
          upwardBoost: 65.0,
        );
      }
    }
    dockSnow.clear(residual: 0.4);
    _elapsedSec = 0.0;
    _frostBoost = 0.0;
    _meltSpots.clear();
  }

  void _spawnSnowCrumbs(
    Offset origin, {
    required int count,
    double upwardBoost = 60.0,
    bool wideBurst = false,
  }) {
    const maxCrumbs = 110;
    for (int i = 0; i < count; i++) {
      if (_crumbs.length >= maxCrumbs) {
        _crumbs.removeAt(0);
      }
      final angle = wideBurst
          ? (math.pi * 2 * i / count) + (_rng.nextDouble() - 0.5) * 0.4
          : (-math.pi * 0.15 - _rng.nextDouble() * math.pi * 0.70);
      final speed = (wideBurst ? 85.0 : 42.0) + _rng.nextDouble() * (wideBurst ? 135.0 : 88.0);
      _crumbs.add(
        _SnowCrumb(
          x: origin.dx + (_rng.nextDouble() - 0.5) * (wideBurst ? 10.0 : 28.0),
          y: origin.dy + (_rng.nextDouble() - 0.5) * 6.0,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - upwardBoost * (wideBurst ? 0.45 : 0.35),
          size: (wideBurst ? 3.2 : 2.0) + _rng.nextDouble() * (wideBurst ? 4.8 : 2.6),
          life: 0.0,
          maxLife: (wideBurst ? 1.15 : 0.55) + _rng.nextDouble() * 0.55,
          rotation: _rng.nextDouble() * math.pi * 2,
          rotSpeed: (_rng.nextDouble() - 0.5) * 5.0,
          crystal: wideBurst ? _rng.nextDouble() < 0.6 : _rng.nextDouble() < 0.35,
        ),
      );
    }
  }

  void tick(double dt) {
    _elapsedSec += dt;
    if (_gustVelocity.abs() > 0.2) {
      _gustVelocity *= math.pow(0.28, dt).toDouble();
    } else {
      _gustVelocity = 0.0;
    }
    if (_frostBoost > 0.001) {
      _frostBoost = math.max(0.0, _frostBoost - dt * 0.45);
    }

    // Advance warm-finger melt spots
    for (int i = _meltSpots.length - 1; i >= 0; i--) {
      _meltSpots[i].age += dt;
      if (_meltSpots[i].isExpired) {
        _meltSpots.removeAt(i);
      }
    }

    if (_viewport.isEmpty) return;
    final w = _viewport.width;
    final h = _viewport.height;
    final dock = _dockRect;
    final hasDock = dock != null && dock.width > 12;

    for (final f in _flakes) {
      final prevY = f.y;
      final wind = 9.0 * math.sin(_elapsedSec * 0.44 + f.phase * 0.3) +
          4.5 * math.sin(_elapsedSec * 0.93 + f.y * 0.011) +
          _gustVelocity;
      final targetVx = wind * f.depth;
      f.vx += (targetVx - f.vx) * (1.0 - math.exp(-dt * 2.5));
      f.x += f.vx * dt;
      f.y += f.vy * (1.0 + _gustVelocity.abs() * 0.006) * dt;
      f.rotation += f.rotSpeed * dt;

      if (f.x < -16.0) f.x += w + 32.0;
      if (f.x > w + 16.0) f.x -= w + 32.0;

      // Trajectory collision against floating dock snow cap -> snow visibly piles up deeper!
      if (hasDock && f.canCollide && f.x >= dock.left + 4.0 && f.x <= dock.right - 4.0) {
        final normX = ((f.x - dock.left) / dock.width).clamp(0.0, 1.0);
        final surfaceY = SnowHeightField.surfaceYForRect(dock, f.x, kind: SnowContourKind.pill) -
            dockSnow.heightAtNormalized(normX);
        if (prevY <= surfaceY + 4.0 && f.y >= surfaceY) {
          final mass = (f.depth >= 0.95 ? 0.44 : 0.26) * _intensity.snowDepositScale;
          dockSnow.depositNormalized(normX, mass, kind: SnowContourKind.pill);
          // Recycle flake back to top sky
          f.y = -10.0 - _rng.nextDouble() * 24.0;
          f.x = _rng.nextDouble() * w;
          continue;
        }
      }

      if (f.y > h + 16.0) {
        f.y = -10.0 - _rng.nextDouble() * 26.0;
        if (f.depth >= 0.95 && _rng.nextDouble() < 0.72) {
          f.x = _rng.nextBool()
              ? _rng.nextDouble() * w * 0.24
              : w * (0.76 + _rng.nextDouble() * 0.24);
        } else {
          f.x = _rng.nextDouble() * w;
        }
      }
    }

    // Smooth lateral snowdrift settling (zero erosion so snow genuinely accumulates thicker!)
    dockSnow.stepSettle(dt, kind: SnowContourKind.pill);

    // Update scattered snow crumbs & burst crystals
    for (int i = _crumbs.length - 1; i >= 0; i--) {
      final c = _crumbs[i];
      c.life += dt;
      if (c.life >= c.maxLife) {
        _crumbs.removeAt(i);
        continue;
      }
      final damp = math.pow(0.955, dt * 60.0).toDouble();
      c.vx *= damp;
      c.vy = c.vy * damp + 180.0 * dt;
      c.x += c.vx * dt;
      c.y += c.vy * dt;
      c.rotation += c.rotSpeed * dt;
    }
  }

  void paint(
    Canvas canvas,
    Size size, {
    required bool isDark,
    required bool pureBlack,
    required bool accentGlowActive,
    required bool enableShader,
    required double safeTop,
  }) {
    if (size.isEmpty) return;

    // L1: Subtle icy top ambient veil (skipped in pureBlack OLED mode to preserve true blacks)
    if (!pureBlack) {
      final veilAlpha = accentGlowActive
          ? (isDark ? 0.14 : 0.11)
          : (isDark ? 0.08 : 0.065);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, safeTop + 108),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, safeTop + 108),
            [
              (isDark ? const Color(0xFF7DD3FC) : const Color(0xFF38BDF8))
                  .withValues(alpha: veilAlpha),
              const Color(0x007DD3FC),
            ],
          ),
      );
    }

    // L1b: Screen-corner creeping frost crystallization (GLSL shader or feathered Canvas fallback)
    _paintFrostCorners(
      canvas,
      size,
      isDark: isDark,
      pureBlack: pureBlack,
      enableShader: enableShader,
      safeTop: safeTop,
    );

    // L2: Physical heightfield snow cap hugging the floating bottom dock
    final dock = _dockRect;
    if (dock != null && dock.width > 12) {
      SnowCapRenderer.paintSnowCap(
        canvas,
        rect: dock,
        field: dockSnow,
        kind: SnowContourKind.pill,
        isDark: isDark,
        pureBlack: pureBlack,
        drawIcicles: true,
      );
    }

    // L3: Multi-depth snowfall (batched drawRawAtlas when ready, fast Canvas fallback otherwise)
    _paintSnowfall(canvas, size, isDark: isDark);

    // L4: Scattered brushed snow crumbs & celebration crystals
    _paintCrumbs(canvas, isDark: isDark);
  }

  void _paintFrostCorners(
    Canvas canvas,
    Size size, {
    required bool isDark,
    required bool pureBlack,
    required bool enableShader,
    required double safeTop,
  }) {
    final sizeScale = _intensity.frostSizeScale;
    // Keep frost hugging the outer bezel corners so header titles & dock icons stay crystal clear
    final topW = math.min(size.width * 0.30, 114.0 * sizeScale);
    final topH = math.min(size.height * 0.13, (safeTop + 56.0) * sizeScale);
    final botW = math.min(size.width * 0.23, 84.0 * sizeScale);
    final botH = math.min(size.height * 0.095, 76.0 * sizeScale);

    final patches = <({Rect rect, double code})>[
      (rect: Rect.fromLTWH(0, 0, topW, topH), code: 0.0),
      (rect: Rect.fromLTWH(size.width - topW, 0, topW, topH), code: 1.0),
      (rect: Rect.fromLTWH(0, size.height - botH, botW, botH), code: 2.0),
      (rect: Rect.fromLTWH(size.width - botW, size.height - botH, botW, botH), code: 3.0),
    ];

    final growth = frostGrowth;
    final baseOpacity = ((isDark ? (pureBlack ? 0.56 : 0.72) : 0.80) * _intensity.frostOpacityScale)
        .clamp(0.24, 0.90);

    // Subtle crystalline bezel glaze softly connecting frozen corners along all 4 outer rims
    final edgeIce = isDark ? const Color(0xFF9CD8FF) : const Color(0xFF569FD1);
    final edgeAlpha = baseOpacity * growth * (isDark ? (pureBlack ? 0.12 : 0.20) : 0.25);
    if (edgeAlpha > 0.01) {
      final topBand = math.max(18.0, safeTop * 0.72) * sizeScale;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, topBand),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, topBand),
            [edgeIce.withValues(alpha: edgeAlpha), edgeIce.withValues(alpha: 0.0)],
          ),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, size.height - 14.0 * sizeScale, size.width, 14.0 * sizeScale),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, size.height),
            Offset(0, size.height - 14.0 * sizeScale),
            [edgeIce.withValues(alpha: edgeAlpha * 0.80), edgeIce.withValues(alpha: 0.0)],
          ),
      );
      final sideBand = 8.0 * sizeScale;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, sideBand, size.height),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(sideBand, 0),
            [edgeIce.withValues(alpha: edgeAlpha * 0.52), edgeIce.withValues(alpha: 0.0)],
          ),
      );
      canvas.drawRect(
        Rect.fromLTWH(size.width - sideBand, 0, sideBand, size.height),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(size.width, 0),
            Offset(size.width - sideBand, 0),
            [edgeIce.withValues(alpha: edgeAlpha * 0.52), edgeIce.withValues(alpha: 0.0)],
          ),
      );
    }

    if (enableShader && FestiveWinterAssets.isShaderReady) {
      final prog = FestiveWinterAssets.frostProgram!;
      final frostImg = FestiveWinterAssets.frostDataImage!;
      _cornerShaders ??= List<ui.FragmentShader>.generate(
        4,
        (_) => prog.fragmentShader(),
      );

      final iceBlue = isDark ? const Color(0xFF9CD8FF) : const Color(0xFF569FD1);
      final iceWhite = isDark ? const Color(0xFFF0FAFF) : const Color(0xFFFFFFFF);

      for (int pIdx = 0; pIdx < patches.length; pIdx++) {
        final patch = patches[pIdx];
        final r = patch.rect;
        final shader = _cornerShaders![pIdx];
        shader
          ..setImageSampler(0, frostImg)
          ..setFloat(0, r.left)
          ..setFloat(1, r.top)
          ..setFloat(2, r.width)
          ..setFloat(3, r.height)
          ..setFloat(4, growth)
          ..setFloat(5, _elapsedSec)
          ..setFloat(6, baseOpacity)
          ..setFloat(7, patch.code)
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
          if (s < _meltSpots.length) {
            final m = _meltSpots[s];
            shader
              ..setFloat(slot, m.x)
              ..setFloat(slot + 1, m.y)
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

        canvas.drawRect(r, Paint()..shader = shader);
      }
      return;
    }

    // Crisp deterministic Canvas dendritic frost fallback (also used in headless golden tests)
    _paintFrostCornersFallback(
      canvas,
      patches,
      growth: growth,
      baseOpacity: baseOpacity,
      isDark: isDark,
      pureBlack: pureBlack,
    );
  }

  void _paintFrostCornersFallback(
    Canvas canvas,
    List<({Rect rect, double code})> patches, {
    required double growth,
    required double baseOpacity,
    required bool isDark,
    required bool pureBlack,
  }) {
    final iceBlue = isDark
        ? (pureBlack ? const Color(0xFF8CC7F0) : const Color(0xFF9AD8FF))
        : const Color(0xFF539BD0);
    final iceWhite = isDark ? const Color(0xFFEEFAFF) : const Color(0xFFFFFFFF);
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final haloPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (final patch in patches) {
      final r = patch.rect;
      final flipX = patch.code == 1.0 || patch.code == 3.0;
      final flipY = patch.code == 2.0 || patch.code == 3.0;

      canvas.save();
      canvas.translate(flipX ? r.right : r.left, flipY ? r.bottom : r.top);
      canvas.scale(flipX ? -1.0 : 1.0, flipY ? -1.0 : 1.0);

      // Thin icy corner glaze sheet
      final glazeR = math.min(r.width, r.height) * (0.72 + growth * 0.22);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, r.width, r.height),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            glazeR,
            [
              iceBlue.withValues(alpha: baseOpacity * (isDark ? 0.28 : 0.34)),
              iceBlue.withValues(alpha: baseOpacity * (isDark ? 0.10 : 0.14)),
              iceBlue.withValues(alpha: 0.0),
            ],
            const [0.0, 0.45, 1.0],
          ),
      );

      for (final seg in _fallbackBranches) {
        if (seg.order > growth) continue;
        final reveal = ((growth - seg.order) / 0.12).clamp(0.0, 1.0);
        final sx = seg.start.dx * r.width;
        final sy = seg.start.dy * r.height;
        final ex = seg.end.dx * r.width;
        final ey = seg.end.dy * r.height;

        // Compute world midpoint for warm-finger melt attenuation
        double meltFade = 1.0;
        if (_meltSpots.isNotEmpty) {
          final wx = flipX ? (r.right - (sx + ex) * 0.5) : (r.left + (sx + ex) * 0.5);
          final wy = flipY ? (r.bottom - (sy + ey) * 0.5) : (r.top + (sy + ey) * 0.5);
          for (final m in _meltSpots) {
            final d = (Offset(wx, wy) - Offset(m.x, m.y)).distance;
            if (d < m.radius) {
              final heat = (1.0 - d / m.radius) * m.strength;
              meltFade = math.min(meltFade, 1.0 - heat * 0.92);
            }
          }
        }
        if (meltFade <= 0.04) continue;

        final alpha = (seg.density * reveal * baseOpacity * meltFade).clamp(0.0, 0.95);
        final wPx = math.max(0.75, seg.width * math.min(r.width, r.height));

        // Cool blue icy halo beneath white crystal spine (key for Light Mode legibility!)
        haloPaint
          ..strokeWidth = wPx + (isDark ? 1.2 : 1.7)
          ..color = iceBlue.withValues(alpha: alpha * (isDark ? 0.42 : 0.56));
        canvas.drawLine(Offset(sx, sy), Offset(ex, ey), haloPaint);

        strokePaint
          ..strokeWidth = wPx
          ..color = Color.lerp(iceBlue, iceWhite, seg.facet)!.withValues(alpha: alpha);
        canvas.drawLine(Offset(sx, sy), Offset(ex, ey), strokePaint);
      }

      canvas.restore();
    }
  }

  void _paintSnowfall(Canvas canvas, Size size, {required bool isDark}) {
    final isConsoleTab = _activeTabIndex == 2;
    final atlas = FestiveWinterAssets.snowAtlasImage;

    if (atlas != null) {
      final count = _flakes.length;
      if (_atlasTransforms.length < count * 4) {
        _atlasTransforms = Float32List(count * 4);
        _atlasRects = Float32List(count * 4);
        _atlasColors = Int32List(count);
      }
      int emitted = 0;
      const tile = FestiveWinterAssets.snowTileSize;
      const halfTile = tile * 0.5;

      for (int i = 0; i < count; i++) {
        final f = _flakes[i];
        // Dial down foreground crystals & density on Console tab to protect terminal legibility
        if (isConsoleTab && (f.depth >= 0.95 || i.isOdd)) continue;

        final edgeFade = f.y < 24.0
            ? (f.y / 24.0).clamp(0.0, 1.0)
            : (f.y > size.height - 34.0
                ? ((size.height - f.y) / 34.0).clamp(0.0, 1.0)
                : 1.0);
        final twinkle = 0.84 + 0.16 * math.sin(_elapsedSec * 2.1 + f.phase);
        // Subtle center reading-zone attenuation for mid/near flakes
        final centerBand = (f.x > size.width * 0.24 && f.x < size.width * 0.76) ? 0.80 : 1.0;
        final alpha = (f.opacity * edgeFade * twinkle * centerBand * (isDark ? 0.94 : 0.86))
            .clamp(0.0, 1.0);
        if (alpha <= 0.03) continue;

        final scale = (f.size * 2.2) / tile;
        final scos = math.cos(f.rotation) * scale;
        final ssin = math.sin(f.rotation) * scale;
        final tx = f.x - scos * halfTile + ssin * halfTile;
        final ty = f.y - ssin * halfTile - scos * halfTile;

        final tIdx = emitted * 4;
        _atlasTransforms[tIdx] = scos;
        _atlasTransforms[tIdx + 1] = ssin;
        _atlasTransforms[tIdx + 2] = tx;
        _atlasTransforms[tIdx + 3] = ty;

        final left = (f.atlasIndex * tile).toDouble();
        _atlasRects[tIdx] = left;
        _atlasRects[tIdx + 1] = 0.0;
        _atlasRects[tIdx + 2] = left + tile;
        _atlasRects[tIdx + 3] = tile.toDouble();

        final tint = isDark
            ? (f.depth >= 0.95 ? const Color(0xFFF0FAFF) : const Color(0xFFD6EEFF))
            : (f.depth >= 0.95 ? const Color(0xFF4790C8) : const Color(0xFF66A9DB));
        _atlasColors[emitted] = tint.withValues(alpha: alpha).toARGB32();
        emitted++;
      }

      if (emitted > 0) {
        canvas.drawRawAtlas(
          atlas,
          Float32List.sublistView(_atlasTransforms, 0, emitted * 4),
          Float32List.sublistView(_atlasRects, 0, emitted * 4),
          Int32List.sublistView(_atlasColors, 0, emitted),
          BlendMode.modulate,
          null,
          Paint()..filterQuality = FilterQuality.low,
        );
      }
      return;
    }

    // Fast Canvas fallback before async atlas finishes baking
    final paint = Paint()..isAntiAlias = true;
    for (int i = 0; i < _flakes.length; i++) {
      final f = _flakes[i];
      if (isConsoleTab && (f.depth >= 0.95 || i.isOdd)) continue;
      final alpha = (f.opacity * (isDark ? 0.92 : 0.82)).clamp(0.0, 1.0);
      final color = isDark ? const Color(0xFFE6F6FF) : const Color(0xFF539BD0);
      canvas.save();
      canvas.translate(f.x, f.y);
      canvas.rotate(f.rotation);
      if (f.depth >= 0.95) {
        FestiveWinterAssets.drawOrnateSnowCrystal(
          canvas,
          paint,
          radius: f.size,
          variant: f.atlasIndex % 6,
          color: color,
          alpha: alpha,
        );
      } else {
        paint
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: alpha);
        canvas.drawCircle(Offset.zero, f.size * 0.55, paint);
      }
      canvas.restore();
    }
  }

  void _paintCrumbs(Canvas canvas, {required bool isDark}) {
    if (_crumbs.isEmpty) return;
    final paint = Paint()..isAntiAlias = true;
    final color = isDark ? const Color(0xFFF0FAFF) : const Color(0xFF4F96CC);

    for (final c in _crumbs) {
      final p = (c.life / c.maxLife).clamp(0.0, 1.0);
      final alpha = Curves.easeOut.transform(1.0 - p).clamp(0.0, 1.0);
      if (alpha <= 0.02) continue;

      canvas.save();
      canvas.translate(c.x, c.y);
      canvas.rotate(c.rotation);
      if (c.crystal) {
        FestiveWinterAssets.drawOrnateSnowCrystal(
          canvas,
          paint,
          radius: c.size * (1.0 - p * 0.25),
          variant: 0,
          color: color,
          alpha: alpha * 0.92,
        );
      } else {
        paint
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: alpha * 0.88);
        canvas.drawCircle(Offset.zero, c.size * 0.48 * (1.0 - p * 0.3), paint);
      }
      canvas.restore();
    }
  }
}
