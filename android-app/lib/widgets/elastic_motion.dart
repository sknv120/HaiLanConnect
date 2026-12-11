import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

import '../theme/flclash_theme.dart';

/// Continuous retargetable spring driver that preserves velocity across rapid
/// finger moves (unlike AnimationController.animateWith which restarts at t=0).
class SpringDriver extends ChangeNotifier implements ValueListenable<double> {
  SpringDriver(TickerProvider vsync, this._value, {this.rest = 1e-3}) {
    _ticker = vsync.createTicker(_tick);
  }

  final double rest;
  late final Ticker _ticker;

  double _value;
  double _target = 0;
  SpringSimulation? _simulation;
  double _now = 0;
  double _start = 0;

  @override
  double get value => _value;

  double get target => _simulation == null ? _value : _target;
  double get velocity => _simulation?.dx(_now - _start) ?? 0;
  bool get isAnimating => _simulation != null;

  void springTo(double target, SpringDescription spring, {double? initialVelocity}) {
    final v = initialVelocity ?? velocity;
    _target = target;
    _start = _now;
    _simulation = SpringSimulation(
      spring,
      _value,
      target,
      v,
      tolerance: Tolerance(distance: rest, velocity: rest * 10),
    );
    if (!_ticker.isActive) {
      _now = 0;
      _start = 0;
      _ticker.start();
    }
  }

  void snapTo(double value) {
    _simulation = null;
    if (_ticker.isActive) {
      _ticker.stop();
    }
    if (_value != value) {
      _value = value;
      _target = value;
      notifyListeners();
    }
  }

  void _tick(Duration elapsed) {
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final sim = _simulation;
    if (sim == null) {
      _ticker.stop();
      return;
    }
    final dt = math.max(0.0, _now - _start);
    if (sim.isDone(dt)) {
      _value = _target;
      _simulation = null;
      _ticker.stop();
    } else {
      _value = sim.x(dt);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

double rubberBand(double overshoot, double limit) {
  if (limit <= 0) return 0;
  final pull = 1.0 - 1.0 / (overshoot.abs() * 0.55 / limit + 1.0);
  return limit * pull * overshoot.sign;
}

/// FlClash-style elastic press wrapper:
/// - Spring swell on press (`stiffness: 311, ratio: 0.593`)
/// - Optional rubber-band pull on fixed chrome (`allowDragPull: true`)
/// - Auto-cancels cleanly past `kTouchSlop` inside scroll views so scrolling never sticks
class ElasticPress extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double maxGrowthDp;
  final double maxScaleBoost;
  final bool allowDragPull;
  final bool enabled;

  const ElasticPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.maxGrowthDp = 12.0,
    this.maxScaleBoost = 0.12,
    this.allowDragPull = false,
    this.enabled = true,
  });

  @override
  State<ElasticPress> createState() => _ElasticPressState();
}

