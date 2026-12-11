part of 'liquid_glass.dart';

const double _kAtlasStep = 32.0;
const double _kMaxAtlasSide = 1536.0;
const double _kPictureOverflow = 48.0;
const int _kMaxBlurDivisor = 8;
// Cap offscreen glass blur rasterization (`toImageSync`) to ~60Hz during rapid 120Hz
// scrolling/animations so the foreground UI & spring physics stay locked at 120fps.
const int _kMinCaptureIntervalUs = 15000;

/// Single-pass offscreen backdrop atlas host that powers all descendant [LiquidGlassPane]s
/// without `BackdropFilter`, eliminating Vulkan render-pass splits, texture reallocation churn,
/// and viewport-clipped blur artifacts.
class HaiLanGlassHost extends StatelessWidget {
  final bool enabled;
  final bool highQuality;
  final Color fallbackBackground;
  final Widget child;

  const HaiLanGlassHost({
    super.key,
    required this.enabled,
    required this.highQuality,
    required this.fallbackBackground,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return _GlassHostWidget(
      enabled: enabled,
      highQuality: highQuality,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      fallbackBackground: fallbackBackground,
      child: child,
    );
  }
}

class _GlassHostWidget extends SingleChildRenderObjectWidget {
  final bool enabled;
  final bool highQuality;
  final double devicePixelRatio;
  final Color fallbackBackground;

  const _GlassHostWidget({
    required this.enabled,
    required this.highQuality,
    required this.devicePixelRatio,
    required this.fallbackBackground,
    super.child,
  });

  @override
  _RenderGlassHost createRenderObject(BuildContext context) => _RenderGlassHost(
        enabled: enabled,
        highQuality: highQuality,
        devicePixelRatio: devicePixelRatio,
        fallbackBackground: fallbackBackground,
      );

  @override
  void updateRenderObject(BuildContext context, _RenderGlassHost renderObject) {
    renderObject
      ..enabled = enabled
      ..highQuality = highQuality
      ..devicePixelRatio = devicePixelRatio
      ..fallbackBackground = fallbackBackground;
  }
}

class _RenderGlassHost extends RenderProxyBox {
  _RenderGlassHost({
    required bool enabled,
    required bool highQuality,
    required double devicePixelRatio,
    required Color fallbackBackground,
  })  : _enabled = enabled,
        _highQuality = highQuality,
        _devicePixelRatio = devicePixelRatio,
        _fallbackBackground = fallbackBackground;

  final LayerHandle<_GlassHostLayer> _layerHandle = LayerHandle<_GlassHostLayer>();

  bool _enabled;
  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  bool _highQuality;
  set highQuality(bool value) {
    if (value == _highQuality) return;
    _highQuality = value;
    markNeedsPaint();
  }

  double _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  Color _fallbackBackground;
  set fallbackBackground(Color value) {
    if (value == _fallbackBackground) return;
    _fallbackBackground = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _enabled;

  void _releaseLayer() {
    final existing = _layerHandle.layer;
    if (existing != null) {
      existing.onRequestCatchUp = null;
      _layerHandle.layer = null;
      _GlassHostLayer._pass++;
    }
  }

  void _requestCatchUp() {
    if (attached) {
      markNeedsPaint();
    }
  }

  @override
  void dispose() {
    _releaseLayer();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_enabled || size.isEmpty) {
      _releaseLayer();
      super.paint(context, offset);
      return;
    }
    final layer = _layerHandle.layer ??= _GlassHostLayer();
    layer
      ..highQuality = _highQuality
      ..devicePixelRatio = _devicePixelRatio
      ..fallbackBackground = _fallbackBackground
      ..bounds = offset & size
      ..onRequestCatchUp = _requestCatchUp;
    context.pushLayer(layer, super.paint, offset);
  }
}

class _GlassSurfaceWidget extends SingleChildRenderObjectWidget {
  final LiquidGlassStyle style;
  final BorderRadius borderRadius;
  final List<BoxShadow> shadows;
  final ui.FragmentProgram? program;
  final bool highQuality;
  final Object? group;
  final double holdPadding;
  final Rect? holdRect;

  const _GlassSurfaceWidget({
    required this.style,
    required this.borderRadius,
    required this.shadows,
    required this.program,
    required this.highQuality,
    required this.group,
    required this.holdPadding,
    required this.holdRect,
    super.child,
  });

  @override
  _RenderGlassSurface createRenderObject(BuildContext context) => _RenderGlassSurface(
        style: style,
        borderRadius: borderRadius,
        shadows: shadows,
        program: program,
        highQuality: highQuality,
        group: group,
        holdPadding: holdPadding,
        holdRect: holdRect,
      );

