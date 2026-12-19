import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';
import 'festive/ui_frost_decoration.dart';

/// FlClash v0.9.5 borderless 34dp superellipse Dashboard Card with
/// CSS-blur-compensated outer-clipped soft shadow and automatic SurfaceScope.
class FlDashboardCard extends StatelessWidget {
  final Widget child;
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final double? radius;
  final bool elevatedShadow;
  final Clip clipBehavior;

  const FlDashboardCard({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.trailing,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    this.onTap,
    this.backgroundColor,
    this.radius,
    this.elevatedShadow = true,
    this.clipBehavior = Clip.none,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = backgroundColor ?? FlSurfaceLevel.card.colorOf(scheme);
    final isDesktop = MediaQuery.sizeOf(context).width >= 720;
    final effectiveRadius =
        radius ?? (isDesktop ? FlCorner.dashboardCardDesktop : FlCorner.dashboardCard);
    final shape = FlShape.all(effectiveRadius);

    final hasHeader = title != null || icon != null || trailing != null;
    final innerContent = FlSurfaceScope(
      level: FlSurfaceLevel.card,
      child: Padding(
        padding: padding,
        child: !hasHeader
            ? child
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                      ],
                      if (title != null)
                        Expanded(
                          child: Text(
                            title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FlText.subheadline(
                              context,
                              emphasized: true,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      if (trailing != null) ...[
                        const SizedBox(width: 8),
                        trailing!,
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  child,
                ],
              ),
      ),
    );

    Widget body = Container(
      clipBehavior: clipBehavior,
      decoration: ShapeDecoration(color: fill, shape: shape),
      child: onTap == null
          ? innerContent
          : FlPressSurface(
              borderRadius: effectiveRadius,
              onTap: onTap,
              child: innerContent,
            ),
    );

    if (elevatedShadow) {
      body = CustomPaint(
        painter: _CardShadowPainter(
          shape: shape,
          shadows: FlShadows.e1(context),
          opaque: fill.a >= 0.99,
          textDirection: Directionality.of(context),
        ),
        child: body,
      );
    }

    return FestiveUiFrostWrapper(
      kind: UiFrostKind.dashboardCard,
      cornerRadius: effectiveRadius,
      seed: ((title?.hashCode ?? 202612) ^ (elevatedShadow ? 37 : 91)).abs(),
      allowIcicles: elevatedShadow && title == null,
      snowScale: title == null ? 1.0 : 0.78,
      child: body,
    );
  }
}

/// Nested tonal block inside a card (`FlSurfaceLevel.block`, 22dp superellipse,
/// zero border, zero shadow — matching FlClash `DashboardBlock`).
class FlDashboardBlock extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;
  final bool elastic;
  final Clip clipBehavior;

  const FlDashboardBlock({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = FlCorner.dashboardBlock,
    this.color,
    this.onTap,
    this.elastic = false,
    this.clipBehavior = Clip.none,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = color ?? FlSurfaceLevel.block.colorOf(scheme);
    final shape = FlShape.all(radius);

    Widget content = FlSurfaceScope(
      level: FlSurfaceLevel.block,
      child: Padding(padding: padding, child: child),
    );

    if (onTap != null && elastic) {
      return ElasticPress(
        onTap: onTap,
        maxScaleBoost: 0.045,
        child: Container(
          clipBehavior: clipBehavior,
          decoration: ShapeDecoration(color: fill, shape: shape),
          child: content,
        ),
      );
    }

    if (onTap != null) {
      return Container(
        clipBehavior: clipBehavior,
        decoration: ShapeDecoration(color: fill, shape: shape),
        child: FlPressSurface(
          borderRadius: radius,
          onTap: onTap,
          child: content,
        ),
      );
    }

    return Container(
      clipBehavior: clipBehavior,
      decoration: ShapeDecoration(color: fill, shape: shape),
      child: content,
    );
  }
}

/// iOS 27 / FlClash inset-grouped list section (26dp outer superellipse,
/// hairline translucent inset separators between rows, zero outer border).
class FlGroupedCard extends StatelessWidget {
  final List<Widget> children;
  final double dividerIndent;
  final bool showShadow;

  const FlGroupedCard({
    super.key,
    required this.children,
    this.dividerIndent = 16,
    this.showShadow = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = FlSurfaceLevel.card.colorOf(scheme);
    final dividerColor = scheme.onSurface.withValues(alpha: 0.10);
    final shape = FlShape.all(FlCorner.listGroup);

    final rows = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(
          Padding(
            padding: EdgeInsets.only(left: dividerIndent),
            child: Container(height: 0.6, color: dividerColor),
          ),
        );
      }
    }

    Widget container = FlSurfaceScope(
      level: FlSurfaceLevel.card,
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(FlCorner.listGroup),
        child: ColoredBox(
          color: fill,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );

    if (showShadow) {
      container = CustomPaint(
        painter: _CardShadowPainter(
          shape: shape,
          shadows: FlShadows.e1(context),
          opaque: true,
          textDirection: Directionality.of(context),
        ),
        child: container,
      );
    }
    return FestiveUiFrostWrapper(
      kind: UiFrostKind.groupedCard,
      cornerRadius: FlCorner.listGroup,
      seed: (children.length * 9973 + dividerIndent.round() * 31).abs(),
      allowIcicles: false,
      snowScale: 0.85,
      child: container,
    );
  }
}

/// Clean borderless card used inside bottom sheets & secondary views.
class FlCard extends StatelessWidget {
  final Widget child;
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final bool highlighted;

  const FlCard({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.backgroundColor,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return FlDashboardCard(
      title: title,
      icon: icon,
      trailing: trailing,
      padding: padding,
      onTap: onTap,
      backgroundColor: backgroundColor,
      radius: FlCorner.listGroup,
      elevatedShadow: false,
      child: child,
    );
  }
}

class FlSectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const FlSectionHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: FlText.footnote(
                context,
                emphasized: true,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

enum FlPillTone { idle, primary, ok, warn, error }

/// Borderless FlClash pill chip with low-chroma editorial containers and optional breathing dot.
class FlStatusPill extends StatelessWidget {
  final String label;
  final FlPillTone? tone;
  final Color? color;
  final IconData? icon;
  final bool pulsingDot;

  const FlStatusPill({
    super.key,
    required this.label,
    this.tone,
    this.color,
    this.icon,
    this.pulsingDot = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = context.flStatus;

    late final Color bg;
    late final Color fg;

    if (tone != null) {
      switch (tone!) {
        case FlPillTone.idle:
          bg = FlSurfaceLevel.block.colorOf(scheme);
          fg = scheme.onSurfaceVariant;
          break;
        case FlPillTone.primary:
          bg = scheme.primaryContainer;
          fg = scheme.onPrimaryContainer;
          break;
        case FlPillTone.ok:
          bg = status.okContainer;
          fg = status.onOkContainer;
          break;
        case FlPillTone.warn:
          bg = status.warnContainer;
          fg = status.onWarnContainer;
          break;
        case FlPillTone.error:
          bg = scheme.errorContainer;
          fg = scheme.onErrorContainer;
          break;
      }
    } else if (color != null) {
      bg = color!.withValues(alpha: scheme.brightness == Brightness.dark ? 0.22 : 0.14);
      fg = color!;
    } else {
      bg = FlSurfaceLevel.block.colorOf(scheme);
      fg = scheme.onSurfaceVariant;
    }

    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: ShapeDecoration(color: bg, shape: FlShape.full),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulsingDot) ...[
            _BreathingDot(color: fg),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            maxLines: 1,
            style: FlText.caption(context, emphasized: true, color: fg),
          ),
        ],
      ),
    );
  }
}

class _BreathingDot extends StatefulWidget {
  final Color color;

