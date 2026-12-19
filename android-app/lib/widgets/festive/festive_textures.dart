import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Holds procedurally baked offscreen winter textures and the optional GLSL frost program.
/// Baked ONCE asynchronously so runtime frames pay zero fractal generation overhead.
class FestiveWinterAssets {
  static const String frostShaderAsset = 'shaders/festive_frost.frag';
  static const int frostTexSize = 256;
  static const int snowTileSize = 64;
  static const int snowAtlasCols = 8;

  static ui.FragmentProgram? _frostProgram;
  static bool _shaderFailed = false;
  static ui.Image? _frostDataImage;
  static ui.Image? _snowAtlasImage;
  static Future<void>? _loadingFuture;

  static ui.FragmentProgram? get frostProgram => _frostProgram;
  static ui.Image? get frostDataImage => _frostDataImage;
  static ui.Image? get snowAtlasImage => _snowAtlasImage;

  static bool get isShaderReady => _frostProgram != null && _frostDataImage != null;
  static bool get isSnowAtlasReady => _snowAtlasImage != null;

  /// Preloads the frost GLSL program and bakes both procedural offscreen textures once.
  static Future<void> ensureLoaded({bool enableShader = true}) {
    if ((_frostDataImage != null && _snowAtlasImage != null) &&
        (!enableShader || _frostProgram != null || _shaderFailed)) {
      return Future<void>.value();
    }
    _loadingFuture ??= _loadAll(enableShader: enableShader).whenComplete(() {
      _loadingFuture = null;
    });
    return _loadingFuture!;
  }

  static Future<void> _loadAll({required bool enableShader}) async {
    final tasks = <Future<void>>[];
    if (enableShader && _frostProgram == null && !_shaderFailed) {
      tasks.add(
        ui.FragmentProgram.fromAsset(frostShaderAsset).then((prog) {
          _frostProgram = prog;
        }).catchError((_) {
          _shaderFailed = true;
        }),
      );
    }
    if (_frostDataImage == null) {
      tasks.add(_bakeFrostDataImage().then((img) => _frostDataImage = img));
    }
    if (_snowAtlasImage == null) {
      tasks.add(_bakeSnowAtlasImage().then((img) => _snowAtlasImage = img));
    }
    await Future.wait(tasks);
  }