  @override
  void updateRenderObject(BuildContext context, _RenderGlassSurface renderObject) {
    renderObject
      ..style = style
      ..borderRadius = borderRadius
      ..shadows = shadows
      ..program = program
      ..highQuality = highQuality
      ..group = group
      ..holdPadding = holdPadding
      ..holdRect = holdRect;
  }
}

class _RenderGlassSurface extends RenderProxyBox {
  _RenderGlassSurface({
    required LiquidGlassStyle style,
    required BorderRadius borderRadius,
    required List<BoxShadow> shadows,
    required ui.FragmentProgram? program,
    required bool highQuality,
    required Object? group,
    required double holdPadding,
    required Rect? holdRect,
  })  : _style = style,
        _borderRadius = borderRadius,
        _shadows = shadows,
        _program = program,
        _highQuality = highQuality,
        _group = group,
        _holdPadding = holdPadding,
        _holdRect = holdRect;

  final LayerHandle<_GlassPaneLayer> _paneHandle = LayerHandle<_GlassPaneLayer>();

  LiquidGlassStyle _style;
  set style(LiquidGlassStyle v) {
    if (v == _style) return;
    _style = v;
    markNeedsPaint();
  }

  BorderRadius _borderRadius;
  set borderRadius(BorderRadius v) {
    if (v == _borderRadius) return;
    _borderRadius = v;
    markNeedsPaint();
  }

  List<BoxShadow> _shadows;
  set shadows(List<BoxShadow> v) {
    if (listEquals(v, _shadows)) return;
    _shadows = v;
    markNeedsPaint();
  }

  ui.FragmentProgram? _program;
  set program(ui.FragmentProgram? v) {
    if (identical(v, _program)) return;
    _program = v;
    markNeedsPaint();
  }

  bool _highQuality;
  set highQuality(bool v) {
    if (v == _highQuality) return;
    _highQuality = v;
    markNeedsPaint();
  }

  Object? _group;
  set group(Object? v) {
    if (identical(v, _group)) return;
    _group = v;
    markNeedsPaint();
  }

  double _holdPadding;
  set holdPadding(double v) {
    if (v == _holdPadding) return;
    _holdPadding = v;
    markNeedsPaint();
  }

  Rect? _holdRect;
  set holdRect(Rect? v) {
    if (v == _holdRect) return;
    _holdRect = v;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void dispose() {
    _paneHandle.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      _paneHandle.layer = null;
      super.paint(context, offset);
      return;
    }

    final rect = offset & size;
    final clamped = _clampRadius(_borderRadius, size);
    final pane = _paneHandle.layer ??= _GlassPaneLayer();
    pane
      ..rect = rect
      ..corners = clamped
      ..style = _style
      ..program = _program
      ..highQuality = _highQuality
      ..group = _group
      ..holdPadding = _holdPadding
      ..holdRect = _holdRect?.shift(offset);

    context.addLayer(pane);

    // Paint outer superellipse shadow AFTER the glass layer (clipped strictly outside
    // via PathFillType.evenOdd) so the pane's backdrop capture stays 100% shadow-free.
    if (_shadows.isNotEmpty) {
      _paintOuterShadows(context.canvas, rect, clamped, _shadows);
    }

    super.paint(context, offset);
  }
}

class _HeldSlot {
  final Rect slot;
  final Size texels;
  final double scale;
  final double blurSigma;

  const _HeldSlot({
    required this.slot,
    required this.texels,
    required this.scale,
    required this.blurSigma,
  });
}

class _GlassPaneLayer extends Layer {
  Rect rect = Rect.zero;
  BorderRadius corners = BorderRadius.zero;
  LiquidGlassStyle style = const LiquidGlassStyle(tint: Colors.transparent);
  ui.FragmentProgram? program;
  bool highQuality = true;
  Object? group;
  double holdPadding = 0.0;
  Rect? holdRect;

  _HeldSlot? _held;
  int _capturedPass = -1;
  ui.Picture? _captured;
  ui.FragmentShader? _shader;
  Object? _capturedKey;
  List<double>? _lastAtlasVec;

  ui.Picture? _fallback;
  Object? _fallbackKey;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void dispose() {
    _dropCaptured();
    _fallback?.dispose();
    _fallback = null;
    super.dispose();
  }

  void _dropCaptured() {
    _captured?.dispose();
    _captured = null;
    _capturedKey = null;
    _lastAtlasVec = null;
    _shader?.dispose();
    _shader = null;
  }

  void _captureEmpty(int pass) {
    _capturedPass = pass;
    _dropCaptured();
  }