class _ElasticPressState extends State<ElasticPress> with TickerProviderStateMixin {
  static final _pressSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 311,
    ratio: 0.593,
  );
  static final _trackSpring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 140),
  );

  late final SpringDriver _lift;
  late final SpringDriver _pullX;
  late final SpringDriver _pullY;

  int? _activePointer;
  Offset? _downPos;
  bool _holding = false;
  bool _pendingRelease = false;
  Size _measuredSize = const Size(48, 48);

  @override
  void initState() {
    super.initState();
    _lift = SpringDriver(this, 0)..addListener(_onLiftTick);
    _pullX = SpringDriver(this, 0);
    _pullY = SpringDriver(this, 0);
  }

  void _onLiftTick() {
    if (_pendingRelease && !_holding && _lift.value >= 0.88) {
      _pendingRelease = false;
      _lift.springTo(0, _pressSpring);
    }
  }

  void _pressDown(PointerDownEvent event) {
    if (!widget.enabled || _activePointer != null) return;
    final ro = context.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      _measuredSize = ro.size;
    }
    _activePointer = event.pointer;
    _holding = true;
    _pendingRelease = false;
    _downPos = event.localPosition;
    _lift.springTo(1, _pressSpring);
  }

  void _dragUpdate(PointerMoveEvent event) {
    if (!_holding || _downPos == null || event.pointer != _activePointer) return;
    final delta = event.localPosition - _downPos!;
    if (!widget.allowDragPull) {
      if (delta.distance > kTouchSlop) {
        _release(immediate: true);
      }
      return;
    }
    final limit = math.min(_measuredSize.shortestSide * 0.18, 8.0);
    _pullX.springTo(rubberBand(delta.dx * 0.25, limit), _trackSpring);
    _pullY.springTo(rubberBand(delta.dy * 0.25, limit), _trackSpring);
  }

  void _release({bool immediate = false, int? pointer}) {
    if (pointer != null && _activePointer != null && pointer != _activePointer) {
      return;
    }
    _activePointer = null;
    _holding = false;
    _downPos = null;
    _pullX.springTo(0, _pressSpring);
    _pullY.springTo(0, _pressSpring);
    if (immediate || _lift.value >= 0.82) {
      _pendingRelease = false;
      _lift.springTo(0, _pressSpring);
    } else {
      _pendingRelease = true;
    }
  }

  @override
  void dispose() {
    _lift.dispose();
    _pullX.dispose();
    _pullY.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _pressDown,
      onPointerMove: _dragUpdate,
      onPointerUp: (e) => _release(pointer: e.pointer),
      onPointerCancel: (e) => _release(immediate: true, pointer: e.pointer),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        onLongPress: widget.enabled ? widget.onLongPress : null,
        child: AnimatedBuilder(
          animation: Listenable.merge([_lift, _pullX, _pullY]),
          builder: (context, builtChild) {
            final longest = math.max(_measuredSize.longestSide, 44.0);
            final boost = math.min(widget.maxScaleBoost, widget.maxGrowthDp / longest);
            final scale = 1.0 + boost * _lift.value;
            final dx = _pullX.value;
            final dy = _pullY.value;

            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..translateByDouble(dx, dy, 0, 1)
                ..scaleByDouble(scale, scale, 1, 1),
              child: builtChild,
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Borderless superellipse press surface (FlClash `PressSurface` look):
/// soft translucent overlay fade instead of harsh Material circle splash.
class FlPressSurface extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double borderRadius;
  final Color? fillColor;
  final Color? overlayColor;
  final EdgeInsetsGeometry padding;

  const FlPressSurface({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = FlCorner.dashboardBlock,
    this.fillColor,
    this.overlayColor,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<FlPressSurface> createState() => _FlPressSurfaceState();
}

class _FlPressSurfaceState extends State<FlPressSurface> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = widget.overlayColor ?? scheme.onSurface;
    final baseFill = widget.fillColor ?? Colors.transparent;
    final currentFill = _pressed
        ? Color.alphaBlend(tint.withValues(alpha: 0.09), baseFill)
        : baseFill;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null && widget.onLongPress == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapUp: widget.onTap == null && widget.onLongPress == null
          ? null
          : (_) => setState(() => _pressed = false),
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: widget.padding,
        decoration: ShapeDecoration(
          color: currentFill,
          shape: FlShape.all(widget.borderRadius),
        ),
        child: widget.child,
      ),
    );
  }
}

/// FlClash M3-Expressive 6-sided scalloped cookie badge when active,
/// smoothly morphing to a calm neutral circle when idle.
class CookieBadge extends StatelessWidget {
  final bool active;
  final IconData icon;
  final double size;
  final Color? activeColor;
  final Color? idleColor;

  const CookieBadge({
    super.key,
    required this.active,
    required this.icon,
    this.size = 42,
    this.activeColor,
    this.idleColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onFill = activeColor ?? scheme.primary;
    final offFill = idleColor ?? FlSurfaceLevel.block.colorOf(scheme);
    final iconSize = size * 0.48;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => RotationTransition(
        turns: Tween<double>(begin: -0.05, end: 0.0).animate(anim),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.80, end: 1.0).animate(anim),
          child: FadeTransition(opacity: anim, child: child),
        ),
      ),
      child: active
          ? CustomPaint(
              key: const ValueKey('cookie_on'),
              painter: _Cookie6Painter(color: onFill),
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: Icon(icon, size: iconSize, color: scheme.onPrimary),
                ),
              ),
            )
          : Container(
              key: const ValueKey('cookie_off'),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: offFill,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Icon(icon, size: iconSize, color: scheme.onSurfaceVariant),
              ),
            ),
    );
  }
}

class _Cookie6Painter extends CustomPainter {
  final Color color;

  const _Cookie6Painter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final rBase = math.min(cx, cy) * 0.89;
    final rAmp = math.min(cx, cy) * 0.11;
    const lobes = 6;
    const steps = 96;

    final path = Path();
    for (int i = 0; i <= steps; i++) {
      final theta = (i / steps) * math.pi * 2;
      final r = rBase + rAmp * math.cos(lobes * theta);
      final x = cx + r * math.cos(theta);
      final y = cy + r * math.sin(theta);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(_Cookie6Painter oldDelegate) => oldDelegate.color != color;
}
