import 'package:flutter/material.dart';

class FlColorPreset {
  final String name;
  final Color color;

  const FlColorPreset(this.name, this.color);
}

/// FlClash / iOS 27 continuous superellipse corner radius scale.
abstract final class FlCorner {
  static const double none = 0;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 20;
  static const double dashboardBlock = 22;
  static const double xl = 24;
  static const double listGroup = 26;
  static const double xxl = 28;
  static const double dashboardCardDesktop = 32;
  static const double dashboardCard = 34;
  static const double alert = 34;
  static const double full = 1000;
}

/// Apple continuous squircle shape helpers powered by Flutter's native
/// [RoundedSuperellipseBorder].
abstract final class FlShape {
  static RoundedSuperellipseBorder all(double radius, {BorderSide side = BorderSide.none}) =>
      RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(radius),
        side: side,
      );

  static RoundedSuperellipseBorder top(double radius) => RoundedSuperellipseBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
      );

  static RoundedSuperellipseBorder of(BorderRadius borderRadius, {BorderSide side = BorderSide.none}) =>
      RoundedSuperellipseBorder(borderRadius: borderRadius, side: side);

  static const RoundedSuperellipseBorder full = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(FlCorner.full)),
  );
}

/// FlClash's 4-level borderless depth hierarchy:
/// Light alternates gray (`page`) -> near-white paper (`card`) -> soft gray (`block`) -> deeper gray (`inset`).
/// Dark steps monotonically lighter: `page` (~6/0) -> `card` (15) -> `block` (21) -> `inset` (27).
enum FlSurfaceLevel {
  page,
  card,
  block,
  inset;

  FlSurfaceLevel get raised => switch (this) {
        FlSurfaceLevel.page => FlSurfaceLevel.card,
        FlSurfaceLevel.card => FlSurfaceLevel.block,
        FlSurfaceLevel.block => FlSurfaceLevel.inset,
        FlSurfaceLevel.inset => FlSurfaceLevel.inset,
      };

  static FlSurfaceLevel floatingOf(Brightness brightness) =>
      brightness == Brightness.dark ? FlSurfaceLevel.block : FlSurfaceLevel.card;

  Color colorOf(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return switch (this) {
      FlSurfaceLevel.page => isDark ? scheme.surface : scheme.surfaceContainer,
      FlSurfaceLevel.card => isDark ? scheme.surfaceContainer : scheme.surfaceBright,
      FlSurfaceLevel.block => isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainer,
      FlSurfaceLevel.inset => scheme.surfaceContainerHighest,
    };
  }
}

class FlSurfaceScope extends InheritedWidget {
  final FlSurfaceLevel level;

  const FlSurfaceScope({
    super.key,
    required this.level,
    required super.child,
  });

  static FlSurfaceLevel of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<FlSurfaceScope>()?.level ??
        FlSurfaceLevel.page;
  }

  @override
  bool updateShouldNotify(FlSurfaceScope oldWidget) => level != oldWidget.level;
}

extension FlSurfaceContextExt on BuildContext {
  FlSurfaceLevel get flSurfaceLevel => FlSurfaceScope.of(this);
  FlSurfaceLevel get flRaisedSurfaceLevel => flSurfaceLevel.raised;

  Color flSurfaceColor([FlSurfaceLevel? override]) {
    final scheme = Theme.of(this).colorScheme;
    return (override ?? flSurfaceLevel).colorOf(scheme);
  }

  FlStatusColors get flStatus =>
      Theme.of(this).extension<FlStatusColors>() ?? FlStatusColors.fallback(Theme.of(this).colorScheme);
}

/// Low-chroma editorial status & chart palette (matching FlClash `DashboardColors` & `color.dart`).
@immutable
class FlStatusColors extends ThemeExtension<FlStatusColors> {
  final Color ok;
  final Color okContainer;
  final Color onOkContainer;
  final Color warn;
  final Color warnContainer;
  final Color onWarnContainer;
  final Color series2;
  final Color darkGlassBase;