  void _publishCapture({
    required int pass,
    required ui.Image atlas,
    required List<double> atlasMap,
    required List<double> clampBounds,
    required BlendMode blendMode,
    required bool useShader,
  }) {
    _capturedPass = pass;
    final activeProgram = (useShader && highQuality) ? program : null;
    final vec = <double>[...atlasMap, ...clampBounds];
    final key = (
      atlas,
      rect,
      corners,
      style,
      blendMode,
      activeProgram,
    );

    if (_captured != null &&
        _capturedKey == key &&
        _lastAtlasVec != null &&
        listEquals(_lastAtlasVec, vec)) {
      return;
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final rse = corners.toRSuperellipse(rect);

    if (activeProgram != null) {
      final shader = _shader ??= activeProgram.fragmentShader();
      final cornerDp = [
        corners.topLeft.x,
        corners.topRight.x,
        corners.bottomRight.x,
        corners.bottomLeft.x,
      ].reduce(math.max);

      shader
        ..setImageSampler(0, atlas, filterQuality: FilterQuality.low)
        ..setFloat(0, atlas.width.toDouble())
        ..setFloat(1, atlas.height.toDouble())
        ..setFloat(2, rect.left)
        ..setFloat(3, rect.top)
        ..setFloat(4, rect.width)
        ..setFloat(5, rect.height)
        ..setFloat(6, atlasMap[0])
        ..setFloat(7, atlasMap[1])
        ..setFloat(8, atlasMap[2])
        ..setFloat(9, atlasMap[3])
        ..setFloat(10, clampBounds[0])
        ..setFloat(11, clampBounds[1])
        ..setFloat(12, clampBounds[2])
        ..setFloat(13, clampBounds[3])
        ..setFloat(14, cornerDp)
        ..setFloat(15, style.bevel)
        ..setFloat(16, style.refraction)
        ..setFloat(17, style.dispersion)
        ..setFloat(18, style.saturation)
        ..setFloat(19, style.brightness)
        ..setFloat(20, style.endShade)
        ..setFloat(21, 0.0)
        ..setFloat(22, style.tint.r)
        ..setFloat(23, style.tint.g)
        ..setFloat(24, style.tint.b)
        ..setFloat(25, style.tint.a);

      canvas.drawRSuperellipse(
        rse,
        Paint()
          ..shader = shader
          ..blendMode = blendMode,
      );
    } else {
      // Release any previously cached FragmentShader so it never pins a retired atlas image
      _shader?.dispose();
      _shader = null;
      // Standard / lightweight frost over captured downsampled atlas (zero BackdropFilter!)
      final leftPx = atlasMap[0].clamp(clampBounds[0], clampBounds[2]);
      final topPx = atlasMap[1].clamp(clampBounds[1], clampBounds[3]);
      final rightPx = (atlasMap[0] + rect.width * atlasMap[2])
          .clamp(clampBounds[0], clampBounds[2]);
      final bottomPx = (atlasMap[1] + rect.height * atlasMap[3])
          .clamp(clampBounds[1], clampBounds[3]);
      final src = Rect.fromLTRB(
        math.min(leftPx, rightPx),
        math.min(topPx, bottomPx),
        math.max(leftPx, rightPx),
        math.max(topPx, bottomPx),
      );
      canvas
        ..save()
        ..clipRSuperellipse(rse);
      if (!src.isEmpty) {
        canvas.drawImageRect(
          atlas,
          src,
          rect,
          Paint()
            ..blendMode = blendMode
            ..filterQuality = FilterQuality.low
            ..colorFilter = ColorFilter.matrix(
              _vibrancyMatrix(style.saturation, style.brightness),
            ),
        );
      }
      if (style.tint.a > 0.001) {
        canvas.drawRSuperellipse(rse, Paint()..color = style.tint);
      }
      canvas.restore();
    }

    _captured?.dispose();
    _captured = recorder.endRecording();
    _capturedKey = key;
    _lastAtlasVec = vec;
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (_capturedPass == _GlassHostLayer._pass) {
      final pic = _captured;
      if (pic != null) {
        builder.addPicture(Offset.zero, pic);
      }
      return;
    }
    // Outside HaiLanGlassHost (e.g. dialogs/sheets): draw clean frost fill fallback
    _dropCaptured();
    final key = (rect, corners, style.tint);
    if (_fallback == null || _fallbackKey != key) {
      _fallback?.dispose();
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      final fillAlpha = math.min(1.0, style.tint.a + 0.18);
      c.drawRSuperellipse(
        corners.toRSuperellipse(rect),
        Paint()..color = style.tint.withValues(alpha: fillAlpha),
      );
      _fallback = rec.endRecording();
      _fallbackKey = key;
    }
    builder.addPicture(Offset.zero, _fallback!);
  }
}

class _CapturedEntry {
  final _GlassPaneLayer pane;
  final Matrix4 toHost;
  final ContainerLayer root;
  final Matrix4 rootToHost;
  final Set<ContainerLayer> ancestors;

  late final Rect deviceRect = MatrixUtils.transformRect(toHost, pane.rect);
  Rect reachRect = Rect.zero;
  Rect slot = Rect.zero;
  Size texels = Size.zero;
  double texelsPerDp = 1.0;
  double blurSigma = 0.0;
  Rect place = Rect.zero;
  int level = 0;

  _CapturedEntry({
    required this.pane,
    required this.toHost,
    required this.root,
    required this.rootToHost,
    required this.ancestors,
  });
}

class _BandRecord {
  final Rect rect;
  final double sigma;
  final List<Object?> layoutKey;
  final List<Object?> key;

  const _BandRecord({
    required this.rect,
    required this.sigma,
    required this.layoutKey,
    required this.key,
  });
}

class _LevelAtlas {
  final ui.Image image;
  final List<_BandRecord> bands;
  final int capturedAtUs;

  const _LevelAtlas({
    required this.image,
    required this.bands,
    required this.capturedAtUs,
  });
}

class _GlassHostLayer extends ContainerLayer {
  static int _pass = 0;

