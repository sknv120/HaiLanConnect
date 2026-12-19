import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/festive_service.dart';
import 'festive/festive_quality.dart';
import 'festive/festive_textures.dart';
import 'festive/other_holidays_scene.dart';
import 'festive/snow_height_field.dart';
import 'festive/winter_scene.dart';

export 'festive/festive_quality.dart';
export 'festive/snow_height_field.dart';
export 'festive/ui_frost_decoration.dart';

class FestiveBurstRequest {
  final Offset? normalizedOrigin;
  final int count;
  final bool boost;

  const FestiveBurstRequest({
    this.normalizedOrigin,
    this.count = 32,
    this.boost = true,
  });
}

class FestiveDockShakeRequest {
  final double normalizedX;
  final double strength;

  const FestiveDockShakeRequest(this.normalizedX, this.strength);
}

class FestivePointerSignal {
  final Offset position;
  final bool isMove;

  const FestivePointerSignal(this.position, this.isMove);
}

/// Coordinates interactive festive bursts, passive pointer melt/brush signals,
/// dock geometry, tab-switch snow shakes, and hero card snow accumulation
/// without triggering full widget tree rebuilds.
class FestiveEffectController extends ChangeNotifier {
  final List<FestiveBurstRequest> _pendingBursts = [];
  final List<FestiveDockShakeRequest> _pendingShakes = [];
  final List<FestivePointerSignal> _pendingPointers = [];

  /// Revision counter bumped whenever user resets/clears snow from Settings.
  final ValueNotifier<int> clearSnowRevision = ValueNotifier<int>(0);

  /// Live snow depth factor (0..1) broadcast to card & button UI frost layers (~2-4Hz).
  final ValueNotifier<double> cardSnowProgress = ValueNotifier<double>(0.22);

  /// Shared live physical snow heightfield for the floating bottom dock so
  /// [WinterFestiveScene] collides falling snowflakes and [FestiveDockFrostLayer]
  /// draws pixel-locked snow directly inside [FlNavigationDock]'s own Transform.
  final SnowHeightField dockSnow = SnowHeightField(sampleCount: 64, maxHeight: 15.0);

  /// Repaint tick dedicated to [FestiveDockFrostLayer] whenever dock snow or melt changes.
  final ValueNotifier<int> dockPaintTick = ValueNotifier<int>(0);

  double Function()? _dockFrostGrowthProvider;
  double Function()? _dockTimeSecProvider;
  List<FrostMeltSpot> Function()? _dockMeltSpotsProvider;

  double get dockFrostGrowth => _dockFrostGrowthProvider?.call() ?? 0.65;
  double get dockTimeSec => _dockTimeSecProvider?.call() ?? 0.0;
  List<FrostMeltSpot> get dockMeltSpots => _dockMeltSpotsProvider?.call() ?? const [];

  void bindWinterDockProviders({
    required double Function() frostGrowth,
    required double Function() timeSec,
    required List<FrostMeltSpot> Function() meltSpots,
  }) {
    _dockFrostGrowthProvider = frostGrowth;
    _dockTimeSecProvider = timeSec;
    _dockMeltSpotsProvider = meltSpots;
  }

  void unbindWinterDockProviders() {
    _dockFrostGrowthProvider = null;
    _dockTimeSecProvider = null;
    _dockMeltSpotsProvider = null;
  }

  void bumpDockPaintTick() {
    dockPaintTick.value++;
  }

  Rect? _dockRect;
  int _activeTabIndex = 0;
  int _tapCounter = 0;
  bool _pendingClear = false;
  DateTime _lastMoveSignal = DateTime.fromMillisecondsSinceEpoch(0);

  Rect? get dockRect => _dockRect;
  int get activeTabIndex => _activeTabIndex;

  int nextTapIndex() => _tapCounter++;

  void updateDockRect(Rect? rect) {
    if (_dockRect == rect) return;
    _dockRect = rect;
    notifyListeners();
  }

