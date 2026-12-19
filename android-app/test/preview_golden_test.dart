import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hailan_connect/pages/home_shell.dart';
import 'package:hailan_connect/services/bridge_controller.dart';
import 'package:hailan_connect/services/token_storage.dart';
import 'package:hailan_connect/theme/flclash_theme.dart';
import 'package:hailan_connect/widgets/festive/festive_textures.dart';
import 'package:hailan_connect/widgets/festive_overlay.dart';
import 'package:hailan_connect/widgets/fl_toast.dart';
import 'package:hailan_connect/widgets/liquid_glass.dart';

File? _findMaterialIconsFont() {
  final candidates = <String>[];
  final envRoot = Platform.environment['FLUTTER_ROOT'];
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add('$envRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  }
  // Walk up from the running dart/flutter_tester executable to find SDK cache
  var dir = File(Platform.resolvedExecutable).parent;
  for (int i = 0; i < 8; i++) {
    candidates.add('${dir.path}/artifacts/material_fonts/MaterialIcons-Regular.otf');
    candidates.add('${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  for (final path in candidates) {
    final f = File(path);
    if (f.existsSync()) return f;
  }
  return null;
}

Future<void> _loadRealFonts() async {
  // 1. Load MaterialIcons from the active Flutter SDK cache
  final iconFile = _findMaterialIconsFont();
  if (iconFile != null) {
    final loader = FontLoader('MaterialIcons');
    final bytes = await iconFile.readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  // 2. Load standalone Simplified Chinese OTF/TTF into default 'Roboto' family
  const regularCandidates = [
    '/tmp/preview_fonts/NotoSansSC-Regular.otf',
    '/tmp/preview_fonts/NotoSansSC-Regular.ttf',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  ];
  const boldCandidates = [
    '/tmp/preview_fonts/NotoSansSC-Bold.otf',
    '/tmp/preview_fonts/NotoSansSC-Bold.ttf',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc',
  ];

  final robotoLoader = FontLoader('Roboto');
  bool loadedSans = false;
  for (final path in regularCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      robotoLoader.addFont(Future.value(ByteData.sublistView(bytes)));
      loadedSans = true;
      break;
    }
  }
  for (final path in boldCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      robotoLoader.addFont(Future.value(ByteData.sublistView(bytes)));
      break;
    }
  }
  if (loadedSans) {
    await robotoLoader.load();
  }

  // 3. Load monospace font for console terminal logs
  const monoCandidates = [
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
  ];
  for (final path in monoCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      final monoLoader = FontLoader('monospace');
      monoLoader.addFont(Future.value(ByteData.sublistView(bytes)));
      await monoLoader.load();
      break;
    }
  }
}

/// Pumps an initial start frame (so Tickers record elapsed == 0) followed by stepped
/// frames so SpringDriver, MetricLineChart, and post-frame scroll animations settle
/// cleanly without hanging on infinite repeating BreathingDot animations.
Future<void> _settleFrames(WidgetTester tester, {int steps = 8}) async {
  await tester.pump();
  for (int i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 90));
  }
}

Widget _buildPreviewFrame({
  required BridgeController controller,
  required Brightness brightness,
  required int tab,
}) {
  final isDark = brightness == Brightness.dark;
  return LiquidGlassScope(
    enabled: true,
    highQuality: true,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      theme: FlClashTheme.buildTheme(
        brightness: Brightness.light,
        seedColor: controller.seedColor,
      ),
      darkTheme: FlClashTheme.buildTheme(
        brightness: Brightness.dark,
        seedColor: controller.seedColor,
        pureBlack: false,
      ),
      builder: (context, child) => FlToastHost(
        child: child ?? const SizedBox.shrink(),
      ),
      home: HomeShell(
        key: ValueKey<String>('preview_${brightness.name}_$tab'),
        controller: controller,
        initialTab: tab,
        festiveRenderOptions: const FestiveRenderOptions(
          seed: 20261219,
          animate: false,
          enableShader: true,
          fixedElapsed: Duration(seconds: 85),
        ),
      ),
    ),
  );
}