  bool highQuality = true;
  double devicePixelRatio = 2.0;
  Color fallbackBackground = const Color(0xFFF2F3F7);
  Rect bounds = Rect.zero;
  VoidCallback? onRequestCatchUp;

  final List<_LevelAtlas> _atlases = [];
  Set<_GlassPaneLayer> _activePanes = {};
  bool _catchUpScheduled = false;
  bool _disposed = false;

  bool get _hasHostAbove {
    for (Layer? p = parent; p != null; p = p.parent) {
      if (p is _GlassHostLayer) return true;
    }
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    onRequestCatchUp = null;
    for (final pane in _activePanes) {
      pane._dropCaptured();
    }
    _activePanes = {};
    for (final atlas in _atlases) {
      atlas.image.dispose();
    }
    _atlases.clear();
    super.dispose();
  }

  void _scheduleCatchUp() {
    if (_catchUpScheduled || _disposed || onRequestCatchUp == null) return;
    _catchUpScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _catchUpScheduled = false;
      if (!_disposed) {
        onRequestCatchUp?.call();
      }
    });
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (!_hasHostAbove && !bounds.isEmpty) {
      _captureAll();
    }
    super.addToScene(builder);
  }

  void _captureAll() {
    _pass++;
    final found = <_CapturedEntry>[];
    _gather(this, Matrix4.identity(), this, Matrix4.identity(), [], found);

    final currentPanes = {for (final e in found) e.pane};
    for (final stale in _activePanes.difference(currentPanes)) {
      stale._dropCaptured();
    }
    _activePanes = currentPanes;

    if (found.isEmpty) {
      for (final atlas in _atlases) {
        atlas.image.dispose();
      }
      _atlases.clear();
      return;
    }

    final placed = <_CapturedEntry>[];
    for (final entry in found) {
      if (_computePlacement(entry)) {
        placed.add(entry);
      } else {
        entry.pane._captureEmpty(_pass);
      }
    }

    // Partition overlapping panes of distinct groups into compositing levels
    int levelCount = 0;
    for (int i = 0; i < placed.length; i++) {
      final entry = placed[i];
      final grp = entry.pane.group;
      for (int j = 0; j < i; j++) {
        final before = placed[j];
        final sameRootOrAbove =
            identical(entry.root, this) || before.ancestors.contains(entry.root);
        final distinctGroup = grp == null || !identical(before.pane.group, grp);
        if (sameRootOrAbove &&
            distinctGroup &&
            before.deviceRect.overlaps(entry.reachRect)) {
          entry.level = math.max(entry.level, before.level + 1);
        }
      }
      levelCount = math.max(levelCount, entry.level + 1);
    }

    final canCarryBands = ui.ImageFilter.isShaderFilterSupported;
    final retiredImages = <ui.Image>[];

    for (int level = 0; level < levelCount; level++) {
      final members = [for (final e in placed) if (e.level == level) e];
      final previous = level < _atlases.length ? _atlases[level] : null;
      final nextAtlas = _captureLevel(
        members: members,
        previous: previous,
        canCarryBands: canCarryBands,
      );

      if (nextAtlas == null) {
        for (final entry in members) {
          entry.pane._captureEmpty(_pass);
        }
        continue;
      }

      // Publish the new atlas to every member pane on this level
      for (final entry in members) {
        final m = entry.toHost.storage;
        final sx = m[0];
        final sy = m[5];
        final tx = m[12];
        final ty = m[13];
        final s = entry.texelsPerDp;
        final place = entry.place;
        final rect = entry.pane.rect;

        final originX = place.left + (sx * rect.left + tx - entry.slot.left) * s;
        final originY = place.top + (sy * rect.top + ty - entry.slot.top) * s;

        entry.pane._publishCapture(
          pass: _pass,
          atlas: nextAtlas.image,
          atlasMap: [originX, originY, sx * s, sy * s],
          clampBounds: [
            place.left + 0.5,
            place.top + 0.5,
            math.max(place.left + 0.5, place.right - 0.5),
            math.max(place.top + 0.5, place.bottom - 0.5),
          ],
          blendMode: identical(entry.root, this) ? BlendMode.srcOver : BlendMode.src,
          useShader: highQuality,
        );
      }

      if (previous == null) {
        _atlases.add(nextAtlas);
      } else if (!identical(previous.image, nextAtlas.image)) {
        retiredImages.add(previous.image);
        _atlases[level] = nextAtlas;
      }
    }

    while (_atlases.length > levelCount) {
      retiredImages.add(_atlases.removeLast().image);
    }

    // Dispose retired atlas images ONLY after all levels have published their new pictures
    for (final img in retiredImages) {
      img.dispose();
    }
  }

