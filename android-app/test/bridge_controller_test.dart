import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hailan_connect/models/server_profile.dart';
import 'package:hailan_connect/models/system_metrics.dart';
import 'package:hailan_connect/services/api_client.dart';
import 'package:hailan_connect/services/bridge_controller.dart';
import 'package:hailan_connect/services/token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Demo mode populates full telemetry, supports commands, and resets cleanly on exit', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = BridgeController(tokenStorage: InMemoryTokenStorage());
    addTearDown(controller.dispose);

    await controller.enterDemoMode(startTimers: false);

    expect(controller.isDemoMode, isTrue);
    expect(controller.isConnected, isTrue);
    expect(controller.currentRole, AuthRole.admin);
    expect(controller.overview?.heatmap?.weekly.length, 84);
    expect(controller.playersOverview?.online.length, 8);
    expect(controller.luckPermsGroups.length, 6);
    expect(controller.economyTop?.entries, isNotEmpty);

    final logCountBefore = controller.consoleLogs.length;
    final ack = await controller.sendConsoleCommand('tps');
    expect(ack, isNotEmpty);
    expect(controller.consoleLogs.length, greaterThan(logCountBefore));

    controller.exitDemoMode();
    expect(controller.isDemoMode, isFalse);
    expect(controller.isConnected, isFalse);
    expect(controller.overview, isNull);
  });

  test('RBAC blocks console command for non-admin role and certificate pinning updates profile', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = BridgeController(tokenStorage: InMemoryTokenStorage());
    addTearDown(controller.dispose);

    const profile = ServerProfile(
      id: 'srv_pin',
      name: 'Pin Test',
      host: '1.2.3.4',
      port: 25580,
      token: 'viewer-token-123456',
      useTls: true,
    );
    await controller.saveProfile(profile, selectAfterSave: true, connectAfterSave: false);

    final fp = List.generate(32, (i) => (i + 1).toRadixString(16).padLeft(2, '0')).join(':').toUpperCase();
    await controller.pinCertificateForProfile('srv_pin', fp);
    expect(controller.activeProfile?.certFingerprint, fp);

    await controller.clearPinnedCertificate('srv_pin');
    expect(controller.activeProfile?.certFingerprint, isNull);

    controller.authInfo = const AuthInfo(tokenId: 'tv', role: AuthRole.viewer);
    expect(controller.canReadConsole, isFalse);
    expect(controller.canModeratePlayers, isFalse);
    expect(
      () => controller.sendConsoleCommand('stop'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 403)),
    );
  });
}