  void setActiveTab(int index) {
    if (_activeTabIndex == index) return;
    _activeTabIndex = index;
    notifyListeners();
  }

  void triggerBurst({Offset? normalizedOrigin, int count = 34, bool boost = true}) {
    _pendingBursts.add(
      FestiveBurstRequest(
        normalizedOrigin: normalizedOrigin,
        count: count,
        boost: boost,
      ),
    );
    notifyListeners();
  }

  void shakeDockSnow({required double normalizedX, double strength = 0.65}) {
    _pendingShakes.add(FestiveDockShakeRequest(normalizedX, strength));
    notifyListeners();
  }

  void clearAccumulatedSnow() {
    _pendingClear = true;
    cardSnowProgress.value = 0.04;
    clearSnowRevision.value++;
    notifyListeners();
  }

  void onPointerDown(PointerDownEvent event) {
    _pendingPointers.add(FestivePointerSignal(event.localPosition, false));
    notifyListeners();
  }

  void onPointerMove(PointerMoveEvent event) {
    final now = DateTime.now();
    if (now.difference(_lastMoveSignal).inMilliseconds < 22) return;
    _lastMoveSignal = now;
    _pendingPointers.add(FestivePointerSignal(event.localPosition, true));
    notifyListeners();
  }

  void onPointerUp(PointerUpEvent event) {}

  void onPointerCancel(PointerCancelEvent event) {}

  List<FestiveBurstRequest> takePendingBursts() {
    if (_pendingBursts.isEmpty) return const [];
    final copy = List<FestiveBurstRequest>.from(_pendingBursts);
    _pendingBursts.clear();
    return copy;
  }

  List<FestiveDockShakeRequest> takePendingShakes() {
    if (_pendingShakes.isEmpty) return const [];
    final copy = List<FestiveDockShakeRequest>.from(_pendingShakes);
    _pendingShakes.clear();
    return copy;
  }

  List<FestivePointerSignal> takePendingPointers() {
    if (_pendingPointers.isEmpty) return const [];
    final copy = List<FestivePointerSignal>.from(_pendingPointers);
    _pendingPointers.clear();
    return copy;
  }

  bool takeClearRequest() {
    final v = _pendingClear;
    _pendingClear = false;
    return v;
  }

  @override
  void dispose() {
    clearSnowRevision.dispose();
    cardSnowProgress.dispose();
    dockPaintTick.dispose();
    super.dispose();
  }
}

/// Non-interactive seasonal ambient + frost + physical snow overlay.
/// Uses a single [RepaintBoundary] and [CustomPainter] driven by a [Ticker]
/// so scrolling stays smooth without rebuilding widgets.
class FestiveOverlay extends StatefulWidget {
  final FestiveThemeInfo? holiday;
  final bool enabled;
  final bool accentGlowActive;
  final bool pureBlack;
  final FestiveIntensity intensity;
  final Rect? dockRect;
  final int activeTabIndex;
  final FestiveEffectController controller;
  final FestiveRenderOptions renderOptions;

  const FestiveOverlay({
    super.key,
    required this.holiday,
    required this.enabled,
    required this.accentGlowActive,
    required this.controller,
    this.pureBlack = false,
    this.intensity = FestiveIntensity.balanced,
    this.dockRect,
    this.activeTabIndex = 0,
    this.renderOptions = FestiveRenderOptions.standard,
  });

  @override
  State<FestiveOverlay> createState() => _FestiveOverlayState();
}

