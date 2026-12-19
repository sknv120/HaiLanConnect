import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hailan_connect/pages/home_shell.dart';
import 'package:hailan_connect/services/bridge_controller.dart';
import 'package:hailan_connect/services/festive_service.dart';
import 'package:hailan_connect/services/token_storage.dart';
import 'package:hailan_connect/services/update_service.dart';
import 'package:hailan_connect/theme/flclash_theme.dart';
import 'package:hailan_connect/widgets/festive_overlay.dart';
import 'package:hailan_connect/widgets/fl_controls.dart';
import 'package:hailan_connect/widgets/fl_navigation_dock.dart';
import 'package:hailan_connect/widgets/fl_toast.dart';
import 'package:hailan_connect/widgets/liquid_glass.dart';
import 'package:hailan_connect/widgets/update_sheet.dart';

const _sampleReleaseJson = '''
{
  "tag_name": "v1.0.6",
  "name": "HaiLanConnect v1.0.6",
  "body": "## 更新内容\\n- 升级冬季凝霜结冰与物理积雪\\n- 节日控制收纳至配置页外观",
  "html_url": "https://github.com/sknv120/HaiLanConnect/releases/tag/v1.0.6",
  "published_at": "2026-12-19T15:30:00Z",
  "prerelease": false,
  "assets": [
    {
      "name": "HaiLanConnect-Android-release.apk",
      "browser_download_url": "https://github.com/sknv120/HaiLanConnect/releases/download/v1.0.6/HaiLanConnect-Android-release.apk",
      "size": 59400000
    },
    {
      "name": "HaiLanConnect-1.0.6.jar",
      "browser_download_url": "https://github.com/sknv120/HaiLanConnect/releases/download/v1.0.6/HaiLanConnect-1.0.6.jar",
      "size": 3500000
    }
  ]
}
''';

class _FakePlatformUpdater extends PlatformUpdater {
  const _FakePlatformUpdater();

  @override
  Future<({String versionName, int versionCode})?> getAppVersion() async =>
      (versionName: '1.0.4', versionCode: 8);

  @override
  Future<String?> getUpdateCacheDir() async => null;

  @override
  Future<bool> openUrl(String url) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FestiveCalendar & FestiveIntensity', () {
    test('resolves Gregorian and lunar festivals accurately and returns null on normal days', () {
      expect(FestiveCalendar.resolve(DateTime(2026, 12, 19))?.kind, FestiveKind.winterSnow);
      expect(FestiveCalendar.resolve(DateTime(2026, 12, 22))?.shortLabel, '冬至');
      expect(FestiveCalendar.resolve(DateTime(2026, 12, 25))?.shortLabel, '圣诞');
      expect(FestiveCalendar.resolve(DateTime(2026, 12, 31))?.kind, FestiveKind.newYear);
      expect(FestiveCalendar.resolve(DateTime(2027, 1, 1))?.kind, FestiveKind.newYear);
      expect(FestiveCalendar.resolve(DateTime(2026, 2, 17))?.kind, FestiveKind.springFestival);
      expect(FestiveCalendar.resolve(DateTime(2026, 3, 3))?.shortLabel, '元宵');
      expect(FestiveCalendar.resolve(DateTime(2026, 6, 19))?.kind, FestiveKind.dragonBoat);
      expect(FestiveCalendar.resolve(DateTime(2026, 9, 25))?.kind, FestiveKind.midAutumn);
      expect(FestiveCalendar.resolve(DateTime(2026, 10, 1))?.kind, FestiveKind.nationalDay);
      expect(FestiveCalendar.resolve(DateTime(2026, 10, 31))?.kind, FestiveKind.halloween);

      expect(FestiveCalendar.resolve(DateTime(2026, 4, 15)), isNull);
      expect(FestiveCalendar.resolve(DateTime(2026, 8, 8)), isNull);
    });

