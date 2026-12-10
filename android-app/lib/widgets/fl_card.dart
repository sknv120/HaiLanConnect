import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';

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

    return body;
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
    return container;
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
