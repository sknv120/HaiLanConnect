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

  // 2 dedicated FragmentShader instances (left & right frosted ends of the floating dock pill)
  List<ui.FragmentShader>? _dockShaders;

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
    final shaders = _dockShaders;
    _dockShaders = null;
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

  /// Registers a passive pointer touch/drag for warm-finger dock defrosting & snow brushing.
  void handlePointer(Offset position, {required bool isMove}) {
    if (_viewport.isEmpty) return;

    final dock = _dockRect;
    if (dock == null || dock.width <= 12) return;

    // 1. Warm-finger frost melting directly on the frozen floating Liquid Glass dock
    final frostZone = dock.inflate(14.0);
    if (frostZone.contains(position)) {
      FrostMeltSpot? closest;
      double bestDist = 24.0;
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
        closest.radius = isMove ? 34.0 : 28.0;
      } else {
        if (_meltSpots.length >= 4) {
          _meltSpots.removeAt(0);
        }
        _meltSpots.add(
          FrostMeltSpot(
            x: position.dx,
            y: position.dy,
            radius: isMove ? 34.0 : 28.0,
          ),
        );
      }
    }

    // 2. Direct snow brushing along the floating bottom dock snow cap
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

    // Screen edges stay completely clean — ice crystallization & snow attach exclusively to UI widgets!
    final dock = _dockRect;
    if (dock != null && dock.width > 12) {
      // L1: Frozen ice crystallization clipped strictly onto the floating Liquid Glass dock pill
      _paintDockIceFrost(
        canvas,
        dock,
        isDark: isDark,
        pureBlack: pureBlack,
        enableShader: enableShader,
      );

      // L2: Physical heightfield snowdrifts + overhangs + icicles accumulating on the dock's top arc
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

  /// Renders crystalline ice frost clipped strictly onto the floating Liquid Glass dock capsule
  /// (curved left/right ends + icy glass rim), with real GLSL shader & warm-finger melt support.
  void _paintDockIceFrost(
    Canvas canvas,
    Rect dock, {
    required bool isDark,
    required bool pureBlack,
    required bool enableShader,
  }) {
    final r = dock.height * 0.5;
    final capsule = RRect.fromRectAndRadius(dock, Radius.circular(r));
    final growth = frostGrowth;
    final opacityScale = _intensity.frostOpacityScale;
    final baseOpacity = ((isDark ? (pureBlack ? 0.58 : 0.74) : 0.82) * opacityScale)
        .clamp(0.24, 0.92);
    final iceBlue = isDark ? const Color(0xFF9CD8FF) : const Color(0xFF529AD0);
    final iceWhite = isDark ? const Color(0xFFF0FAFF) : const Color(0xFFFFFFFF);

    canvas.save();
    canvas.clipRRect(capsule);

    // Subtle frosted top glass glaze across the capsule interior
    canvas.drawRect(
      Rect.fromLTWH(dock.left, dock.top, dock.width, dock.height * 0.48),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, dock.top),
          Offset(0, dock.top + dock.height * 0.48),
          [
            iceBlue.withValues(alpha: baseOpacity * growth * (isDark ? 0.24 : 0.28)),
            iceBlue.withValues(alpha: 0.0),
          ],
        ),
    );

    // Left & right curved end-cap crystalline frost patches on the dock pill itself
    final patchW = math.min(dock.width * 0.34, 118.0 * _intensity.frostSizeScale);
    final patches = <({Rect rect, double code})>[
      (rect: Rect.fromLTWH(dock.left, dock.top, patchW, dock.height), code: 0.0),
      (rect: Rect.fromLTWH(dock.right - patchW, dock.top, patchW, dock.height), code: 1.0),
    ];

    if (enableShader && FestiveWinterAssets.isShaderReady) {
      final prog = FestiveWinterAssets.frostProgram!;
      final frostImg = FestiveWinterAssets.frostDataImage!;
      _dockShaders ??= List<ui.FragmentShader>.generate(
        2,
        (_) => prog.fragmentShader(),
      );

      for (int pIdx = 0; pIdx < patches.length; pIdx++) {
        final patch = patches[pIdx];
        final pr = patch.rect;
        final shader = _dockShaders![pIdx];
        shader
          ..setImageSampler(0, frostImg)
          ..setFloat(0, pr.left)
          ..setFloat(1, pr.top)
          ..setFloat(2, pr.width)
          ..setFloat(3, pr.height)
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
        canvas.drawRect(pr, Paint()..shader = shader);
      }
    } else {
      _paintDockFrostFallback(
        canvas,
        patches,
        growth: growth,
        baseOpacity: baseOpacity,
        iceBlue: iceBlue,
        iceWhite: iceWhite,
        isDark: isDark,
      );
    }

    // Crisp frozen crystalline rim stroke hugging the entire floating dock silhouette
    final rimAlpha = (baseOpacity * growth * (isDark ? 0.72 : 0.80)).clamp(0.20, 0.88);
    canvas.drawRRect(
      RRect.fromRectAndRadius(dock.deflate(0.8), Radius.circular(math.max(0.0, r - 0.8))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(
          Offset(0, dock.top),
          Offset(0, dock.bottom),
          [
            iceWhite.withValues(alpha: rimAlpha),
            iceBlue.withValues(alpha: rimAlpha * 0.72),
            iceBlue.withValues(alpha: rimAlpha * 0.45),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );

    canvas.restore();
  }

  void _paintDockFrostFallback(
    Canvas canvas,
    List<({Rect rect, double code})> patches, {
    required double growth,
    required double baseOpacity,
    required Color iceBlue,
    required Color iceWhite,
    required bool isDark,
  }) {
    final haloPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final spinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (final patch in patches) {
      final pr = patch.rect;
      final flipX = patch.code == 1.0;
      canvas.save();
      canvas.translate(flipX ? pr.right : pr.left, pr.top);
      canvas.scale(flipX ? -1.0 : 1.0, 1.0);

      for (final seg in _fallbackBranches) {
        if (seg.order > growth) continue;
        final reveal = ((growth - seg.order) / 0.14).clamp(0.0, 1.0);
        final sx = seg.start.dx * pr.width;
        final sy = seg.start.dy * pr.height;
        final ex = seg.end.dx * pr.width;
        final ey = seg.end.dy * pr.height;

        double meltFade = 1.0;
        if (_meltSpots.isNotEmpty) {
          final wx = flipX ? (pr.right - (sx + ex) * 0.5) : (pr.left + (sx + ex) * 0.5);
          final wy = pr.top + (sy + ey) * 0.5;
          for (final m in _meltSpots) {
            final d = (Offset(wx, wy) - Offset(m.x, m.y)).distance;
            if (d < m.radius) {
              meltFade = math.min(meltFade, 1.0 - (1.0 - d / m.radius) * m.strength * 0.92);
            }
          }
        }
        if (meltFade <= 0.04) continue;

        final alpha = (seg.density * reveal * baseOpacity * meltFade * 0.85).clamp(0.0, 0.90);
        final wPx = math.max(0.7, seg.width * math.min(pr.width, pr.height));
        haloPaint
          ..strokeWidth = wPx + 1.5
          ..color = iceBlue.withValues(alpha: alpha * (isDark ? 0.38 : 0.55));
        canvas.drawLine(Offset(sx, sy), Offset(ex, ey), haloPaint);
        spinePaint
          ..strokeWidth = wPx
          ..color = Color.lerp(iceBlue, iceWhite, seg.facet)!.withValues(alpha: alpha);
        canvas.drawLine(Offset(sx, sy), Offset(ex, ey), spinePaint);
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