    test('holiday accent override and intensity persist properly without altering saved color', () async {
      SharedPreferences.setMockInitialValues({});
      final holidayCtrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        updateService: const UpdateService(platformUpdater: _FakePlatformUpdater()),
        nowProvider: () => DateTime(2026, 12, 19),
      );
      addTearDown(holidayCtrl.dispose);

      await holidayCtrl.initialize(autoConnect: false);
      expect(holidayCtrl.festiveIntensity, FestiveIntensity.balanced);
      await holidayCtrl.setFestiveIntensity(FestiveIntensity.vivid);
      expect(holidayCtrl.festiveIntensity, FestiveIntensity.vivid);

      await holidayCtrl.setSeedColorIndex(2);
      await holidayCtrl.setUseDynamicColor(true);
      final userColor = FlClashTheme.presets[2].color;
      expect(holidayCtrl.seedColor, userColor);
      expect(holidayCtrl.effectiveUseDynamicColor, isTrue);

      await holidayCtrl.setFestiveAccentEnabled(true);
      expect(holidayCtrl.isFestiveAccentApplied, isTrue);
      expect(holidayCtrl.seedColor, holidayCtrl.activeHoliday!.accentColor);
      expect(holidayCtrl.effectiveUseDynamicColor, isFalse);
      expect(holidayCtrl.seedColorIndex, 2);
      expect(holidayCtrl.useDynamicColor, isTrue);

      await holidayCtrl.setFestiveAccentEnabled(false);
      expect(holidayCtrl.seedColor, userColor);
      expect(holidayCtrl.effectiveUseDynamicColor, isTrue);

      // Verify FestiveIntensity reloads from SharedPreferences
      final reloadedCtrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        updateService: const UpdateService(platformUpdater: _FakePlatformUpdater()),
        nowProvider: () => DateTime(2026, 12, 19),
      );
      addTearDown(reloadedCtrl.dispose);
      await reloadedCtrl.initialize(autoConnect: false);
      expect(reloadedCtrl.festiveIntensity, FestiveIntensity.vivid);