  const FlStatusColors({
    required this.ok,
    required this.okContainer,
    required this.onOkContainer,
    required this.warn,
    required this.warnContainer,
    required this.onWarnContainer,
    required this.series2,
    required this.darkGlassBase,
  });

  factory FlStatusColors.fromScheme(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final card = FlSurfaceLevel.card.colorOf(scheme);
    return FlStatusColors(
      ok: dark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
      okContainer: dark ? const Color(0xFF193224) : const Color(0xFFE3F4E8),
      onOkContainer: dark ? const Color(0xFFB7F0C8) : const Color(0xFF14532D),
      warn: dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      warnContainer: dark ? const Color(0xFF362A16) : const Color(0xFFFAF0DC),
      onWarnContainer: dark ? const Color(0xFFFDE2A8) : const Color(0xFF78350F),
      series2: Color.alphaBlend(scheme.primary.withValues(alpha: 0.42), card),
      darkGlassBase: dark ? const Color(0xFF2B2E36) : const Color(0xFFF8F9FB),
    );
  }

  factory FlStatusColors.fallback(ColorScheme scheme) => FlStatusColors.fromScheme(scheme);

  @override
  FlStatusColors copyWith({
    Color? ok,
    Color? okContainer,
    Color? onOkContainer,
    Color? warn,
    Color? warnContainer,
    Color? onWarnContainer,
    Color? series2,
    Color? darkGlassBase,
  }) {
    return FlStatusColors(
      ok: ok ?? this.ok,
      okContainer: okContainer ?? this.okContainer,
      onOkContainer: onOkContainer ?? this.onOkContainer,
      warn: warn ?? this.warn,
      warnContainer: warnContainer ?? this.warnContainer,
      onWarnContainer: onWarnContainer ?? this.onWarnContainer,
      series2: series2 ?? this.series2,
      darkGlassBase: darkGlassBase ?? this.darkGlassBase,
    );
  }

  @override
  FlStatusColors lerp(ThemeExtension<FlStatusColors>? other, double t) {
    if (other is! FlStatusColors) return this;
    return FlStatusColors(
      ok: Color.lerp(ok, other.ok, t)!,
      okContainer: Color.lerp(okContainer, other.okContainer, t)!,
      onOkContainer: Color.lerp(onOkContainer, other.onOkContainer, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      warnContainer: Color.lerp(warnContainer, other.warnContainer, t)!,
      onWarnContainer: Color.lerp(onWarnContainer, other.onWarnContainer, t)!,
      series2: Color.lerp(series2, other.series2, t)!,
      darkGlassBase: Color.lerp(darkGlassBase, other.darkGlassBase, t)!,
    );
  }
}

/// CSS-blur-compensated soft shadow presets matching FlClash `DashboardShadows`.
abstract final class FlShadows {
  static double _blur(double cssBlur) =>
      cssBlur <= 1 ? 0 : (cssBlur / 2 - 0.5) / 0.57735;

  static BoxShadow _s(int alpha, double y, double cssBlur, [double spread = 0]) =>
      BoxShadow(
        color: Color.fromARGB(alpha, 0, 0, 0),
        offset: Offset(0, y),
        blurRadius: _blur(cssBlur),
        spreadRadius: spread,
      );

  static final List<BoxShadow> e1Light = [
    _s(0x0D, 0.5, 1),
    _s(0x0A, 2, 6),
    _s(0x16, 12, 32, -6),
  ];

  static final List<BoxShadow> e1Dark = [
    _s(0x70, 1, 2),
    _s(0x88, 10, 28, -6),
  ];

  static final List<BoxShadow> dockLight = [
    _s(0x0B, 1.5, 5),
    _s(0x13, 8, 24, -4),
  ];

  static final List<BoxShadow> dockDark = [
    _s(0x66, 2, 8),
    _s(0xA6, 14, 34, -4),
  ];

