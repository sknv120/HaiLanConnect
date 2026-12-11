import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/flclash_theme.dart';

enum FlToastTone {
  info,
  success,
  warn,
  error;

  Duration get defaultDuration => switch (this) {
        FlToastTone.info || FlToastTone.success => const Duration(milliseconds: 2800),
        FlToastTone.warn => const Duration(milliseconds: 3600),
        FlToastTone.error => const Duration(milliseconds: 4400),
      };

  IconData get icon => switch (this) {
        FlToastTone.info => Icons.info_rounded,
        FlToastTone.success => Icons.check_circle_rounded,
        FlToastTone.warn => Icons.warning_amber_rounded,
        FlToastTone.error => Icons.error_rounded,
      };
}

/// Top-anchored OriginOS 7 / FlClash Atomic Pill Toast helper.
/// Always floats gracefully from the top safe area — NEVER overlaps or blocks
/// the bottom floating Liquid Glass Navigation Dock.
abstract final class FlToast {
  static void show(
    BuildContext context,
    String message, {
    FlToastTone tone = FlToastTone.info,
    Duration? duration,
  }) {
    final host = FlToastHost.maybeOf(context);
    if (host != null) {
      host.show(message, tone: tone, duration: duration);
      return;
    }
    // Safe fallback if ever invoked outside FlToastHost
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 108),
          content: Text(message),
        ),
      );
    }
  }

  static void info(BuildContext context, String message) =>
      show(context, message, tone: FlToastTone.info);

  static void success(BuildContext context, String message) =>
      show(context, message, tone: FlToastTone.success);

  static void warn(BuildContext context, String message) =>
      show(context, message, tone: FlToastTone.warn);

  static void error(BuildContext context, String message) =>
      show(context, message, tone: FlToastTone.error);
}

class _ToastEntry {
  final int id;
  final String text;
  final FlToastTone tone;
  final Duration duration;

  const _ToastEntry({
    required this.id,
    required this.text,
    required this.tone,
    required this.duration,
  });
}

/// Host overlay placed in `MaterialApp.builder` so atomic notifications drop
/// cleanly above both pages and modal bottom sheets without obstructing the bottom dock.
class FlToastHost extends StatefulWidget {
  final Widget child;

  const FlToastHost({super.key, required this.child});

  static FlToastHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<FlToastHostState>();

  @override
  State<FlToastHost> createState() => FlToastHostState();
}

class FlToastHostState extends State<FlToastHost> {
  final ValueNotifier<_ToastEntry?> _current = ValueNotifier<_ToastEntry?>(null);
  Timer? _hideTimer;
  int _nextId = 0;
  bool _dragging = false;

  void show(
    String text, {
    FlToastTone tone = FlToastTone.info,
    Duration? duration,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !mounted) return;
    final dur = duration ?? tone.defaultDuration;
    final existing = _current.value;
    if (existing != null && existing.text == trimmed && existing.tone == tone) {
      if (!_dragging) {
        _armTimer(existing.id, dur);
      }
      return;
    }
    final entry = _ToastEntry(
      id: ++_nextId,
      text: trimmed,
      tone: tone,
      duration: dur,
    );
    _current.value = entry;
    if (tone == FlToastTone.error) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
    if (!_dragging) {
      _armTimer(entry.id, dur);
    }
  }

  void dismiss() {
    _hideTimer?.cancel();
    _hideTimer = null;
    _dragging = false;
    if (_current.value != null) {
      _current.value = null;
    }
  }

  void _armTimer(int id, Duration dur) {
    _hideTimer?.cancel();
    _hideTimer = Timer(dur, () {
      if (!mounted) return;
      if (_current.value?.id == id && !_dragging) {
        _current.value = null;
      }
    });
  }