  void _gather(
    ContainerLayer layer,
    Matrix4 toHost,
    ContainerLayer root,
    Matrix4 rootToHost,
    List<ContainerLayer> chain,
    List<_CapturedEntry> out,
  ) {
    chain.add(layer);
    for (Layer? child = layer.firstChild; child != null; child = child.nextSibling) {
      if (child is _GlassPaneLayer) {
        out.add(
          _CapturedEntry(
            pane: child,
            toHost: toHost,
            root: root,
            rootToHost: rootToHost,
            ancestors: chain.toSet(),
          ),
        );
      } else if (child is ContainerLayer) {
        if (child is OpacityLayer && child.alpha == 0) continue;
        final offscreen = _isOffscreenBoundary(child);
        final nextToHost = _composeLayerTransform(child, toHost);
        _gather(
          child,
          nextToHost,
          offscreen ? child : root,
          offscreen ? toHost : rootToHost,
          chain,
          out,
        );
      }
    }
    chain.removeLast();
  }

  bool _computePlacement(_CapturedEntry entry) {
    final pane = entry.pane;
    final style = pane.style;
    final m = entry.toHost.storage;
    final stretch = math.max(m[0].abs(), m[5].abs());
    final device = entry.deviceRect;

    if (stretch <= 1e-4 || device.isEmpty || !device.overlaps(bounds)) {
      pane._held = null;
      return false;
    }

    final Rect sweep;
    if (pane.holdRect != null) {
      sweep = device.expandToInclude(MatrixUtils.transformRect(entry.toHost, pane.holdRect!));
    } else if (pane.holdPadding > 0) {
      sweep = device.inflate(pane.holdPadding * stretch);
    } else {
      sweep = device;
    }

    final bend = math.max(0.0, -style.refraction) + style.dispersion;
    final pad = (2.8 * style.blur + bend + 3.0) * stretch;
    entry.reachRect = sweep.inflate((2.2 * style.blur + bend) * stretch);

    final needed = device.inflate(pad).intersect(bounds);
    final covered = sweep.inflate(pad).intersect(bounds);
    if (needed.isEmpty || covered.isEmpty) {
      pane._held = null;
      return false;
    }

    final longestPx = math.max(covered.width, covered.height) * devicePixelRatio;
    final int blurDivisor = style.blur <= 0.5
        ? 1
        : (style.blur * stretch * devicePixelRatio / 2.0).floor().clamp(1, _kMaxBlurDivisor);
    final int sizeDivisor = math.max(1, (longestPx / _kMaxAtlasSide).ceil());
    final int divisor = math.max(blurDivisor, sizeDivisor);

    final double scale = devicePixelRatio / divisor;
    final double rawFrost = style.blur * stretch * scale;
    final double softness = divisor > 1 ? 0.45 : 0.0;
    final double sigma = rawFrost > softness
        ? ((math.sqrt(math.max(0.0, rawFrost * rawFrost - softness * softness)) * 4.0)
                .roundToDouble() /
            4.0)
        : 0.0;

    final bool wantsHold = pane.holdRect != null || pane.holdPadding > 0;
    final prevHeld = pane._held;
    final _HeldSlot chosen;
    if (wantsHold &&
        prevHeld != null &&
        (prevHeld.scale - scale).abs() < 1e-3 &&
        (prevHeld.blurSigma - sigma).abs() <= 0.5 &&
        _rectEncloses(prevHeld.slot, needed)) {
      chosen = prevHeld;
    } else {
      final left = (covered.left * scale).floorToDouble();
      final top = (covered.top * scale).floorToDouble();
      final right = math.max(left + 2.0, (covered.right * scale).ceilToDouble());
      final bottom = math.max(top + 2.0, (covered.bottom * scale).ceilToDouble());
      chosen = _HeldSlot(
        slot: Rect.fromLTRB(left / scale, top / scale, right / scale, bottom / scale),
        texels: Size(right - left, bottom - top),
        scale: scale,
        blurSigma: sigma,
      );
    }

    pane._held = wantsHold ? chosen : null;
    entry
      ..slot = chosen.slot
      ..texels = chosen.texels
      ..texelsPerDp = chosen.scale
      ..blurSigma = chosen.blurSigma;
    return true;
  }