  /// Generates a 256x256 opaque RGB data texture representing corner ice frost ferns:
  /// - R channel: crystal density + thin corner ice glaze
  /// - G channel: root-to-tip growth order (0 at corner -> 1 at outer tips)
  /// - B channel: sharp crystalline facet specular intensity
  static Future<ui.Image> _bakeFrostDataImage() async {
    const size = frostTexSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()));

    // Base black background (R=0, G=1.0 growth order=far, B=0)
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      Paint()..color = const Color.fromARGB(255, 0, 255, 0),
    );

    // Soft frosted corner ice glaze encoded into R/G channels (no harsh wireframe grid)
    final cornerShader = ui.Gradient.radial(
      Offset.zero,
      size * 0.82,
      const [
        Color.fromARGB(255, 196, 12, 145),
        Color.fromARGB(255, 112, 82, 92),
        Color.fromARGB(255, 24, 165, 36),
        Color.fromARGB(255, 0, 235, 0),
      ],
      const [0.0, 0.34, 0.68, 1.0],
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      Paint()..shader = cornerShader,
    );

    // Paint delicate, organic curved frost feathers hugging corner & edges
    final branches = generateCornerFrostBranches(size.toDouble(), seed: 20261219);
    final haloPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (final b in branches) {
      final orderByte = (b.order * 240.0).round().clamp(6, 248);
      final densityByte = (b.density * 235.0).round().clamp(24, 240);
      final facetByte = (b.facet * 255.0).round().clamp(30, 255);
      // Soft icy glow feather bed around each crystal spine
      haloPaint
        ..strokeWidth = b.width * 2.8
        ..color = Color.fromARGB(105, densityByte, orderByte, (facetByte * 0.6).round());
      canvas.drawLine(b.start, b.end, haloPaint);

      paint
        ..strokeWidth = b.width
        ..color = Color.fromARGB(220, densityByte, orderByte, facetByte);
      canvas.drawLine(b.start, b.end, paint);
    }

    // Soft crystalline frost clusters near the corner & bezel rim
    final rng = math.Random(901225);
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 85; i++) {
      final t = rng.nextDouble();
      final angle = rng.nextDouble() * math.pi * 0.5;
      final dist = (0.06 + math.pow(t, 1.35) * 0.66) * size;
      final cx = math.cos(angle) * dist;
      final cy = math.sin(angle) * dist;
      final orderByte = ((dist / (size * 0.85)) * 235.0).round().clamp(12, 245);
      final r = 1.6 + rng.nextDouble() * 4.2;
      dotPaint.shader = ui.Gradient.radial(
        Offset(cx, cy),
        r,
        [
          Color.fromARGB(185, 225, orderByte, 240),
          Color.fromARGB(0, 120, orderByte, 120),
        ],
      );
      canvas.drawCircle(Offset(cx, cy), r, dotPaint);
    }
    dotPaint.shader = null;

    final picture = recorder.endRecording();
    final image = await picture.toImage(size, size);
    picture.dispose();
    return image;
  }

  /// Generates a 512x64 atmospheric snow atlas with natural 85% soft snow puffs + 15% soft crystals:
  /// - tiles 0..3: natural matte/organic soft-feathered snow puffs & clumps (far/mid snowfall)
  /// - tiles 4..5: dreamy out-of-focus foreground bokeh snow puffs
  /// - tiles 6..7: ultra-delicate soft-lit 6-fold snow crystals (refined, never harsh stickers)
  static Future<ui.Image> _bakeSnowAtlasImage() async {
    const tile = snowTileSize;
    const width = tile * snowAtlasCols;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width.toDouble(), tile.toDouble()));
    final paint = Paint()..isAntiAlias = true;

    void drawSoftPuff(Offset offset, double radius, double coreAlpha, double midStop) {
      paint
        ..style = PaintingStyle.fill
        ..shader = ui.Gradient.radial(
          offset,
          radius,
          [
            Colors.white.withValues(alpha: coreAlpha),
            Colors.white.withValues(alpha: coreAlpha * 0.62),
            Colors.white.withValues(alpha: coreAlpha * 0.16),
            Colors.white.withValues(alpha: 0.0),
          ],
          [0.0, midStop, midStop + 0.30, 1.0],
        );
      canvas.drawCircle(offset, radius, paint);
      paint.shader = null;
    }

    for (int idx = 0; idx < snowAtlasCols; idx++) {
      final center = Offset(idx * tile + tile * 0.5, tile * 0.5);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      switch (idx) {
        case 0:
          // Crisp-soft matte snowflake puff
          drawSoftPuff(Offset.zero, tile * 0.34, 0.96, 0.34);
          break;
        case 1:
          // Organic clumped snow puff (3 subtly offset soft tufts)
          drawSoftPuff(const Offset(-3.2, -1.8), tile * 0.25, 0.88, 0.30);
          drawSoftPuff(const Offset(3.4, 1.4), tile * 0.23, 0.82, 0.28);
          drawSoftPuff(const Offset(0.4, 2.2), tile * 0.22, 0.78, 0.26);
          break;
        case 2:
          // Fluffy asymmetrical mid-depth snow tuft
          drawSoftPuff(const Offset(-1.5, 0.0), tile * 0.31, 0.90, 0.28);
          drawSoftPuff(const Offset(3.2, -2.0), tile * 0.21, 0.68, 0.24);
          break;
        case 3:
          // Airy misty far-depth puff
          drawSoftPuff(Offset.zero, tile * 0.30, 0.82, 0.22);
          break;
        case 4:
          // Soft out-of-focus foreground bokeh flake
          drawSoftPuff(Offset.zero, tile * 0.44, 0.72, 0.26);
          drawSoftPuff(const Offset(-2.0, -2.0), tile * 0.26, 0.38, 0.22);
          break;
        case 5:
          // Large dreamy near-camera hazy bokeh puff
          drawSoftPuff(Offset.zero, tile * 0.47, 0.58, 0.20);
          break;
        case 6:
        case 7:
          // Ultra-delicate soft-lit 6-fold crystal (reduced stroke hardness + airy glow)
          drawSoftPuff(Offset.zero, tile * 0.36, 0.32, 0.22);
          drawOrnateSnowCrystal(
            canvas,
            paint,
            radius: tile * 0.37,
            variant: idx - 6,
            color: Colors.white,
            alpha: 0.88,
          );
          break;
      }
      canvas.restore();
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, tile);
    picture.dispose();
    return image;
  }

  /// Generates deterministic 60-degree dendritic ice branches radiating from (0, 0)
  /// inside a square of [extent] x [extent]. Reused by both texture baker and Canvas fallback.
  static List<FrostBranchSegment> generateCornerFrostBranches(
    double extent, {
    int seed = 20261219,
  }) {
    final rng = math.Random(seed);
    final out = <FrostBranchSegment>[];

    // Delicate, organically curved frost plumes hugging the bezel corner (never a dense cobweb)
    final stems = <({Offset start, double angle, double curve, double len, double width, double baseOrder})>[
      (start: Offset.zero, angle: 0.16, curve: 0.08, len: extent * 0.74, width: extent * 0.011, baseOrder: 0.05),
      (start: Offset.zero, angle: 0.56, curve: -0.09, len: extent * 0.56, width: extent * 0.010, baseOrder: 0.08),
      (start: Offset.zero, angle: 0.98, curve: 0.09, len: extent * 0.54, width: extent * 0.010, baseOrder: 0.08),
      (start: Offset.zero, angle: 1.38, curve: -0.08, len: extent * 0.72, width: extent * 0.011, baseOrder: 0.05),
      (start: Offset(extent * 0.40, 0), angle: 0.24, curve: 0.07, len: extent * 0.36, width: extent * 0.009, baseOrder: 0.22),
      (start: Offset(0, extent * 0.40), angle: 1.32, curve: -0.07, len: extent * 0.35, width: extent * 0.009, baseOrder: 0.23),
    ];

    void growPlume(
      Offset start,
      double angle,
      double curve,
      double len,
      double width,
      double orderStart,
      int depth,
    ) {
      if (len < extent * 0.03 || depth > 1) return;
      const steps = 5;
      var cur = start;
      var curAngle = angle;
      final segLen = len / steps;

      for (int s = 0; s < steps; s++) {
        final t0 = s / steps;
        final t1 = (s + 1) / steps;
        curAngle += curve + (rng.nextDouble() - 0.5) * 0.05;
        final next = Offset(
          cur.dx + math.cos(curAngle) * segLen,
          cur.dy + math.sin(curAngle) * segLen,
        );
        final segOrder = (orderStart + t1 * (depth == 0 ? 0.62 : 0.24)).clamp(0.03, 0.96);
        final segDensity = ((1.0 - t0 * 0.52) * (depth == 0 ? 0.88 : 0.66)).clamp(0.22, 0.90);
        final segFacet = (0.58 + (s.isEven ? 0.32 : 0.12)).clamp(0.35, 1.0);
        out.add(
          FrostBranchSegment(
            start: cur,
            end: next,
            width: math.max(extent * 0.004, width * (1.0 - t0 * 0.58)),
            order: segOrder,
            density: segDensity,
            facet: segFacet,
          ),
        );

        // Short delicate feathered frost needles flaring smoothly at ~45 deg (natural fern look)
        if (depth == 0 && s >= 1 && s <= 3) {
          final needleScale = 0.28 - t0 * 0.09;
          for (final sign in const [-1.0, 1.0]) {
            final childAngle = curAngle + sign * (0.72 + (rng.nextDouble() - 0.5) * 0.12);
            final childLen = len * needleScale * (0.82 + rng.nextDouble() * 0.30);
            growPlume(
              next,
              childAngle,
              sign * 0.05,
              childLen,
              width * 0.64,
              segOrder,
              depth + 1,
            );
          }
        }
        cur = next;
      }
    }

    for (final st in stems) {
      growPlume(st.start, st.angle, st.curve, st.len, st.width, st.baseOrder, 0);
    }
    return out;
  }

  /// Draws an ornate 6-fold dendritic snowflake with hexagonal core and 2-tier side needles.
  static void drawOrnateSnowCrystal(
    Canvas canvas,
    Paint paint, {
    required double radius,
    required int variant,
    required Color color,
    required double alpha,
  }) {
    if (alpha <= 0.02 || radius <= 0.6) return;

    // Subtle soft ice glow behind crystal
    paint
      ..style = PaintingStyle.fill
      ..shader = ui.Gradient.radial(
        Offset.zero,
        radius * 1.12,
        [
          color.withValues(alpha: alpha * 0.26),
          color.withValues(alpha: 0.0),
        ],
      );
    canvas.drawCircle(Offset.zero, radius * 1.12, paint);
    paint.shader = null;

    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: alpha);

    final mainStroke = math.max(1.0, radius * (variant.isEven ? 0.105 : 0.09));
    final sideStroke = math.max(0.8, mainStroke * 0.72);
    final innerFrac = variant % 3 == 0 ? 0.38 : 0.44;
    final outerFrac = variant % 2 == 0 ? 0.68 : 0.74;

    for (int arm = 0; arm < 6; arm++) {
      final a = arm * math.pi / 3.0;
      final ca = math.cos(a);
      final sa = math.sin(a);

      // Main branch
      paint.strokeWidth = mainStroke;
      canvas.drawLine(Offset.zero, Offset(ca * radius, sa * radius), paint);

      // Two symmetrical pairs of 60-degree side needles
      paint.strokeWidth = sideStroke;
      for (final pair in [
        (frac: innerFrac, len: radius * 0.34),
        (frac: outerFrac, len: radius * 0.22),
      ]) {
        final bx = ca * radius * pair.frac;
        final by = sa * radius * pair.frac;
        for (final sign in const [-1.0, 1.0]) {
          final saAngle = a + sign * math.pi / 3.0;
          canvas.drawLine(
            Offset(bx, by),
            Offset(bx + math.cos(saAngle) * pair.len, by + math.sin(saAngle) * pair.len),
            paint,
          );
        }
      }

      // Tip crystal diamond on alternate variants
      if (variant == 1 || variant == 4) {
        final tipX = ca * radius * 0.92;
        final tipY = sa * radius * 0.92;
        paint
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: alpha * 0.92);
        canvas.drawCircle(Offset(tipX, tipY), mainStroke * 0.9, paint);
        paint.style = PaintingStyle.stroke;
      }
    }

    // Crisp hexagonal ice plate core
    final coreR = radius * (variant == 2 ? 0.26 : 0.20);
    final hex = Path();
    for (int i = 0; i < 6; i++) {
      final a = i * math.pi / 3.0 + math.pi / 6.0;
      final p = Offset(math.cos(a) * coreR, math.sin(a) * coreR);
      if (i == 0) {
        hex.moveTo(p.dx, p.dy);
      } else {
        hex.lineTo(p.dx, p.dy);
      }
    }
    hex.close();
    paint
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha * 0.72);
    canvas.drawPath(hex, paint);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, mainStroke * 0.7)
      ..color = color.withValues(alpha: alpha);
    canvas.drawPath(hex, paint);
  }
}

class FrostBranchSegment {
  final Offset start;
  final Offset end;
  final double width;
  final double order;
  final double density;
  final double facet;

  const FrostBranchSegment({
    required this.start,
    required this.end,
    required this.width,
    required this.order,
    required this.density,
    required this.facet,
  });
}