  static final List<BoxShadow> lensLight = [
    _s(0x14, 2, 8),
    _s(0x1C, 8, 22, -2),
  ];

  static final List<BoxShadow> lensDark = [
    _s(0x66, 2, 8),
    _s(0x99, 10, 26, -2),
  ];

  static List<BoxShadow> e1(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? e1Dark : e1Light;

  static List<BoxShadow> dock(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dockDark : dockLight;

  static List<BoxShadow> lens(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? lensDark : lensLight;
}

/// Apple / FlClash typography hierarchy with tabular numeric support.
abstract final class FlText {
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static TextStyle display(BuildContext context, {Color? color}) => TextStyle(
        fontSize: 34,
        height: 40 / 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.68,
        fontFeatures: _tabular,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      );

  static TextStyle title1(BuildContext context, {Color? color}) => TextStyle(
        fontSize: 26,
        height: 32 / 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.52,
        fontFeatures: _tabular,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      );

  static TextStyle pageTitle(BuildContext context, {Color? color}) => TextStyle(
        fontSize: 23,
        height: 29 / 23,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.45,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      );

  static TextStyle title2(BuildContext context, {Color? color}) => TextStyle(
        fontSize: 20,
        height: 25 / 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        fontFeatures: _tabular,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      );

  static TextStyle headline(BuildContext context, {Color? color}) => TextStyle(
        fontSize: 16.5,
        height: 22 / 16.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      );

  static TextStyle subheadline(
    BuildContext context, {
    bool emphasized = false,
    Color? color,
  }) =>
      TextStyle(
        fontSize: 14.5,
        height: 19 / 14.5,
        fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
        letterSpacing: -0.15,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      );

  static TextStyle footnote(
    BuildContext context, {
    bool emphasized = false,
    Color? color,
  }) =>
      TextStyle(
        fontSize: 13,
        height: 17 / 13,
        fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
        fontFeatures: _tabular,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      );

  static TextStyle caption(
    BuildContext context, {
    bool emphasized = false,
    Color? color,
  }) =>
      TextStyle(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
        fontFeatures: _tabular,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      );
}

class FlClashTheme {
  static const List<FlColorPreset> presets = [
    FlColorPreset('海蓝', Color(0xFF0A84FF)),
    FlColorPreset('极光靛', Color(0xFF5856D6)),
    FlColorPreset('薰衣草', Color(0xFF8B5CF6)),
    FlColorPreset('翡翠绿', Color(0xFF10B981)),
    FlColorPreset('琥珀橙', Color(0xFFF59E0B)),
    FlColorPreset('珊瑚红', Color(0xFFFF375F)),
  ];

  static Color _vividAccent(Color seed, Brightness brightness) {
    final hsl = HSLColor.fromColor(seed);
    if (brightness == Brightness.dark) {
      return hsl
          .withSaturation((hsl.saturation * 1.05).clamp(0.45, 0.95))
          .withLightness(hsl.lightness.clamp(0.56, 0.68))
          .toColor();
    }
    return hsl
        .withSaturation((hsl.saturation * 1.05).clamp(0.50, 0.95))
        .withLightness(hsl.lightness.clamp(0.42, 0.54))
        .toColor();
  }

  static ThemeData buildTheme({
    required Brightness brightness,
    required Color seedColor,
    ColorScheme? dynamicScheme,
    bool pureBlack = false,
  }) {
    final bool isDark = brightness == Brightness.dark;
    final Color effectiveSeed = dynamicScheme?.primary ?? seedColor;
    final Color accent = _vividAccent(effectiveSeed, brightness);
    final Color onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
            ? Colors.white
            : const Color(0xFF0C0D10);

    ColorScheme scheme = (dynamicScheme ??
            ColorScheme.fromSeed(
              seedColor: seedColor,
              brightness: brightness,
            ))
        .copyWith(
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: isDark
          ? Color.alphaBlend(accent.withValues(alpha: 0.24), const Color(0xFF1C1E24))
          : Color.alphaBlend(accent.withValues(alpha: 0.14), const Color(0xFFFFFFFF)),
      onPrimaryContainer: isDark ? const Color(0xFFF3F6FF) : accent,
      // Calm neutral gray-and-paper surface ramp (FlClash `.agents/surfaces.md`)
      surface: isDark
          ? (pureBlack ? const Color(0xFF000000) : const Color(0xFF0E1014))
          : const Color(0xFFF2F3F7),
      surfaceBright: isDark
          ? (pureBlack ? const Color(0xFF16181E) : const Color(0xFF22252D))
          : const Color(0xFFFCFCFD),
      surfaceContainerLowest: isDark
          ? (pureBlack ? const Color(0xFF000000) : const Color(0xFF0A0B0E))
          : const Color(0xFFFFFFFF),
      surfaceContainerLow: isDark
          ? (pureBlack ? const Color(0xFF0D0E12) : const Color(0xFF14161B))
          : const Color(0xFFF6F7FA),
      surfaceContainer: isDark
          ? (pureBlack ? const Color(0xFF13151A) : const Color(0xFF1A1C22))
          : const Color(0xFFF1F2F6),
      surfaceContainerHigh: isDark
          ? (pureBlack ? const Color(0xFF1C1F26) : const Color(0xFF242730))
          : const Color(0xFFE9EBF0),
      surfaceContainerHighest: isDark
          ? (pureBlack ? const Color(0xFF272B35) : const Color(0xFF2F333E))
          : const Color(0xFFE0E3EB),
      onSurface: isDark ? const Color(0xFFF6F7FA) : const Color(0xFF14161A),
      onSurfaceVariant: isDark ? const Color(0xFF9EA4B3) : const Color(0xFF646B7A),
      outline: isDark ? const Color(0xFF5A6070) : const Color(0xFF8C93A3),
      outlineVariant: isDark ? const Color(0xFF2E323C) : const Color(0xFFDDE0E8),
      error: isDark ? const Color(0xFFFF6961) : const Color(0xFFFF3B30),
      errorContainer: isDark ? const Color(0xFF3B1A1D) : const Color(0xFFFCE8E8),
      onErrorContainer: isDark ? const Color(0xFFFFC9C6) : const Color(0xFF8E1B16),
    );

    final Color pageBg = FlSurfaceLevel.page.colorOf(scheme);
    final Color cardBg = FlSurfaceLevel.card.colorOf(scheme);
    final Color sheetBg = isDark
        ? (pureBlack ? const Color(0xFF121419) : const Color(0xFF191B21))
        : const Color(0xFFF3F4F8);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: pageBg,
      extensions: [FlStatusColors.fromScheme(scheme)],
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 23,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.45,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: FlShape.all(FlCorner.xl),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? scheme.surfaceContainerHigh : scheme.surfaceBright,
        surfaceTintColor: Colors.transparent,
        shape: FlShape.all(FlCorner.alert),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheetBg,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.onSurface.withValues(alpha: 0.22),
        dragHandleSize: const Size(38, 4.5),
        shape: FlShape.top(FlCorner.xxl),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? scheme.surfaceContainerHigh : scheme.surfaceBright,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: FlShape.all(FlCorner.lg),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: FlSurfaceLevel.block.colorOf(scheme),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FlCorner.md),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FlCorner.md),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FlCorner.md),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: FlShape.full,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: FlShape.full,
          side: BorderSide.none,
          backgroundColor: FlSurfaceLevel.block.colorOf(scheme),
          foregroundColor: scheme.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: FlSurfaceLevel.block.colorOf(scheme),
        selectedColor: scheme.primary,
        side: BorderSide.none,
        shape: FlShape.full,
        showCheckmark: false,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.onSurface.withValues(alpha: 0.11),
        thickness: 0.6,
        space: 0.6,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 108),
        backgroundColor: isDark ? const Color(0xFF282B34) : const Color(0xFF1B1E24),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500),
        shape: FlShape.full,
      ),
    );
  }
}