  void _onDragState(bool dragging) {
    _dragging = dragging;
    if (dragging) {
      _hideTimer?.cancel();
      _hideTimer = null;
    } else {
      final cur = _current.value;
      if (cur != null) {
        _armTimer(cur.id, const Duration(milliseconds: 1800));
      }
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _current.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<_ToastEntry?>(
            valueListenable: _current,
            builder: (context, entry, _) {
              return _AtomicToastLayer(
                entry: entry,
                onDismiss: dismiss,
                onDragState: _onDragState,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AtomicToastLayer extends StatefulWidget {
  final _ToastEntry? entry;
  final VoidCallback onDismiss;
  final ValueChanged<bool> onDragState;

  const _AtomicToastLayer({
    required this.entry,
    required this.onDismiss,
    required this.onDragState,
  });

  @override
  State<_AtomicToastLayer> createState() => _AtomicToastLayerState();
}

class _AtomicToastLayerState extends State<_AtomicToastLayer>
    with TickerProviderStateMixin {
  static const _dropSpring = SpringDescription(mass: 1.0, stiffness: 280.0, damping: 23.5);
  static const _snapBackSpring = SpringDescription(mass: 1.0, stiffness: 360.0, damping: 28.0);
  static const _exitDuration = Duration(milliseconds: 170);

  late final AnimationController _appear;
  late final AnimationController _dragY;
  _ToastEntry? _rendered;
  double _rawPull = 0.0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _appear = AnimationController.unbounded(vsync: this, value: 0.0);
    _dragY = AnimationController.unbounded(vsync: this, value: 0.0);
    if (widget.entry != null) {
      _rendered = widget.entry;
      _animateIn();
    }
  }

  @override
  void didUpdateWidget(_AtomicToastLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.entry;
    if (next != null && next.id != oldWidget.entry?.id) {
      _rendered = next;
      _rawPull = 0.0;
      _dragY.value = 0.0;
      _animateIn();
    } else if (next == null && oldWidget.entry != null) {
      _animateOut();
    }
  }

  void _animateIn() {
    _appear.stop();
    _appear
        .animateWith(SpringSimulation(_dropSpring, _appear.value.clamp(0.0, 0.35), 1.0, 2.2))
        .then((_) {
      if (mounted && widget.entry != null) {
        _appear.value = 1.0;
      }
    });
  }

  void _animateOut() {
    _appear.stop();
    _appear
        .animateTo(0.0, duration: _exitDuration, curve: Curves.easeInCubic)
        .then((_) {
      if (mounted && widget.entry == null) {
        setState(() {
          _rendered = null;
          _dragY.value = 0.0;
          _rawPull = 0.0;
        });
      }
    });
  }

  void _onDragStart(DragStartDetails _) {
    _dragging = true;
    _rawPull = _dragY.value;
    _dragY.stop();
    widget.onDragState(true);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    _rawPull += details.primaryDelta ?? 0.0;
    if (_rawPull <= 0.0) {
      _dragY.value = _rawPull;
    } else {
      // Soft OriginOS rubber-band pull downward
      const limit = 34.0;
      _dragY.value = limit * (1.0 - 1.0 / (0.55 * _rawPull / limit + 1.0));
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final vy = details.primaryVelocity ?? 0.0;
    if (vy < -520.0 || _dragY.value < -28.0) {
      widget.onDismiss();
      return;
    }
    widget.onDragState(false);
    _dragY.animateWith(SpringSimulation(_snapBackSpring, _dragY.value, 0.0, vy / 600.0));
  }

  @override
  void dispose() {
    _appear.dispose();
    _dragY.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entry = _rendered;
    if (entry == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final status = context.flStatus;
    final isDark = scheme.brightness == Brightness.dark;
    final safeTop = MediaQuery.viewPaddingOf(context).top;

    final (Color bg, Color fg, Color iconBg) = switch (entry.tone) {
      FlToastTone.info => (
          isDark ? const Color(0xEC222631) : const Color(0xF2FFFFFF),
          scheme.onSurface,
          scheme.primary.withValues(alpha: isDark ? 0.24 : 0.14),
        ),
      FlToastTone.success => (
          Color.alphaBlend(
            status.okContainer.withValues(alpha: isDark ? 0.92 : 0.96),
            FlSurfaceLevel.card.colorOf(scheme),
          ),
          status.onOkContainer,
          status.ok.withValues(alpha: isDark ? 0.24 : 0.16),
        ),
      FlToastTone.warn => (
          Color.alphaBlend(
            status.warnContainer.withValues(alpha: isDark ? 0.92 : 0.96),
            FlSurfaceLevel.card.colorOf(scheme),
          ),
          status.onWarnContainer,
          status.warn.withValues(alpha: isDark ? 0.24 : 0.16),
        ),
      FlToastTone.error => (
          Color.alphaBlend(
            scheme.errorContainer.withValues(alpha: isDark ? 0.94 : 0.97),
            FlSurfaceLevel.card.colorOf(scheme),
          ),
          scheme.onErrorContainer,
          scheme.error.withValues(alpha: isDark ? 0.24 : 0.16),
        ),
    };

    final Color iconColor = switch (entry.tone) {
      FlToastTone.info => scheme.primary,
      FlToastTone.success => status.ok,
      FlToastTone.warn => status.warn,
      FlToastTone.error => scheme.error,
    };

    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.13)
        : Colors.black.withValues(alpha: 0.06);

    return IgnorePointer(
      ignoring: widget.entry == null,
      child: AnimatedBuilder(
        animation: Listenable.merge([_appear, _dragY]),
        builder: (context, child) {
          final p = _appear.value;
          final clampedOpacity = p.clamp(0.0, 1.0);
          final translateY = -64.0 * (1.0 - p) + _dragY.value;
          final scaleX = (0.78 + 0.22 * p).clamp(0.70, 1.08);
          final scaleY = (0.86 + 0.14 * p).clamp(0.80, 1.06);

          return Padding(
            padding: EdgeInsets.fromLTRB(16, math.max(10.0, safeTop + 8.0), 16, 0),
            child: Align(
              alignment: Alignment.topCenter,
              child: Transform.translate(
                offset: Offset(0, translateY),
                child: Transform(
                  alignment: Alignment.topCenter,
                  transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0),
                  child: Opacity(opacity: clampedOpacity, child: child),
                ),
              ),
            ),
          );
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onDismiss,
          onVerticalDragStart: _onDragStart,
          onVerticalDragUpdate: _onDragUpdate,
          onVerticalDragEnd: _onDragEnd,
          onVerticalDragCancel: () {
            if (_dragging) {
              _dragging = false;
              widget.onDragState(false);
              _dragY.animateWith(SpringSimulation(_snapBackSpring, _dragY.value, 0.0, 0.0));
            }
          },
          child: RepaintBoundary(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400, minHeight: 46),
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
                  decoration: ShapeDecoration(
                    color: bg,
                    shape: FlShape.full.copyWith(
                      side: BorderSide(color: rimColor, width: 0.75),
                    ),
                    shadows: FlShadows.dock(context),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: iconBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(entry.tone.icon, size: 17, color: iconColor),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          entry.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: FlText.footnote(context, emphasized: true, color: fg),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