  const _BreathingDot({required this.color});

  @override
  State<_BreathingDot> createState() => _BreathingDotState();
}

class _BreathingDotState extends State<_BreathingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Isolate 120Hz breathing opacity repaint to its own layer so it never invalidates
    // the parent card's PictureLayer or forces idle glass atlas re-captures!
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          final t = Curves.easeInOut.transform(_ctrl.value);
          return Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(
              color: widget.color.withValues(alpha: 0.55 + 0.45 * t),
              shape: BoxShape.circle,
            ),
          );
        },
      ),
    );
  }
}

/// Casts CSS-compensated shadows outside an opaque superellipse card
/// (skips interior fragment overdraw on Impeller, matching FlClash `_CardShadowPainter`).
class _CardShadowPainter extends CustomPainter {
  final RoundedSuperellipseBorder shape;
  final List<BoxShadow> shadows;
  final bool opaque;
  final TextDirection textDirection;

  const _CardShadowPainter({
    required this.shape,
    required this.shadows,
    required this.opaque,
    required this.textDirection,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (shadows.isEmpty || size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.save();
    if (opaque) {
      double reach = 0;
      for (final s in shadows) {
        reach = math.max(reach, s.offset.distance + s.spreadRadius + s.blurRadius * 2.5);
      }
      canvas.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rect.inflate(reach))
          ..addPath(shape.getOuterPath(rect, textDirection: textDirection), Offset.zero),
      );
    }
    for (final shadow in shadows) {
      shape.paintInterior(
        canvas,
        rect.shift(shadow.offset).inflate(shadow.spreadRadius),
        shadow.toPaint(),
        textDirection: textDirection,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CardShadowPainter old) =>
      old.shape != shape ||
      !listEquals(old.shadows, shadows) ||
      old.opaque != opaque ||
      old.textDirection != textDirection;
}

/// FlClash `ProportionBar`: multi-segment superellipse pill bar where each
/// share sits cleanly separated by a crisp 2dp gap on the tonal inset track.
class FlProportionBar extends StatelessWidget {
  final List<({double value, Color color})> segments;
  final double height;
  final double gap;

  const FlProportionBar({
    super.key,
    required this.segments,
    this.height = 8.0,
    this.gap = 2.0,
  });

  @override
  Widget build(BuildContext context) {
    final track = FlSurfaceLevel.inset.colorOf(Theme.of(context).colorScheme);
    final total = segments.fold<double>(0.0, (sum, s) => sum + math.max(0.0, s.value));
    // Quantize to whole percents (matching FlClash ProportionBar) so minor 0.05%
    // metric jitter between polls never replays animations behind the bottom glass dock.
    final percents = [
      for (final s in segments)
        if (total <= 0.0 || s.value <= 0.0)
          0.0
        else
          math.max(1.0, (s.value * 100.0 / total).roundToDouble()),
    ];

    return RepaintBoundary(
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(FlCorner.full),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: percents.every((p) => p <= 0)
              ? ColoredBox(color: track)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int i = 0; i < segments.length; i++) ...[
                      if (i > 0)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          width: percents[i] > 0 && percents.take(i).any((p) => p > 0)
                              ? gap
                              : 0.0,
                        ),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: percents[i]),
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        builder: (_, pct, child) {
                          final flex = (pct * 100).round();
                          if (flex <= 0) return const SizedBox.shrink();
                          return Expanded(flex: flex, child: child!);
                        },
                        child: ColoredBox(color: segments[i].color),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// FlClash `_ServiceBadge`-inspired superellipse avatar/icon tile with a
/// Path-notched live status dot cleanly cut out of the bottom-right corner.
class FlNotchedBadge extends StatelessWidget {
  final double size;
  final double? radius;
  final Color? backgroundColor;
  final Color? statusDotColor;
  final Widget child;

  const FlNotchedBadge({
    super.key,
    required this.child,
    this.size = 42.0,
    this.radius,
    this.backgroundColor,
    this.statusDotColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = backgroundColor ?? FlSurfaceLevel.block.colorOf(scheme);
    final effectiveRadius = radius ?? (size * 0.30).clamp(10.0, 16.0);

    return CustomPaint(
      size: Size.square(size),
      painter: _NotchedBadgePainter(
        color: fill,
        radius: effectiveRadius,
        dot: statusDotColor,
        dotRadius: math.max(size / 9.5, 4.2),
        ring: math.max(size / 17.0, 2.2),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(child: child),
      ),
    );
  }
}

class _NotchedBadgePainter extends CustomPainter {
  final Color color;
  final double radius;
  final Color? dot;
  final double dotRadius;
  final double ring;

  const _NotchedBadgePainter({
    required this.color,
    required this.radius,
    required this.dot,
    required this.dotRadius,
    required this.ring,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final tile = RSuperellipse.fromRectAndRadius(bounds, Radius.circular(radius));
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;

    final d = dot;
    if (d == null) {
      canvas.drawRSuperellipse(tile, paint);
      return;
    }

    final center = Offset(size.width - dotRadius, size.height - dotRadius);
    final notch = Path()..addOval(Rect.fromCircle(center: center, radius: dotRadius + ring));
    final notchedTile = Path.combine(
      PathOperation.difference,
      Path()..addRSuperellipse(tile),
      notch,
    );
    canvas
      ..drawPath(notchedTile, paint)
      ..drawCircle(
        center,
        dotRadius,
        Paint()
          ..color = d
          ..isAntiAlias = true,
      );
  }

  @override
  bool shouldRepaint(_NotchedBadgePainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.dot != dot ||
      old.dotRadius != dotRadius ||
      old.ring != ring;
}

/// FlClash v0.9.5 / OriginOS 7 spring-physics floating superellipse modal sheet:
/// - Real SpringSimulation presentation & dismiss (zero mechanical linear stop)
/// - Interactive drag-down-to-dismiss + rubber-band upward overdrag on header
/// - Centered 30x4 drag handle pill + circular tonal close button
Future<T?> showFlBottomSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required WidgetBuilder builder,
}) {
  return Navigator.of(context, rootNavigator: false).push<T>(
    _AtomicSpringSheetRoute<T>(
      title: title,
      subtitle: subtitle,
      builder: builder,
    ),
  );
}

class _AtomicSpringSheetRoute<T> extends PopupRoute<T> {
  final String title;
  final String? subtitle;
  final WidgetBuilder builder;

  _AtomicSpringSheetRoute({
    required this.title,
    this.subtitle,
    required this.builder,
  });

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.44);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => '关闭浮层';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _AtomicSheetScaffold(
      animation: animation,
      title: title,
      subtitle: subtitle,
      builder: builder,
    );
  }
}

class _AtomicSheetScaffold extends StatefulWidget {
  final Animation<double> animation;
  final String title;
  final String? subtitle;
  final WidgetBuilder builder;

  const _AtomicSheetScaffold({
    required this.animation,
    required this.title,
    this.subtitle,
    required this.builder,
  });

  @override
  State<_AtomicSheetScaffold> createState() => _AtomicSheetScaffoldState();
}

class _AtomicSheetScaffoldState extends State<_AtomicSheetScaffold>
    with SingleTickerProviderStateMixin {
  static const _snapSpring = SpringDescription(mass: 1.0, stiffness: 380.0, damping: 28.0);
  late final AnimationController _dragOffset;
  double _rawDrag = 0.0;

  @override
  void initState() {
    super.initState();
    _dragOffset = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _dragOffset.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails _) {
    _rawDrag = _dragOffset.value;
    _dragOffset.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _rawDrag += details.primaryDelta ?? 0.0;
    if (_rawDrag >= 0.0) {
      _dragOffset.value = _rawDrag;
    } else {
      // OriginOS rubber-band resistance when pulling upward past rest
      const limit = 28.0;
      _dragOffset.value = -limit * (1.0 - 1.0 / (0.55 * (-_rawDrag) / limit + 1.0));
    }
  }

  void _onDragEnd(DragEndDetails details) {
    final vy = details.primaryVelocity ?? 0.0;
    if (vy > 680.0 || _dragOffset.value > 110.0) {
      Navigator.of(context).maybePop();
      return;
    }
    _dragOffset.animateWith(
      SpringSimulation(_snapSpring, _dragOffset.value, 0.0, vy / 600.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pageBg = FlSurfaceLevel.page.colorOf(scheme);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final safeTop = MediaQuery.paddingOf(context).top;

    return SafeArea(
      top: false,
      bottom: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(top: safeTop + 24, bottom: bottomInset),
          child: AnimatedBuilder(
            animation: Listenable.merge([widget.animation, _dragOffset]),
            builder: (context, child) {
              final raw = widget.animation.value;
              final p = widget.animation.status == AnimationStatus.reverse
                  ? Curves.easeInCubic.transform(raw)
                  : AtomicSpringCurve.standard.transform(raw);
              final slideFactor = (1.0 - p);
              final scale = (0.94 + 0.06 * p).clamp(0.92, 1.015);
              final opacity = (raw * 1.9).clamp(0.0, 1.0);
              return Opacity(
                opacity: opacity,
                child: FractionalTranslation(
                  translation: Offset(0, slideFactor * 0.85),
                  child: Transform.translate(
                    offset: Offset(0, _dragOffset.value),
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.bottomCenter,
                      child: child,
                    ),
                  ),
                ),
              );
            },
            child: RepaintBoundary(
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Container(
                  margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  decoration: ShapeDecoration(
                    color: pageBg,
                    shape: FlShape.all(34),
                    shadows: FlShadows.dock(context),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: FlSurfaceScope(
                    level: FlSurfaceLevel.page,
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        20,
                        8,
                        20,
                        math.max(20.0, safeBottom + 10.0),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragStart: _onDragStart,
                            onVerticalDragUpdate: _onDragUpdate,
                            onVerticalDragEnd: _onDragEnd,
                            onVerticalDragCancel: () {
                              _dragOffset.animateWith(
                                SpringSimulation(_snapSpring, _dragOffset.value, 0.0, 0.0),
                              );
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Center(
                                  child: Container(
                                    width: 30,
                                    height: 4,
                                    margin: const EdgeInsets.only(top: 2, bottom: 14),
                                    decoration: ShapeDecoration(
                                      color: scheme.onSurfaceVariant.withValues(alpha: 0.36),
                                      shape: FlShape.full,
                                    ),
                                  ),
                                ),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(widget.title, style: FlText.title2(context)),
                                          if (widget.subtitle != null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              widget.subtitle!,
                                              style: FlText.caption(context),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    ElasticPress(
                                      onTap: () => Navigator.of(context).maybePop(),
                                      maxScaleBoost: 0.12,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: ShapeDecoration(
                                          color: FlSurfaceLevel.card.colorOf(scheme),
                                          shape: FlShape.full,
                                        ),
                                        child: Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          widget.builder(context),
                        ],
                      ),
                    ),
                  ),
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