  _LevelAtlas? _captureLevel({
    required List<_CapturedEntry> members,
    required _LevelAtlas? previous,
    required bool canCarryBands,
  }) {
    if (members.isEmpty) return null;

    // Group slots sharing the same quantized blur sigma into shared bands
    final grouped = <Object, List<_CapturedEntry>>{};
    for (final entry in members) {
      final bucketKey = entry.blurSigma == 0.0 ? entry : entry.blurSigma;
      (grouped[bucketKey] ??= []).add(entry);
    }

    double stepUp(double extent) =>
        math.max(_kAtlasStep, (extent / _kAtlasStep).ceilToDouble() * _kAtlasStep);

    final bands = <_BandRecord>[];
    final bandMembers = <List<_CapturedEntry>>[];
    double yCursor = 0.0;

    for (final list in grouped.values) {
      final sigma = list.first.blurSigma;
      // Blur-safe gutter (> 3 * sigma) prevents Gaussian cross-bleed between stacked slots
      final gutter = sigma > 0.1 ? (sigma * 3.0).ceilToDouble() + 2.0 : 2.0;
      double localY = 0.0;
      double maxW = 0.0;
      for (final entry in list) {
        entry.place = Rect.fromLTWH(0, yCursor + localY, entry.texels.width, entry.texels.height);
        localY += entry.texels.height + gutter;
        maxW = math.max(maxW, entry.texels.width);
      }
      final bandRect = Rect.fromLTWH(0, yCursor, stepUp(maxW), stepUp(localY));
      final layoutKey = <Object?>[sigma, bandRect.size];
      final key = <Object?>[sigma, bandRect.size, fallbackBackground];

      for (final entry in list) {
        final localPlace = entry.place.shift(-bandRect.topLeft);
        layoutKey
          ..add(localPlace)
          ..add(entry.slot)
          ..add(entry.texelsPerDp);
        key
          ..add(localPlace)
          ..add(entry.slot)
          ..addAll(entry.rootToHost.storage);
        _LayerReplayer(canvas: null, keySink: key, entry: entry).replay();
      }
      bands.add(_BandRecord(
        rect: bandRect,
        sigma: sigma,
        layoutKey: layoutKey,
        key: key,
      ));
      bandMembers.add(list);
      yCursor = bandRect.bottom;
    }

    final int atlasW = bands
        .fold<double>(_kAtlasStep, (w, b) => math.max(w, b.rect.width))
        .round()
        .clamp(1, 4096);
    final int atlasH = math.max(_kAtlasStep, yCursor).round().clamp(1, 4096);

    // Zero-cost fast path: reuse entire cached atlas when nothing behind any glass pane changed!
    final bool sameGeometry = previous != null &&
        previous.image.width == atlasW &&
        previous.image.height == atlasH &&
        previous.bands.length == bands.length &&
        (() {
          for (int i = 0; i < bands.length; i++) {
            if (bands[i].rect != previous.bands[i].rect ||
                !listEquals(bands[i].layoutKey, previous.bands[i].layoutKey)) {
              return false;
            }
          }
          return true;
        })();

    if (sameGeometry) {
      bool allSame = true;
      for (int i = 0; i < bands.length; i++) {
        if (!listEquals(bands[i].key, previous.bands[i].key)) {
          allSame = false;
          break;
        }
      }
      if (allSame) {
        return previous;
      }

      // 120Hz frame-pacing guard: reuse this level's blurred atlas only during active
      // frame compositing when the exact same glass layout was captured < 15ms ago,
      // and schedule a single catch-up frame on settle.
      final scheduler = SchedulerBinding.instance;
      if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
        final nowUs = scheduler.currentFrameTimeStamp.inMicroseconds;
        if (previous.capturedAtUs >= 0 &&
            nowUs > previous.capturedAtUs &&
            (nowUs - previous.capturedAtUs) < _kMinCaptureIntervalUs) {
          _scheduleCatchUp();
          return previous;
        }
      }
    }

    final atlasRecorder = ui.PictureRecorder();
    final atlasCanvas = Canvas(atlasRecorder);
    final prevBands = previous?.bands ?? const <_BandRecord>[];

    for (int i = 0; i < bands.length; i++) {
      final band = bands[i];
      _BandRecord? reusable;
      if (canCarryBands && previous != null) {
        for (final old in prevBands) {
          if (listEquals(old.key, band.key)) {
            reusable = old;
            break;
          }
        }
      }

      if (reusable != null && previous != null) {
        atlasCanvas.drawImageRect(
          previous.image,
          reusable.rect,
          band.rect,
          Paint()
            ..filterQuality = FilterQuality.none
            ..blendMode = BlendMode.src,
        );
        continue;
      }

      final bandRecorder = ui.PictureRecorder();
      final bandCanvas = Canvas(bandRecorder);
      // Fill with opaque page color so edges/gaps never blur with transparent black
      bandCanvas.drawRect(
        Offset.zero & band.rect.size,
        Paint()
          ..color = fallbackBackground
          ..blendMode = BlendMode.src,
      );

      for (final entry in bandMembers[i]) {
        final localPlace = entry.place.shift(-band.rect.topLeft);
        bandCanvas
          ..save()
          ..clipRect(localPlace)
          ..translate(localPlace.left, localPlace.top)
          ..scale(entry.texelsPerDp)
          ..translate(-entry.slot.left, -entry.slot.top)
          ..transform(entry.rootToHost.storage);
        _LayerReplayer(canvas: bandCanvas, keySink: null, entry: entry).replay();
        bandCanvas.restore();
      }

      final bandPicture = bandRecorder.endRecording();
      atlasCanvas
        ..save()
        ..clipRect(band.rect);
      if (band.sigma > 0.1) {
        atlasCanvas.saveLayer(
          band.rect,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: band.sigma,
              sigmaY: band.sigma,
              tileMode: TileMode.clamp,
            ),
        );
      }
      atlasCanvas
        ..save()
        ..translate(band.rect.left, band.rect.top)
        ..drawPicture(bandPicture)
        ..restore();
      if (band.sigma > 0.1) {
        atlasCanvas.restore();
      }
      atlasCanvas.restore();
      bandPicture.dispose();
    }

    final atlasPicture = atlasRecorder.endRecording();
    final image = atlasPicture.toImageSync(atlasW, atlasH);
    atlasPicture.dispose();
    final scheduler = SchedulerBinding.instance;
    return _LevelAtlas(
      image: image,
      bands: bands,
      capturedAtUs: scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks
          ? scheduler.currentFrameTimeStamp.inMicroseconds
          : -1,
    );
  }
}