      // On an ordinary date, festive accent must remain inactive even if persisted true
      final normalCtrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        updateService: const UpdateService(platformUpdater: _FakePlatformUpdater()),
        nowProvider: () => DateTime(2026, 4, 15),
      );
      addTearDown(normalCtrl.dispose);
      await normalCtrl.initialize(autoConnect: false);
      await normalCtrl.setFestiveAccentEnabled(true);
      expect(normalCtrl.activeHoliday, isNull);
      expect(normalCtrl.isFestiveAccentApplied, isFalse);
    });
  });

  group('SnowHeightField physical accumulation & geometry', () {
    test('accumulates progressively thicker snow, settles smoothly, and brushes off cleanly', () {
      final field = SnowHeightField(sampleCount: 64, maxHeight: 16.0);
      field.seedInitial(seed: 42, baseDepth: 2.0, kind: SnowContourKind.pill);
      final initialCenter = field.heightAtNormalized(0.5);
      final initialAvg = field.averageDepth;
      expect(initialCenter, greaterThan(1.0));

      // Repeated snow landings visibly pile up higher without eroding away
      for (int i = 0; i < 18; i++) {
        field.depositNormalized(0.5, 0.45, kind: SnowContourKind.pill);
      }
      final piledCenter = field.heightAtNormalized(0.5);
      expect(piledCenter, greaterThan(initialCenter + 2.5));
      expect(piledCenter, lessThanOrEqualTo(16.0));
      expect(field.averageDepth, greaterThan(initialAvg));

      // Double-buffered settling preserves snow volume while softening peaks
      final beforeSettleAvg = field.averageDepth;
      field.stepSettle(0.24, kind: SnowContourKind.pill);
      expect((field.averageDepth - beforeSettleAvg).abs(), lessThan(0.25));

      // Brushing snow away dislodges mass and lowers height locally
      final removed = field.brushNormalized(0.5, 0.14, 0.55);
      expect(removed, greaterThan(1.0));
      expect(field.heightAtNormalized(0.5), lessThan(piledCenter));
    });

    test('pill & superellipse contour math hugs top arc accurately', () {
      const dockRect = Rect.fromLTWH(20, 800, 372, 62);
      // Center of capsule top is exactly rect.top
      expect(
        SnowHeightField.surfaceYForRect(dockRect, dockRect.center.dx, kind: SnowContourKind.pill),
        closeTo(800.0, 0.001),
      );
      // Curved left end drops below rect.top towards rect.top + r
      expect(
        SnowHeightField.surfaceYForRect(dockRect, dockRect.left + 2, kind: SnowContourKind.pill),
        greaterThan(815.0),
      );

      // ExactTopContour samples Flutter's real FlShape superellipse & pill outer path cleanly
      final cardContour = ExactTopContour.resolve(
        size: const Size(380, 140),
        kind: SnowContourKind.superellipseCard,
        cornerRadius: 34.0,
        sampleCount: 48,
      );
      expect(cardContour.samples.length, 48);
      // Endpoints taper smoothly to zero hold while flat crown stays at full hold (~1.0)
      expect(cardContour.samples.first.hold, closeTo(0.0, 0.01));
      expect(cardContour.samples.last.hold, closeTo(0.0, 0.01));
      expect(cardContour.samples[24].hold, greaterThan(0.95));
      expect(cardContour.samples[24].point.dy, closeTo(0.0, 0.8));

      final pillContour = ExactTopContour.resolve(
        size: const Size(372, 62),
        kind: SnowContourKind.pill,
        cornerRadius: 31.0,
        sampleCount: 64,
      );
      expect(pillContour.samples.length, 64);
      expect(pillContour.samples[32].point.dy, closeTo(0.0, 0.8));
      expect(pillContour.samples.first.outwardNormal.dy, lessThan(-0.30));

      // Pill viewport helper places dock cleanly centered above bottom safe area
      final computed = FlNavigationDock.pillRectInViewport(
        const Size(412, 915),
        const EdgeInsets.only(top: 38, bottom: 22),
      );
      expect(computed.height, FlNavigationDock.barHeight);
      expect(computed.width, 372.0);
      expect(computed.left, 20.0);
      expect(computed.bottom, 915.0 - 22.0);
    });
  });

  group('UpdateService & BridgeController update lifecycle', () {
    test('compareSemVer handles prefixes, build numbers, multi-digit versions, and prereleases', () {
      expect(compareSemVer('v1.0.5', '1.0.4'), greaterThan(0));
      expect(compareSemVer('1.0.4+8', 'v1.0.4'), equals(0));
      expect(compareSemVer('1.10.0', '1.2.9'), greaterThan(0));
      expect(compareSemVer('1.0.5', '1.0.5-beta.1'), greaterThan(0));
      expect(compareSemVer('1.0.5-beta.2', '1.0.5-beta.1'), greaterThan(0));
      expect(compareSemVer('1.0.3', '1.0.4'), lessThan(0));
    });

    test('parses GitHub Release JSON, builds mirror URLs, and respects ignored version', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = UpdateService(
        platformUpdater: const _FakePlatformUpdater(),
        fetchTextOverride: (_) async => _sampleReleaseJson,
      );
      final ctrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        updateService: svc,
        nowProvider: () => DateTime(2026, 4, 15),
      );
      addTearDown(ctrl.dispose);

      await ctrl.initialize(autoConnect: false);
      ctrl.appVersion = '1.0.4';
      ctrl.connectedPluginVersion = '1.0.3';

      final res = await ctrl.checkForUpdates(silent: true);
      expect(res, isNotNull);
      expect(res!.release.version, '1.0.6');
      expect(res.hasAppUpdate, isTrue);
      expect(res.hasPluginUpdate, isTrue);
      expect(res.release.apkAsset?.name, 'HaiLanConnect-Android-release.apk');
      expect(res.release.jarAsset?.name, 'HaiLanConnect-1.0.6.jar');
      expect(ctrl.hasVisibleUpdateBanner, isTrue);

      final mirrored = UpdateService.buildDownloadUrl(
        res.release.apkAsset!.downloadUrl,
        useMirror: true,
      );
      expect(mirrored, startsWith(UpdateService.defaultMirrorPrefix));

      await ctrl.ignoreUpdateVersion('1.0.6');
      expect(ctrl.hasVisibleUpdateBanner, isFalse);
    });
  });

  testWidgets(
    'HomeShell keeps header free of festive badge, routes festive settings in Config, and renders snow overlay',
    (tester) async {
      tester.view.devicePixelRatio = 2.0;
      tester.view.physicalSize = const Size(412 * 2.0, 915 * 2.0);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      final ctrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        updateService: const UpdateService(platformUpdater: _FakePlatformUpdater()),
        nowProvider: () => DateTime(2026, 12, 19),
      );
      addTearDown(ctrl.dispose);
      await tester.runAsync(() => ctrl.enterDemoMode(startTimers: false));

      await tester.pumpWidget(
        LiquidGlassScope(
          enabled: false,
          highQuality: false,
          child: MaterialApp(
            theme: FlClashTheme.buildTheme(
              brightness: Brightness.light,
              seedColor: ctrl.seedColor,
            ),
            builder: (context, child) => FlToastHost(child: child ?? const SizedBox.shrink()),
            home: HomeShell(
              controller: ctrl,
              initialTab: 0,
              festiveRenderOptions: const FestiveRenderOptions(
                seed: 20261219,
                animate: true,
                enableShader: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // Header must NOT contain any festive badge button
      expect(
        find.descendant(
          of: find.byType(FlFloatingHeader),
          matching: find.byIcon(Icons.ac_unit_rounded),
        ),
        findsNothing,
      );
      expect(find.byType(FestiveOverlay), findsOneWidget);
      expect(find.byType(FestiveUiFrostScope), findsOneWidget);
      expect(find.byType(FestiveUiFrostWrapper), findsWidgets);
      expect(find.byType(FestiveDockFrostLayer), findsOneWidget);

      // Passive Listener must NOT interfere with switching to Settings tab
      await tester.tap(find.text('配置').first);
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 90));
      }

      // Scroll down to Appearance festive controls in Settings
      await tester.drag(find.byType(ListView).first, const Offset(0, -340));
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }

      expect(find.text('节日氛围彩蛋'), findsOneWidget);
      expect(find.text('节日氛围浓度'), findsOneWidget);
      expect(find.text('轻盈'), findsWidgets);
      expect(find.text('标准'), findsWidgets);
      expect(find.text('浓郁'), findsWidgets);
      expect(find.text('拂去当前积雪与冰霜'), findsOneWidget);

      // Tear down cleanly
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'FestiveOverlay and UpdateSheet render cleanly and support interactive actions',
    (tester) async {
      tester.view.devicePixelRatio = 2.0;
      tester.view.physicalSize = const Size(412 * 2.0, 915 * 2.0);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      final svc = UpdateService(
        platformUpdater: const _FakePlatformUpdater(),
        fetchTextOverride: (_) async => jsonEncode(jsonDecode(_sampleReleaseJson)),
      );
      final ctrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        updateService: svc,
        nowProvider: () => DateTime(2026, 12, 19),
      );
      addTearDown(ctrl.dispose);

      ctrl.appVersion = '1.0.4';
      ctrl.connectedPluginVersion = '1.0.4';
      final res = await tester.runAsync(() => ctrl.checkForUpdates(silent: false));
      expect(res, isNotNull);

      final effectCtrl = FestiveEffectController();
      addTearDown(effectCtrl.dispose);

      late BuildContext capturedCtx;
      await tester.pumpWidget(
        LiquidGlassScope(
          enabled: false,
          highQuality: false,
          child: MaterialApp(
            theme: FlClashTheme.buildTheme(
              brightness: Brightness.light,
              seedColor: ctrl.seedColor,
            ),
            builder: (context, child) => FlToastHost(child: child ?? const SizedBox.shrink()),
            home: Scaffold(
              body: Stack(
                children: [
                  Builder(
                    builder: (ctx) {
                      capturedCtx = ctx;
                      return const Center(child: Text('Host'));
                    },
                  ),
                  Positioned.fill(
                    child: FestiveOverlay(
                      holiday: ctrl.activeHoliday,
                      enabled: true,
                      accentGlowActive: false,
                      dockRect: const Rect.fromLTWH(20, 820, 372, 62),
                      controller: effectCtrl,
                      renderOptions: const FestiveRenderOptions(
                        seed: 20261219,
                        animate: true,
                        enableShader: false,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      effectCtrl.triggerBurst(normalizedOrigin: const Offset(0.5, 0.3), count: 24);
      effectCtrl.shakeDockSnow(normalizedX: 0.5, strength: 0.7);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(FestiveOverlay), findsOneWidget);

      // Open update sheet and verify dual-target comparison & controls
      showUpdateSheet(capturedCtx, controller: ctrl, result: res!);
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 90));
      }

      expect(find.text('发现新版本 v1.0.6'), findsOneWidget);
      expect(find.text('Android 客户端'), findsOneWidget);
      expect(find.text('Paper 服务端插件'), findsOneWidget);
      expect(find.text('浏览器下载 APK'), findsOneWidget);
      expect(find.text('复制插件 JAR 链接'), findsOneWidget);
      expect(find.text('忽略此版本提醒'), findsOneWidget);

      // Dismiss sheet & unmount cleanly so repeating festive ticker tears down
      await tester.ensureVisible(find.text('忽略此版本提醒'));
      await tester.pump();
      await tester.tap(find.text('忽略此版本提醒'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 90));
      }
      expect(ctrl.ignoredUpdateVersion, '1.0.6');

      FlToastHost.maybeOf(capturedCtx)?.dismiss();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
