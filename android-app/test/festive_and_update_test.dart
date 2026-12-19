import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hailan_connect/services/bridge_controller.dart';
import 'package:hailan_connect/services/festive_service.dart';
import 'package:hailan_connect/services/token_storage.dart';
import 'package:hailan_connect/services/update_service.dart';
import 'package:hailan_connect/theme/flclash_theme.dart';
import 'package:hailan_connect/widgets/festive_overlay.dart';
import 'package:hailan_connect/widgets/fl_toast.dart';
import 'package:hailan_connect/widgets/liquid_glass.dart';
import 'package:hailan_connect/widgets/update_sheet.dart';

const _sampleReleaseJson = '''
{
  "tag_name": "v1.0.5",
  "name": "HaiLanConnect v1.0.5",
  "body": "## 更新内容\\n- 新增节日氛围与互动彩蛋\\n- 新增应用内检查更新与安装",
  "html_url": "https://github.com/sknv120/HaiLanConnect/releases/tag/v1.0.5",
  "published_at": "2026-12-19T12:00:00Z",
  "prerelease": false,
  "assets": [
    {
      "name": "HaiLanConnect-Android-release.apk",
      "browser_download_url": "https://github.com/sknv120/HaiLanConnect/releases/download/v1.0.5/HaiLanConnect-Android-release.apk",
      "size": 60700000
    },
    {
      "name": "HaiLanConnect-1.0.5.jar",
      "browser_download_url": "https://github.com/sknv120/HaiLanConnect/releases/download/v1.0.5/HaiLanConnect-1.0.5.jar",
      "size": 3500000
    }
  ]
}
''';

class _FakePlatformUpdater extends PlatformUpdater {
  const _FakePlatformUpdater();

  @override
  Future<({String versionName, int versionCode})?> getAppVersion() async =>
      (versionName: '1.0.3', versionCode: 6);

  @override
  Future<String?> getUpdateCacheDir() async => null;

  @override
  Future<bool> openUrl(String url) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FestiveCalendar', () {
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

    test('holiday accent override applies only during active holidays without altering saved color', () async {
      SharedPreferences.setMockInitialValues({});
      final holidayCtrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        nowProvider: () => DateTime(2026, 12, 19),
      );
      addTearDown(holidayCtrl.dispose);

      await holidayCtrl.initialize(autoConnect: false);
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

      // On an ordinary date, festive accent must remain inactive even if persisted true
      final normalCtrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        nowProvider: () => DateTime(2026, 4, 15),
      );
      addTearDown(normalCtrl.dispose);
      await normalCtrl.initialize(autoConnect: false);
      await normalCtrl.setFestiveAccentEnabled(true);
      expect(normalCtrl.activeHoliday, isNull);
      expect(normalCtrl.isFestiveAccentApplied, isFalse);
    });
  });

  group('UpdateService & BridgeController update lifecycle', () {
    test('compareSemVer handles prefixes, build numbers, multi-digit versions, and prereleases', () {
      expect(compareSemVer('v1.0.4', '1.0.3'), greaterThan(0));
      expect(compareSemVer('1.0.3+6', 'v1.0.3'), equals(0));
      expect(compareSemVer('1.10.0', '1.2.9'), greaterThan(0));
      expect(compareSemVer('1.0.4', '1.0.4-beta.1'), greaterThan(0));
      expect(compareSemVer('1.0.4-beta.2', '1.0.4-beta.1'), greaterThan(0));
      expect(compareSemVer('1.0.2', '1.0.3'), lessThan(0));
    });

    test('parses GitHub Release JSON, builds mirror URLs, and respects ignored version', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = UpdateService(
        fetchTextOverride: (_) async => _sampleReleaseJson,
      );
      final ctrl = BridgeController(
        tokenStorage: InMemoryTokenStorage(),
        updateService: svc,
        nowProvider: () => DateTime(2026, 4, 15),
      );
      addTearDown(ctrl.dispose);

      await ctrl.initialize(autoConnect: false);
      ctrl.appVersion = '1.0.3';
      ctrl.connectedPluginVersion = '1.0.2';

      final res = await ctrl.checkForUpdates(silent: true);
      expect(res, isNotNull);
      expect(res!.release.version, '1.0.5');
      expect(res.hasAppUpdate, isTrue);
      expect(res.hasPluginUpdate, isTrue);
      expect(res.release.apkAsset?.name, 'HaiLanConnect-Android-release.apk');
      expect(res.release.jarAsset?.name, 'HaiLanConnect-1.0.5.jar');
      expect(ctrl.hasVisibleUpdateBanner, isTrue);

      final mirrored = UpdateService.buildDownloadUrl(
        res.release.apkAsset!.downloadUrl,
        useMirror: true,
      );
      expect(mirrored, startsWith(UpdateService.defaultMirrorPrefix));

      await ctrl.ignoreUpdateVersion('1.0.5');
      expect(ctrl.hasVisibleUpdateBanner, isFalse);
    });
  });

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

      ctrl.appVersion = '1.0.3';
      ctrl.connectedPluginVersion = '1.0.3';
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
                      controller: effectCtrl,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      effectCtrl.triggerBurst(normalizedOrigin: const Offset(0.5, 0.3), count: 24);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(FestiveOverlay), findsOneWidget);

      // Open update sheet and verify dual-target comparison & controls
      showUpdateSheet(capturedCtx, controller: ctrl, result: res!);
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 90));
      }

      expect(find.text('发现新版本 v1.0.5'), findsOneWidget);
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
      expect(ctrl.ignoredUpdateVersion, '1.0.5');

      FlToastHost.maybeOf(capturedCtx)?.dismiss();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