bool _rectEncloses(Rect outer, Rect inner) =>
    outer.left <= inner.left + 0.01 &&
    outer.top <= inner.top + 0.01 &&
    outer.right >= inner.right - 0.01 &&
    outer.bottom >= inner.bottom - 0.01;

Matrix4? _layerLocalTransform(ContainerLayer layer) {
  if (layer is TransformLayer) {
    final t = layer.transform;
    if (t == null) {
      return layer.offset == Offset.zero
          ? null
          : Matrix4.translationValues(layer.offset.dx, layer.offset.dy, 0);
    }
    return layer.offset == Offset.zero
        ? t
        : (Matrix4.translationValues(layer.offset.dx, layer.offset.dy, 0)..multiply(t));
  }
  if (layer is OffsetLayer) {
    return layer.offset == Offset.zero
        ? null
        : Matrix4.translationValues(layer.offset.dx, layer.offset.dy, 0);
  }
  if (layer is LeaderLayer) {
    return layer.offset == Offset.zero
        ? null
        : Matrix4.translationValues(layer.offset.dx, layer.offset.dy, 0);
  }
  if (layer is FollowerLayer && layer.firstChild != null) {
    final m = Matrix4.identity();
    layer.applyTransform(layer.firstChild!, m);
    return m;
  }
  return null;
}

Matrix4 _composeLayerTransform(ContainerLayer layer, Matrix4 parentToHost) {
  final local = _layerLocalTransform(layer);
  return local == null ? parentToHost : (parentToHost.clone()..multiply(local));
}

bool _isOffscreenBoundary(Layer layer) {
  if (layer is OpacityLayer) {
    return layer.alpha != null && layer.alpha! < 255;
  }
  if (layer is ClipRectLayer) return layer.clipBehavior == Clip.antiAliasWithSaveLayer;
  if (layer is ClipRRectLayer) return layer.clipBehavior == Clip.antiAliasWithSaveLayer;
  if (layer is ClipRSuperellipseLayer) {
    return layer.clipBehavior == Clip.antiAliasWithSaveLayer;
  }
  if (layer is ClipPathLayer) return layer.clipBehavior == Clip.antiAliasWithSaveLayer;
  return layer is ColorFilterLayer ||
      layer is ImageFilterLayer ||
      layer is ShaderMaskLayer ||
      layer is BackdropFilterLayer;
}

/// Clean-room layer-tree replayer that draws (or hashes) only the layers painted before
/// [entry.pane] whose transformed bounds intersect [entry.slot].
class _LayerReplayer {
  final Canvas? canvas;
  final List<Object?>? keySink;
  final _CapturedEntry entry;
  final List<Matrix4> _matrixStack;
  final List<(ContainerLayer, Matrix4?, bool)> _entered = [];
  final List<int> _appliedSaves = [];

  _LayerReplayer({
    required this.canvas,
    required this.keySink,
    required this.entry,
  }) : _matrixStack = [entry.rootToHost];

  void replay() {
    _walk(entry.root, isRoot: true);
  }

  bool _walk(ContainerLayer layer, {required bool isRoot}) {
    if (!isRoot && !entry.ancestors.contains(layer) && !_couldIntersect(layer)) {
      return false;
    }
    final local = _layerLocalTransform(layer);
    final prevM = _matrixStack.last;
    _matrixStack.add(local == null ? prevM : (prevM.clone()..multiply(local)));
    _entered.add((layer, local, isRoot));

    bool reachedTarget = false;
    for (Layer? child = layer.firstChild; child != null && !reachedTarget; child = child.nextSibling) {
      if (identical(child, entry.pane)) {
        reachedTarget = true;
      } else if (child is _GlassPaneLayer &&
          child._capturedPass == _GlassHostLayer._pass &&
          child._captured != null) {
        if (_boundsVisible(child.rect)) {
          _emitPicture(child._captured!);
        }
      } else if (child is PictureLayer) {
        final pic = child.picture;
        if (pic != null && _boundsVisible(child.canvasBounds.inflate(_kPictureOverflow))) {
          _emitPicture(pic);
        }
      } else if (child is ContainerLayer) {
        reachedTarget = _walk(child, isRoot: false);
      }
    }

    _popLayer();
    _matrixStack.removeLast();
    return reachedTarget;
  }

  bool _couldIntersect(ContainerLayer layer) {
    if (layer is OpacityLayer && layer.alpha == 0) return false;
    final clip = layer.describeClipBounds();
    return clip == null || _boundsVisible(clip);
  }

  bool _boundsVisible(Rect localBounds) =>
      MatrixUtils.transformRect(_matrixStack.last, localBounds).overlaps(entry.slot);

  void _emitPicture(ui.Picture picture) {
    while (_appliedSaves.length < _entered.length) {
      _appliedSaves.add(_applyEntered(_entered[_appliedSaves.length]));
    }
    final c = canvas;
    if (c != null) {
      final snap = _wholeTexelOffset();
      c
        ..save()
        ..translate(snap.dx, snap.dy)
        ..drawPicture(picture)
        ..restore();
    }
    keySink?.add(picture);
  }

