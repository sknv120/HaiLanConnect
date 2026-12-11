import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hailan_connect/models/system_metrics.dart';
import 'package:hailan_connect/pages/console_page.dart';
import 'package:hailan_connect/services/bridge_controller.dart';
import 'package:hailan_connect/services/demo_bridge_client.dart';
import 'package:hailan_connect/services/tls_http_client.dart';
import 'package:hailan_connect/services/token_storage.dart';
import 'package:hailan_connect/theme/flclash_theme.dart';
import 'package:hailan_connect/widgets/fl_navigation_dock.dart';
import 'package:hailan_connect/widgets/fl_toast.dart';
import 'package:hailan_connect/widgets/liquid_glass.dart';
import 'package:hailan_connect/widgets/server_heatmap_card.dart';
import 'package:hailan_connect/widgets/tls_trust_sheet.dart';

Widget _wrapTestApp(Widget child) {
  return LiquidGlassScope(
    enabled: false,
    highQuality: false,
    child: MaterialApp(
      theme: FlClashTheme.buildTheme(
        brightness: Brightness.light,
        seedColor: FlClashTheme.presets.first.color,
      ),
      builder: (context, inner) => FlToastHost(
        child: inner ?? const SizedBox.shrink(),
      ),
      home: FlDockInsetScope(
        bottomInset: 96,
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ServerHeatmapCard switches cleanly between 7-day and live load views', (tester) async {
    final demo = DemoBridgeApiClient();
    final overview = demo.buildOverview();
    final history = demo.generateInitialHistory();

    await tester.pumpWidget(
      _wrapTestApp(
        SingleChildScrollView(
          child: ServerHeatmapCard(overview: overview, metricHistory: history),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('7日活跃'), findsOneWidget);
    expect(find.text('实时负载'), findsOneWidget);

    await tester.tap(find.text('实时负载'));
    await tester.pumpAndSettle();
    expect(find.text('实时负载'), findsOneWidget);
  });

  testWidgets('FlToastHost renders and dismisses top atomic pill toast', (tester) async {
    late BuildContext capturedCtx;
    await tester.pumpWidget(
      _wrapTestApp(
        Builder(
          builder: (ctx) {
            capturedCtx = ctx;
            return const Center(child: Text('Body'));
          },
        ),
      ),
    );

    FlToast.success(capturedCtx, '已连接测试节点');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('已连接测试节点'), findsOneWidget);

    FlToastHost.maybeOf(capturedCtx)?.dismiss();
    await tester.pumpAndSettle();
    expect(find.text('已连接测试节点'), findsNothing);
  });

  testWidgets('ConsolePage shows RBAC lock screen for viewer role', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = BridgeController(tokenStorage: InMemoryTokenStorage());
    addTearDown(controller.dispose);
    await controller.enterDemoMode(startTimers: false);
    controller.authInfo = const AuthInfo(tokenId: 'tv-readonly', role: AuthRole.viewer);

    await tester.pumpWidget(_wrapTestApp(ConsolePage(controller: controller)));
    await tester.pump();

    expect(find.text('控制台访问受限'), findsOneWidget);
    expect(find.textContaining('只读'), findsOneWidget);
  });

  testWidgets('showTlsTrustSheet renders TOFU fingerprint and MITM mismatch warning', (tester) async {
    late BuildContext capturedCtx;
    bool? trustedResult;

    await tester.pumpWidget(
      _wrapTestApp(
        Builder(
          builder: (ctx) {
            capturedCtx = ctx;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final fpNew = List.generate(32, (i) => (i + 1).toRadixString(16).padLeft(2, '0')).join(':').toUpperCase();
    final fpOld = List.generate(32, (i) => (i + 33).toRadixString(16).padLeft(2, '0')).join(':').toUpperCase();

    final future = showTlsTrustSheet(
      capturedCtx,
      challenge: UntrustedCertificateException(
        profileId: 'srv_1',
        host: 'mc.example.com',
        port: 25580,
        sha256Fingerprint: fpNew,
        expectedFingerprint: fpOld,
        subject: 'CN=HaiLanConnect',
        issuer: 'CN=HaiLanConnect',
        validUntil: DateTime(2036, 1, 1),
      ),
    ).then((v) => trustedResult = v);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('TLS 证书指纹已变更'), findsOneWidget);
    expect(find.text('确认更换并固定证书'), findsOneWidget);

    await tester.tap(find.text('确认更换并固定证书'));
    await tester.pumpAndSettle();
    await future;
    expect(trustedResult, isTrue);
  });
}