void main() {
  const shouldGenerate = bool.fromEnvironment('GENERATE_PREVIEWS', defaultValue: false);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadRealFonts();
    await LiquidGlassPane.preloadShader();
    await FestiveWinterAssets.ensureLoaded(enableShader: true);
  });

  testWidgets(
    'Render connected Demo Mode previews across key tabs',
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 2.5;
      tester.view.physicalSize = const Size(412 * 2.5, 915 * 2.5);
      tester.view.padding = const FakeViewPadding(top: 38 * 2.5, bottom: 22 * 2.5);
      tester.view.viewPadding = const FakeViewPadding(top: 38 * 2.5, bottom: 22 * 2.5);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
        tester.view.resetViewPadding();
      });

      final controller = BridgeController(tokenStorage: InMemoryTokenStorage());
      await controller.enterDemoMode(startTimers: false);
      addTearDown(controller.dispose);

      // 1. Dashboard (Light Mode, scrolled so VPS CPU & full 7-day Heatmap frame cleanly between glass header & dock)
      await tester.pumpWidget(
        _buildPreviewFrame(controller: controller, brightness: Brightness.light, tab: 0),
      );
      await _settleFrames(tester);
      await tester.drag(find.byType(ListView).first, const Offset(0, -240));
      await _settleFrames(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/01_dashboard_light.png'),
      );

      // 2. Dashboard (Dark Mode top hero Bento overview)
      await tester.pumpWidget(
        _buildPreviewFrame(controller: controller, brightness: Brightness.dark, tab: 0),
      );
      await _settleFrames(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/02_dashboard_dark.png'),
      );

      // 2b. Dashboard Heatmap Dark Mode (scrolled to Heatmap + Memory, toggled to 实时负载)
      await tester.drag(find.byType(ListView).first, const Offset(0, -260));
      await _settleFrames(tester);
      await tester.tap(find.text('实时负载').first);
      await _settleFrames(tester, steps: 9);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/07_heatmap_dark.png'),
      );

      // 3. Players & LuckPerms (Light Mode)
      await tester.pumpWidget(
        _buildPreviewFrame(controller: controller, brightness: Brightness.light, tab: 1),
      );
      await _settleFrames(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/03_players_light.png'),
      );

      // 4. Vault Economy Leaderboard (Tap '经济' segment & let SpringDriver pill settle)
      await tester.tap(find.text('经济').first);
      await _settleFrames(tester, steps: 9);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/04_economy_light.png'),
      );

      // 5. Live Console (Dark Mode)
      await tester.pumpWidget(
        _buildPreviewFrame(controller: controller, brightness: Brightness.dark, tab: 2),
      );
      await _settleFrames(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/05_console_dark.png'),
      );

      // 6. Profiles & Liquid Glass Settings (Dark Mode)
      await tester.pumpWidget(
        _buildPreviewFrame(controller: controller, brightness: Brightness.dark, tab: 3),
      );
      await _settleFrames(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/06_settings_dark.png'),
      );

      // 8. Simplified 3-field Connect Server Floating Sheet (Dark Mode)
      await tester.tap(find.text('添加服务器').first);
      await _settleFrames(tester, steps: 9);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/08_connect_sheet_dark.png'),
      );
      Navigator.of(tester.element(find.text('连接服务器').first)).pop();
      await _settleFrames(tester, steps: 6);

      // 9. Top Atomic Pill Toast over Dashboard (proving bottom Liquid Glass dock stays 100% clear)
      await tester.pumpWidget(
        _buildPreviewFrame(controller: controller, brightness: Brightness.dark, tab: 0),
      );
      await _settleFrames(tester, steps: 8);
      final dashCtx = tester.element(find.byType(HomeShell));
      FlToast.success(dashCtx, '已连接 海蓝生存服 (21ms) · 热力图历史已同步');
      await _settleFrames(tester, steps: 6);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('previews/09_atomic_toast_dark.png'),
      );
      FlToastHost.maybeOf(dashCtx)?.dismiss();
      await _settleFrames(tester, steps: 4);

      // Unmount widget tree cleanly before tearDown disposes controller
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    skip: !shouldGenerate,
  );
}