  Offset _wholeTexelOffset() {
    final m = _matrixStack.last.storage;
    if (m[1] != 0 || m[4] != 0 || m[3] != 0 || m[7] != 0) return Offset.zero;
    final scale = entry.texelsPerDp;
    double snapAxis(double trans, double stretch) {
      if (stretch == 0) return 0;
      final px = trans * scale;
      return (px.roundToDouble() - px) / (scale * stretch);
    }

    return Offset(snapAxis(m[12], m[0]), snapAxis(m[13], m[5]));
  }

  int _applyEntered((ContainerLayer, Matrix4?, bool) frame) {
    final (layer, local, isRoot) = frame;
    final c = canvas;
    int saves = 0;

    if (local != null) {
      c
        ?..save()
        ..transform(local.storage);
      keySink?.addAll(local.storage);
      saves++;
    }

    if (!isRoot) {
      final effect = _layerEffect(layer);
      if (effect != null) {
        c?.saveLayer(null, effect.$1);
        keySink
          ?..add(layer.runtimeType)
          ..add(effect.$2);
        saves++;
      }
    }

    if (_applyClip(layer)) {
      saves++;
    }
    return saves;
  }

  (Paint, Object?)? _layerEffect(ContainerLayer layer) {
    if (layer is OpacityLayer && layer.alpha != null && layer.alpha! < 255) {
      return (Paint()..color = Color.fromARGB(layer.alpha!, 0, 0, 0), layer.alpha);
    }
    if (layer is ColorFilterLayer && layer.colorFilter != null) {
      return (Paint()..colorFilter = layer.colorFilter, layer.colorFilter);
    }
    if (layer is ImageFilterLayer && layer.imageFilter != null) {
      return (Paint()..imageFilter = layer.imageFilter, layer.imageFilter);
    }
    if (layer is ShaderMaskLayer && layer.shader != null) {
      return (Paint(), layer.shader);
    }
    return null;
  }

  bool _applyClip(ContainerLayer layer) {
    final c = canvas;
    if (layer is ClipRectLayer &&
        layer.clipRect != null &&
        layer.clipBehavior != Clip.none) {
      c
        ?..save()
        ..clipRect(layer.clipRect!, doAntiAlias: layer.clipBehavior != Clip.hardEdge);
      keySink?.add(layer.clipRect);
      return true;
    }
    if (layer is ClipRRectLayer &&
        layer.clipRRect != null &&
        layer.clipBehavior != Clip.none) {
      c
        ?..save()
        ..clipRRect(layer.clipRRect!, doAntiAlias: layer.clipBehavior != Clip.hardEdge);
      keySink?.add(layer.clipRRect);
      return true;
    }
    if (layer is ClipRSuperellipseLayer &&
        layer.clipRSuperellipse != null &&
        layer.clipBehavior != Clip.none) {
      c
        ?..save()
        ..clipRSuperellipse(
          layer.clipRSuperellipse!,
          doAntiAlias: layer.clipBehavior != Clip.hardEdge,
        );
      keySink?.add(layer.clipRSuperellipse);
      return true;
    }
    if (layer is ClipPathLayer &&
        layer.clipPath != null &&
        layer.clipBehavior != Clip.none) {
      c
        ?..save()
        ..clipPath(layer.clipPath!, doAntiAlias: layer.clipBehavior != Clip.hardEdge);
      keySink?.add(layer.clipPath);
      return true;
    }
    final bounds = layer.describeClipBounds();
    if (bounds != null) {
      c
        ?..save()
        ..clipRect(bounds);
      keySink?.add(bounds);
      return true;
    }
    return false;
  }

  void _popLayer() {
    final (layer, _, isRoot) = _entered.removeLast();
    if (_appliedSaves.length <= _entered.length) return;
    final saves = _appliedSaves.removeLast();
    final c = canvas;
    if (!isRoot &&
        layer is ShaderMaskLayer &&
        layer.shader != null &&
        layer.maskRect != null &&
        layer.blendMode != null) {
      c
        ?..translate(layer.maskRect!.left, layer.maskRect!.top)
        ..drawRect(
          Offset.zero & layer.maskRect!.size,
          Paint()
            ..shader = layer.shader
            ..blendMode = layer.blendMode!,
        );
      keySink
        ?..add(layer.maskRect)
        ..add(layer.blendMode);
    }
    if (c != null) {
      for (int i = 0; i < saves; i++) {
        c.restore();
      }
    }
    keySink?.add(saves);
  }
}

List<double> _vibrancyMatrix(double sat, double bright) {
  final inv = 1.0 - sat;
  final r = 0.2126 * inv;
  final g = 0.7152 * inv;
  final b = 0.0722 * inv;
  return <double>[
    (r + sat) * bright, g * bright, b * bright, 0, 0,
    r * bright, (g + sat) * bright, b * bright, 0, 0,
    r * bright, g * bright, (b + sat) * bright, 0, 0,
    0, 0, 0, 1, 0,
  ];
}
