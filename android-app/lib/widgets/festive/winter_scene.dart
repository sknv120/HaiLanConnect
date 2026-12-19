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
  double swayFreq;
  double swayAmp;
  double tumbleFreq;
  double depth; // 0.35 = far mist, 0.72 = mid puff/crystal, 1.0 = near bokeh
  int atlasIndex; // 0..3 soft puffs, 4..5 near bokeh, 6..7 delicate 6-fold crystal
  int tintVariant; // 0 = pure snow white, 1 = icy pearl, 2 = soft mist blue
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
    required this.swayFreq,
    required this.swayAmp,
    required this.tumbleFreq,
    required this.depth,
    required this.atlasIndex,
    required this.tintVariant,
    required this.canCollide,
  });
}

/// Smooth ~210ms landing merge particle when a flake lands gently on snow and swells the drift.
class _MergingFlake {
  double x;
  double y;
  final double size;
  final double startOpacity;
  final double normDockX;
  final double totalMass;
  final int atlasIndex;
  double age;
  final double duration;
  double deposited;

  _MergingFlake({
    required this.x,
    required this.y,
    required this.size,
    required this.startOpacity,
    required this.normDockX,
    required this.totalMass,
    required this.atlasIndex,
    this.age = 0.0,
    this.duration = 0.21,
    this.deposited = 0.0,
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

/// Complete winter simulation & atmospheric snowfall renderer:
/// - Atmospheric 3-depth snowfall (85% soft-focus puffs/bokeh + 15% delicate 6-fold crystals)
/// - Multi-frequency aerodynamic sway, gentle buoyancy flutter, and subtle 3D tumble
/// - Smooth 210ms landing merge transition depositing snow progressively into [dockSnow]
/// - Warm-finger dock defrosting, snow brushing, and tab-switch snow shake
///
/// Note: Dock frost & snow caps are rendered directly INSIDE [FlNavigationDock]'s own
/// Transform via [DockFrostData] so they stay 100% pixel-locked across all devices & drags.
class WinterFestiveScene {
  final math.Random _rng;
  final SnowHeightField dockSnow;
  final List<_SnowFlake> _flakes = [];
  final List<_MergingFlake> _merging = [];
  final List<_SnowCrumb> _crumbs = [];
  final List<FrostMeltSpot> _meltSpots = [];

  // Reusable typed arrays for zero-allocation Canvas.drawRawAtlas batching
  Float32List _atlasTransforms = Float32List(0);
  Float32List _atlasRects = Float32List(0);
  Int32List _atlasColors = Int32List(0);

  Size _viewport = Size.zero;
  Rect? _dockRect;
  FestiveIntensity _intensity;
  int _activeTabIndex = 0;
  double _elapsedSec = 0.0;
  double _gustVelocity = 0.0;
  double _frostBoost = 0.0;
  bool _seeded = false;

  WinterFestiveScene({
    SnowHeightField? sharedDockSnow,
    int seed = 20261219,
    FestiveIntensity intensity = FestiveIntensity.balanced,
  })  : _rng = math.Random(seed),
        dockSnow = sharedDockSnow ?? SnowHeightField(sampleCount: 64, maxHeight: 15.0),
        _intensity = intensity {
    dockSnow.maxHeight = intensity.snowMaxHeight;
    dockSnow.seedInitial(
      seed: seed,
      baseDepth: 2.5 * intensity.snowDepositScale,
      kind: SnowContourKind.pill,
    );
  }

  double get elapsedSec => _elapsedSec;
  List<FrostMeltSpot> get meltSpots => _meltSpots;
  Rect? get dockRect => _dockRect;

  double get frostGrowth {
    final base = 0.44 + 0.56 * (1.0 - math.exp(-_elapsedSec / 65.0));
    return (base + _frostBoost * 0.25).clamp(0.0, 1.0);
  }

  void dispose() {}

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
    final simulatedBase = (2.8 + math.min(_elapsedSec * 0.072, 5.2)) * _intensity.snowDepositScale;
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

    // 50% far misty puffs, 40% mid fluffy puffs & occasional crystals, 10% near soft bokeh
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
    // Near bokeh flakes prefer screen outer margins so center cards & text stay crystal clear
    double x;
    if (tier == 2 && _rng.nextDouble() < 0.78) {
      x = _rng.nextBool()
          ? _rng.nextDouble() * w * 0.24
          : w * (0.76 + _rng.nextDouble() * 0.24);
    } else {
      x = _rng.nextDouble() * w;
    }

    final y = randomY ? _rng.nextDouble() * h : (-10.0 - _rng.nextDouble() * 28.0);

    if (tier == 0) {
      // Far misty snow dust (100% soft puffs)
      return _SnowFlake(
        x: x,
        y: y,
        vx: (_rng.nextDouble() - 0.5) * 5.0,
        vy: 10.0 + _rng.nextDouble() * 11.0,
        size: 1.2 + _rng.nextDouble() * 1.6,
        rotation: _rng.nextDouble() * math.pi * 2,
        rotSpeed: (_rng.nextDouble() - 0.5) * 0.4,
        opacity: 0.18 + _rng.nextDouble() * 0.22,
        phase: _rng.nextDouble() * math.pi * 2,
        swayFreq: 0.45 + _rng.nextDouble() * 0.45,
        swayAmp: 6.0 + _rng.nextDouble() * 8.0,
        tumbleFreq: 0.6 + _rng.nextDouble() * 0.6,
        depth: 0.35,
        atlasIndex: _rng.nextBool() ? 0 : 3,
        tintVariant: _rng.nextInt(3),
        canCollide: false,
      );
    }

    if (tier == 1) {
      // Mid drifting snow: ~82% soft organic snow puffs/clumps + ~18% delicate 6-fold crystals
      final isCrystal = _rng.nextDouble() < 0.18;
      return _SnowFlake(
        x: x,
        y: y,
        vx: (_rng.nextDouble() - 0.5) * 9.0,
        vy: 21.0 + _rng.nextDouble() * 18.0,
        size: isCrystal ? (4.4 + _rng.nextDouble() * 2.4) : (2.6 + _rng.nextDouble() * 2.6),
        rotation: _rng.nextDouble() * math.pi * 2,
        rotSpeed: (_rng.nextDouble() - 0.5) * (isCrystal ? 0.95 : 0.65),
        opacity: isCrystal ? (0.40 + _rng.nextDouble() * 0.24) : (0.46 + _rng.nextDouble() * 0.30),
        phase: _rng.nextDouble() * math.pi * 2,
        swayFreq: 0.72 + _rng.nextDouble() * 0.65,
        swayAmp: 11.0 + _rng.nextDouble() * 13.0,
        tumbleFreq: 0.95 + _rng.nextDouble() * 0.9,
        depth: 0.72,
        atlasIndex: isCrystal ? (6 + _rng.nextInt(2)) : _rng.nextInt(4),
        tintVariant: _rng.nextInt(3),
        canCollide: _rng.nextDouble() < 0.76,
      );
    }

    // Near atmospheric bokeh flakes: ~72% dreamy out-of-focus snow puffs + ~28% soft-lit crystals
    final isCrystal = _rng.nextDouble() < 0.28;
    return _SnowFlake(
      x: x,
      y: y,
      vx: (_rng.nextDouble() - 0.5) * 12.0,
      vy: 34.0 + _rng.nextDouble() * 22.0,
      size: isCrystal ? (6.4 + _rng.nextDouble() * 3.0) : (6.8 + _rng.nextDouble() * 4.6),
      rotation: _rng.nextDouble() * math.pi * 2,
      rotSpeed: (_rng.nextDouble() - 0.5) * 0.85,
      opacity: isCrystal ? (0.46 + _rng.nextDouble() * 0.26) : (0.34 + _rng.nextDouble() * 0.24),
      phase: _rng.nextDouble() * math.pi * 2,
      swayFreq: 0.85 + _rng.nextDouble() * 0.70,
      swayAmp: 14.0 + _rng.nextDouble() * 16.0,
      tumbleFreq: 1.1 + _rng.nextDouble() * 0.8,
      depth: 1.0,
      atlasIndex: isCrystal ? (6 + _rng.nextInt(2)) : (4 + _rng.nextInt(2)),
      tintVariant: _rng.nextInt(3),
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

  /// Triggers an interactive winter gust + soft crystal burst.
  void triggerCelebrate({Offset? normalizedOrigin, int count = 34, bool boost = true}) {
    final w = _viewport.width > 0 ? _viewport.width : 412.0;
    final h = _viewport.height > 0 ? _viewport.height : 915.0;
    final origin = normalizedOrigin != null
        ? Offset(normalizedOrigin.dx.clamp(0.08, 0.92) * w, normalizedOrigin.dy.clamp(0.08, 0.85) * h)
        : Offset(w * 0.5, h * 0.28);
    if (boost) {
      _gustVelocity = (_rng.nextBool() ? 1.0 : -1.0) * 62.0;
      _frostBoost = 1.0;
    }
    _spawnSnowCrumbs(origin, count: count, upwardBoost: 86.0, wideBurst: true);
  }

  /// Brushes off accumulated snow and resets frost crystallization (triggered from Settings).
  void clearSnowAndFrost() {
    final dock = _dockRect;
    if (dock != null && dock.width > 12) {
      for (int i = 0; i < 4; i++) {
        final t = 0.16 + i * 0.22;
        _spawnSnowCrumbs(
          Offset(dock.left + dock.width * t, dock.top),
          count: 5,
          upwardBoost: 62.0,
        );
      }
    }
    dockSnow.clear(residual: 0.35);
    _merging.clear();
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
      final speed = (wideBurst ? 78.0 : 38.0) + _rng.nextDouble() * (wideBurst ? 120.0 : 78.0);
      _crumbs.add(
        _SnowCrumb(
          x: origin.dx + (_rng.nextDouble() - 0.5) * (wideBurst ? 10.0 : 28.0),
          y: origin.dy + (_rng.nextDouble() - 0.5) * 6.0,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - upwardBoost * (wideBurst ? 0.42 : 0.35),
          size: (wideBurst ? 2.8 : 1.8) + _rng.nextDouble() * (wideBurst ? 4.0 : 2.4),
          life: 0.0,
          maxLife: (wideBurst ? 1.15 : 0.55) + _rng.nextDouble() * 0.55,
          rotation: _rng.nextDouble() * math.pi * 2,
          rotSpeed: (_rng.nextDouble() - 0.5) * 4.2,
          crystal: wideBurst ? _rng.nextDouble() < 0.25 : _rng.nextDouble() < 0.15,
        ),
      );
    }
  }

  void tick(double dt) {
    _elapsedSec += dt;
    if (_gustVelocity.abs() > 0.2) {
      _gustVelocity *= math.pow(0.30, dt).toDouble();
    } else {
      _gustVelocity = 0.0;
    }
    if (_frostBoost > 0.001) {
      _frostBoost = math.max(0.0, _frostBoost - dt * 0.45);
    }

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

    // Gentle multi-frequency global ambient breeze
    final globalWind = 7.5 * math.sin(_elapsedSec * 0.34) +
        3.8 * math.sin(_elapsedSec * 0.77 + 1.4) +
        _gustVelocity;

    for (final f in _flakes) {
      final prevY = f.y;

      // Per-flake aerodynamic curl/flutter so snow drifts gently side-to-side & buoys softly
      final localSway = math.sin(_elapsedSec * f.swayFreq + f.phase) * f.swayAmp +
          math.cos(_elapsedSec * f.swayFreq * 0.53 + f.y * 0.013) * (f.swayAmp * 0.38);
      final targetVx = globalWind * f.depth + localSway;
      f.vx += (targetVx - f.vx) * (1.0 - math.exp(-dt * 2.1));

      // Gentle buoyancy ripple (flakes float/slow momentarily like real powder in still air)
      final floatRipple = 1.0 + 0.18 * math.sin(_elapsedSec * (f.swayFreq * 1.15) + f.phase * 1.7);
      f.x += f.vx * dt;
      f.y += f.vy * floatRipple * (1.0 + _gustVelocity.abs() * 0.005) * dt;
      f.rotation += f.rotSpeed * dt;

      if (f.x < -18.0) f.x += w + 36.0;
      if (f.x > w + 18.0) f.x -= w + 36.0;

      // Trajectory collision against floating dock snow crest -> smooth 210ms landing merge!
      if (hasDock && f.canCollide && f.x >= dock.left + 8.0 && f.x <= dock.right - 8.0) {
        final normX = ((f.x - dock.left) / dock.width).clamp(0.0, 1.0);
        final surfaceY = SnowHeightField.surfaceYForRect(dock, f.x, kind: SnowContourKind.pill) -
            dockSnow.heightAtNormalized(normX);
        if (prevY <= surfaceY + 4.0 && f.y >= surfaceY) {
          final mass = (f.depth >= 0.95 ? 0.46 : 0.28) * _intensity.snowDepositScale;
          if (_merging.length < 32) {
            _merging.add(
              _MergingFlake(
                x: f.x,
                y: surfaceY,
                size: f.size,
                startOpacity: f.opacity,
                normDockX: normX,
                totalMass: mass,
                atlasIndex: f.atlasIndex,
              ),
            );
          } else {
            dockSnow.depositNormalized(normX, mass, kind: SnowContourKind.pill);
          }
          // Recycle flake gracefully back above top edge
          f.y = -12.0 - _rng.nextDouble() * 26.0;
          f.x = _rng.nextDouble() * w;
          continue;
        }
      }

      if (f.y > h + 18.0) {
        f.y = -12.0 - _rng.nextDouble() * 28.0;
        if (f.depth >= 0.95 && _rng.nextDouble() < 0.78) {
          f.x = _rng.nextBool()
              ? _rng.nextDouble() * w * 0.24
              : w * (0.76 + _rng.nextDouble() * 0.24);
        } else {
          f.x = _rng.nextDouble() * w;
        }
      }
    }

    // Advance 210ms landing merges and inject snow gradually into the heightfield
    for (int i = _merging.length - 1; i >= 0; i--) {
      final m = _merging[i];
      m.age += dt;
      final frac = (m.age / m.duration).clamp(0.0, 1.0);
      final targetDep = m.totalMass * frac;
      final deltaDep = targetDep - m.deposited;
      if (deltaDep > 0.001) {
        dockSnow.depositNormalized(m.normDockX, deltaDep, kind: SnowContourKind.pill);
        m.deposited = targetDep;
      }
      m.y += 6.5 * dt;
      if (m.age >= m.duration) {
        _merging.removeAt(i);
      }
    }

    dockSnow.stepSettle(dt, kind: SnowContourKind.pill);

    for (int i = _crumbs.length - 1; i >= 0; i--) {
      final c = _crumbs[i];
      c.life += dt;
      if (c.life >= c.maxLife) {
        _crumbs.removeAt(i);
        continue;
      }
      final damp = math.pow(0.955, dt * 60.0).toDouble();
      c.vx *= damp;
      c.vy = c.vy * damp + 170.0 * dt;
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

    // 1. 3-depth atmospheric snowfall (batched drawRawAtlas)
    _paintSnowfall(canvas, size, isDark: isDark);

    // 2. Gentle 210ms landing merge flakes dissolving softly into the dock snow crest
    _paintMergingFlakes(canvas, isDark: isDark);

    // 3. Scattered brushed snow crumbs & burst flakes
    _paintCrumbs(canvas, isDark: isDark);
  }

  Color _flakeTint(bool isDark, int variant, bool isCrystal) {
    if (isDark) {
      return switch (variant) {
        0 => const Color(0xFFFFFFFF),
        1 => const Color(0xFFF0F9FF),
        _ => const Color(0xFFDCEFFF),
      };
    }
    // Light mode: delicate misty glacier-silver hues so soft snow puffs feel airy, never dark blue stickers
    if (isCrystal) {
      return switch (variant) {
        0 => const Color(0xFF6BA6D6),
        1 => const Color(0xFF7CB2DE),
        _ => const Color(0xFF5D9BCE),
      };
    }
    return switch (variant) {
      0 => const Color(0xFF8ABAE0),
      1 => const Color(0xFF73ABD6),
      _ => const Color(0xFFA2C9E8),
    };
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
        if (isConsoleTab && (f.depth >= 0.95 || i.isOdd)) continue;

        final edgeFade = f.y < 24.0
            ? (f.y / 24.0).clamp(0.0, 1.0)
            : (f.y > size.height - 28.0
                ? ((size.height - f.y) / 28.0).clamp(0.0, 1.0)
                : 1.0);
        // Subtle 3D tumbling perspective shimmer
        final tumble = 0.78 + 0.22 * math.cos(_elapsedSec * f.tumbleFreq + f.phase);
        // Protect central card reading band subtly while keeping atmospheric depth alive
        final centerAtten = (f.x > size.width * 0.22 && f.x < size.width * 0.78)
            ? (f.depth >= 0.95 ? 0.62 : 0.80)
            : 1.0;
        final alpha = (f.opacity * edgeFade * tumble * centerAtten * (isDark ? 0.92 : 0.78))
            .clamp(0.0, 1.0);
        if (alpha <= 0.03) continue;

        final scale = (f.size * 2.25 * (0.90 + 0.10 * tumble)) / tile;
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

        final tint = _flakeTint(isDark, f.tintVariant, f.atlasIndex >= 6);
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

    // Soft Canvas fallback before async atlas finishes baking
    final paint = Paint()..isAntiAlias = true;
    for (int i = 0; i < _flakes.length; i++) {
      final f = _flakes[i];
      if (isConsoleTab && (f.depth >= 0.95 || i.isOdd)) continue;
      final isCrystal = f.atlasIndex >= 6;
      final alpha = (f.opacity * (isDark ? 0.90 : 0.74)).clamp(0.0, 1.0);
      final color = _flakeTint(isDark, f.tintVariant, isCrystal);
      canvas.save();
      canvas.translate(f.x, f.y);
      canvas.rotate(f.rotation);
      if (isCrystal) {
        FestiveWinterAssets.drawOrnateSnowCrystal(
          canvas,
          paint,
          radius: f.size,
          variant: f.atlasIndex % 2,
          color: color,
          alpha: alpha,
        );
      } else {
        paint
          ..style = PaintingStyle.fill
          ..shader = ui.Gradient.radial(
            Offset.zero,
            f.size * 0.95,
            [color.withValues(alpha: alpha), color.withValues(alpha: 0.0)],
          );
        canvas.drawCircle(Offset.zero, f.size * 0.95, paint);
        paint.shader = null;
      }
      canvas.restore();
    }
  }

  void _paintMergingFlakes(Canvas canvas, {required bool isDark}) {
    if (_merging.isEmpty) return;
    final paint = Paint()..isAntiAlias = true;
    final baseCol = isDark ? const Color(0xFFF5FBFF) : const Color(0xFF7CB2DE);

    for (final m in _merging) {
      final p = (m.age / m.duration).clamp(0.0, 1.0);
      final ease = Curves.easeOutCubic.transform(1.0 - p);
      final alpha = (m.startOpacity * ease * (isDark ? 0.95 : 0.78)).clamp(0.0, 1.0);
      if (alpha <= 0.02) continue;
      final r = m.size * (0.45 + 0.65 * ease);
      paint
        ..style = PaintingStyle.fill
        ..shader = ui.Gradient.radial(
          Offset(m.x, m.y),
          r,
          [baseCol.withValues(alpha: alpha), baseCol.withValues(alpha: 0.0)],
        );
      canvas.drawCircle(Offset(m.x, m.y), r, paint);
    }
    paint.shader = null;
  }

  void _paintCrumbs(Canvas canvas, {required bool isDark}) {
    if (_crumbs.isEmpty) return;
    final paint = Paint()..isAntiAlias = true;
    final color = isDark ? const Color(0xFFF0FAFF) : const Color(0xFF69A5D5);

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
          alpha: alpha * 0.85,
        );
      } else {
        paint
          ..style = PaintingStyle.fill
          ..shader = ui.Gradient.radial(
            Offset.zero,
            c.size * 0.85 * (1.0 - p * 0.3),
            [color.withValues(alpha: alpha * 0.90), color.withValues(alpha: 0.0)],
          );
        canvas.drawCircle(Offset.zero, c.size * 0.85 * (1.0 - p * 0.3), paint);
        paint.shader = null;
      }
      canvas.restore();
    }
  }
}