class _FestiveOverlayState extends State<FestiveOverlay>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);

  WinterFestiveScene? _winterScene;
  OtherHolidaysScene? _otherScene;

  Ticker? _ticker;
  Duration _lastElapsed = Duration.zero;
  Size _viewport = Size.zero;
  bool _tickerModeEnabled = true;
  bool _reduceMotion = false;
  double _cardAccumTimer = 0.0;

  bool get _isActive => widget.enabled && widget.holiday != null;
  bool get _isWinter => widget.holiday?.kind == FestiveKind.winterSnow;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerEvent);
    _initScene();
    _syncDeterministicProgress();
    _kickoffWinterAssets();
  }

  void _syncDeterministicProgress() {
    final fixed = widget.renderOptions.fixedElapsed;
    if (fixed != null && _isActive && _isWinter) {
      widget.controller.cardSnowProgress.value =
          (fixed.inSeconds / 90.0).clamp(0.30, 0.88);
    }
  }

  void _initScene() {
    final holiday = widget.holiday;
    if (holiday == null) {
      _winterScene?.dispose();
      _winterScene = null;
      _otherScene = null;
      return;
    }
    if (holiday.kind == FestiveKind.winterSnow) {
      _otherScene = null;
      _winterScene ??= WinterFestiveScene(
        sharedDockSnow: widget.controller.dockSnow,
        seed: widget.renderOptions.seed,
        intensity: widget.intensity,
      );
      _winterScene!
        ..setIntensity(widget.intensity)
        ..setActiveTab(widget.activeTabIndex)
        ..setDockRect(widget.controller.dockRect ?? widget.dockRect);
      widget.controller.bindWinterDockProviders(
        frostGrowth: () => _winterScene?.frostGrowth ?? 0.65,
        timeSec: () => _winterScene?.elapsedSec ?? 0.0,
        meltSpots: () => _winterScene?.meltSpots ?? const [],
      );
      widget.controller.bumpDockPaintTick();
    } else {
      widget.controller.unbindWinterDockProviders();
      _winterScene?.dispose();
      _winterScene = null;
      if (_otherScene == null) {
        _otherScene = OtherHolidaysScene(
          holiday: holiday,
          seed: widget.renderOptions.seed,
          intensity: widget.intensity,
        );
      } else {
        _otherScene!.updateConfig(holiday, widget.intensity);
      }
      _otherScene!.setActiveTab(widget.activeTabIndex);
    }
  }

  void _kickoffWinterAssets() {
    if (!_isActive || !_isWinter || !widget.renderOptions.enableShader) return;
    unawaited(
      FestiveWinterAssets.ensureLoaded(
        enableShader: widget.renderOptions.enableShader,
      ).then((_) {
        if (mounted) {
          _paintTick.value++;
          widget.controller.bumpDockPaintTick();
          final cur = widget.controller.cardSnowProgress.value;
          widget.controller.cardSnowProgress.value =
              cur < 0.99 ? cur + 0.001 : cur - 0.001;
        }
      }),
    );
  }

  @override
  void didUpdateWidget(covariant FestiveOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerEvent);
      widget.controller.addListener(_onControllerEvent);
    }
    if (oldWidget.holiday?.kind != widget.holiday?.kind ||
        oldWidget.intensity != widget.intensity) {
      _initScene();
      _kickoffWinterAssets();
    } else {
      _winterScene
        ?..setDockRect(widget.dockRect ?? widget.controller.dockRect)
        ..setActiveTab(widget.activeTabIndex);
      _otherScene?.setActiveTab(widget.activeTabIndex);
    }
    _syncTicker();
    _paintTick.value++;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeEnabled = TickerMode.valuesOf(context).enabled;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncTicker();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerEvent);
    widget.controller.unbindWinterDockProviders();
    _ticker?.dispose();
    _winterScene?.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _syncTicker() {
    final shouldTick = _isActive &&
        widget.renderOptions.animate &&
        !_reduceMotion &&
        _tickerModeEnabled;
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

  void _onControllerEvent() {
    if (!_isActive) {
      widget.controller.takePendingBursts();
      widget.controller.takePendingShakes();
      widget.controller.takePendingPointers();
      widget.controller.takeClearRequest();
      return;
    }

    final dockRect = widget.controller.dockRect ?? widget.dockRect;
    final tabIdx = widget.activeTabIndex;
    _winterScene
      ?..setDockRect(dockRect)
      ..setActiveTab(tabIdx);
    _otherScene?.setActiveTab(tabIdx);

    bool dockNeedsRepaint = false;
    if (widget.controller.takeClearRequest()) {
      _winterScene?.clearSnowAndFrost();
      dockNeedsRepaint = true;
    }

    for (final p in widget.controller.takePendingPointers()) {
      _winterScene?.handlePointer(p.position, isMove: p.isMove);
      _otherScene?.handlePointer(p.position, isMove: p.isMove);
      dockNeedsRepaint = true;
    }

    for (final s in widget.controller.takePendingShakes()) {
      _winterScene?.shakeDockSnow(s.normalizedX, strength: s.strength);
      dockNeedsRepaint = true;
    }

    for (final b in widget.controller.takePendingBursts()) {
      _winterScene?.triggerCelebrate(
        normalizedOrigin: b.normalizedOrigin,
        count: b.count,
        boost: b.boost,
      );
      _otherScene?.triggerCelebrate(
        normalizedOrigin: b.normalizedOrigin,
        count: b.count,
        boost: b.boost,
      );
    }

    if (dockNeedsRepaint) {
      widget.controller.bumpDockPaintTick();
    }
    _paintTick.value++;
  }

  void _onTick(Duration elapsed) {
    if (!_isActive) return;
    final dtRaw = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    final dt = dtRaw.clamp(0.001, 0.05);

    _winterScene?.tick(dt);
    _otherScene?.tick(dt);

    if (_winterScene != null) {
      if (_winterScene!.dockSnow.isDirty || _winterScene!.meltSpots.isNotEmpty) {
        _winterScene!.dockSnow.markClean();
        widget.controller.bumpDockPaintTick();
      }
      _cardAccumTimer += dt;
      if (_cardAccumTimer >= 0.25) {
        _cardAccumTimer = 0.0;
        widget.controller.bumpDockPaintTick();
        final cur = widget.controller.cardSnowProgress.value;
        final step = 0.0038 * widget.intensity.snowDepositScale;
        final next = (cur + step).clamp(0.0, 1.0);
        if ((next - cur).abs() > 0.001) {
          widget.controller.cardSnowProgress.value = next;
        }
      }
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

    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final nextSize = constraints.biggest;
            if (nextSize != _viewport && !nextSize.isEmpty) {
              _viewport = nextSize;
              final fixed = widget.renderOptions.fixedElapsed;
              if (fixed != null) {
                _winterScene?.applyDeterministicSnapshot(
                  fixed,
                  nextSize,
                  widget.controller.dockRect ?? widget.dockRect,
                );
                _otherScene?.applyDeterministicSnapshot(fixed, nextSize);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) widget.controller.bumpDockPaintTick();
                });
              } else {
                _winterScene?.setDockRect(widget.controller.dockRect ?? widget.dockRect);
                _winterScene?.ensureViewport(nextSize);
                _otherScene?.ensureViewport(nextSize);
              }
            }
            return CustomPaint(
              size: nextSize,
              painter: _FestiveMasterPainter(
                repaint: _paintTick,
                winterScene: _winterScene,
                otherScene: _otherScene,
                isDark: isDark,
                pureBlack: widget.pureBlack,
                accentGlowActive: widget.accentGlowActive,
                enableShader: widget.renderOptions.enableShader,
                safeTop: safeTop,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FestiveMasterPainter extends CustomPainter {
  final WinterFestiveScene? winterScene;
  final OtherHolidaysScene? otherScene;
  final bool isDark;
  final bool pureBlack;
  final bool accentGlowActive;
  final bool enableShader;
  final double safeTop;

  _FestiveMasterPainter({
    required super.repaint,
    required this.winterScene,
    required this.otherScene,
    required this.isDark,
    required this.pureBlack,
    required this.accentGlowActive,
    required this.enableShader,
    required this.safeTop,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (winterScene != null) {
      winterScene!.paint(
        canvas,
        size,
        isDark: isDark,
        pureBlack: pureBlack,
        accentGlowActive: accentGlowActive,
        enableShader: enableShader,
        safeTop: safeTop,
      );
      return;
    }
    otherScene?.paint(
      canvas,
      size,
      isDark: isDark,
      pureBlack: pureBlack,
      accentGlowActive: accentGlowActive,
      safeTop: safeTop,
    );
  }

  @override
  bool shouldRepaint(covariant _FestiveMasterPainter oldDelegate) =>
      oldDelegate.winterScene != winterScene ||
      oldDelegate.otherScene != otherScene ||
      oldDelegate.isDark != isDark ||
      oldDelegate.pureBlack != pureBlack ||
      oldDelegate.accentGlowActive != accentGlowActive ||
      oldDelegate.enableShader != enableShader ||
      oldDelegate.safeTop != safeTop;
}

/// Lightweight local snow cap hugging a Dashboard Hero Card's top superellipse edge.
/// Renders in card-local coordinates so it scrolls with zero frame lag and grows deeper over time.
class FestiveCardSnowCap extends StatefulWidget {
  final bool active;
  final bool pureBlack;
  final FestiveIntensity intensity;
  final double cornerRadius;
  final ValueListenable<double>? progressListenable;

  const FestiveCardSnowCap({
    super.key,
    required this.active,
    this.pureBlack = false,
    this.intensity = FestiveIntensity.balanced,
    this.cornerRadius = 34.0,
    this.progressListenable,
  });

  @override
  State<FestiveCardSnowCap> createState() => _FestiveCardSnowCapState();
}

class _FestiveCardSnowCapState extends State<FestiveCardSnowCap> {
  final SnowHeightField _field = SnowHeightField(sampleCount: 48, maxHeight: 9.5);
  double _lastProgress = -1.0;

  @override
  void initState() {
    super.initState();
    _syncField(widget.progressListenable?.value ?? 0.35);
    widget.progressListenable?.addListener(_onProgressChanged);
  }

  @override
  void didUpdateWidget(covariant FestiveCardSnowCap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progressListenable != widget.progressListenable) {
      oldWidget.progressListenable?.removeListener(_onProgressChanged);
      widget.progressListenable?.addListener(_onProgressChanged);
    }
    if (oldWidget.intensity != widget.intensity) {
      _lastProgress = -1.0;
      _syncField(widget.progressListenable?.value ?? 0.35);
    }
  }

  @override
  void dispose() {
    widget.progressListenable?.removeListener(_onProgressChanged);
    super.dispose();
  }

  void _onProgressChanged() {
    final p = widget.progressListenable?.value ?? 0.35;
    if ((p - _lastProgress).abs() < 0.015) return;
    _syncField(p);
    if (mounted) setState(() {});
  }

  void _syncField(double progress) {
    _lastProgress = progress;
    final cap = switch (widget.intensity) {
      FestiveIntensity.subtle => 7.2,
      FestiveIntensity.balanced => 11.2,
      FestiveIntensity.vivid => 14.8,
    };
    _field.maxHeight = cap;
    final depth = (2.2 + progress.clamp(0.0, 1.0) * (cap - 2.8))
        .clamp(1.2, cap * 0.88);
    _field.seedInitial(
      seed: 122577,
      baseDepth: depth,
      kind: SnowContourKind.superellipseCard,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _CardSnowPainter(
            field: _field,
            cornerRadius: widget.cornerRadius,
            isDark: isDark,
            pureBlack: widget.pureBlack,
          ),
        ),
      ),
    );
  }
}

class _CardSnowPainter extends CustomPainter {
  final SnowHeightField field;
  final double cornerRadius;
  final bool isDark;
  final bool pureBlack;

  _CardSnowPainter({
    required this.field,
    required this.cornerRadius,
    required this.isDark,
    required this.pureBlack,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    SnowCapRenderer.paintSnowCap(
      canvas,
      rect: Offset.zero & size,
      field: field,
      kind: SnowContourKind.superellipseCard,
      cornerRadius: cornerRadius,
      isDark: isDark,
      pureBlack: pureBlack,
      drawIcicles: false,
    );
  }

  @override
  bool shouldRepaint(covariant _CardSnowPainter oldDelegate) => true;
}
