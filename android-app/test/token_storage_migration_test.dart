import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hailan_connect/models/server_profile.dart';
import 'package:hailan_connect/services/bridge_controller.dart';
import 'package:hailan_connect/services/token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('migrates legacy plaintext token from SharedPreferences to TokenStorage and scrubs prefs', () async {
    const legacySecret = 'legacy-plaintext-secret-token-8888';
    SharedPreferences.setMockInitialValues({
      'lj_profiles_v1': jsonEncode([
        {
          'id': 'srv_legacy',
          'name': 'Old Server',
          'host': '10.0.0.2',
          'port': 25580,
          'token': legacySecret,
          'useTls': false,
        },
      ]),
      'lj_active_profile_v1': 'srv_legacy',
    });

    final tokenStore = InMemoryTokenStorage();
    final controller = BridgeController(tokenStorage: tokenStore);
    addTearDown(controller.dispose);

    await controller.initialize(autoConnect: false);

    // Token must be loaded into memory and written to secure storage
    expect(controller.profiles.length, 1);
    expect(controller.profiles.first.token, legacySecret);
    expect(await tokenStore.readToken('srv_legacy'), legacySecret);

    // SharedPreferences MUST have been scrubbed of the plaintext token
    final prefs = await SharedPreferences.getInstance();
    final storedRaw = prefs.getString('lj_profiles_v1') ?? '';
    expect(storedRaw, isNot(contains(legacySecret)));
    expect(storedRaw, isNot(contains('"token"')));
  });

  test('saveProfile writes token only to TokenStorage and deleteProfile removes it', () async {
    SharedPreferences.setMockInitialValues({});
    final tokenStore = InMemoryTokenStorage();
    final controller = BridgeController(tokenStorage: tokenStore);
    addTearDown(controller.dispose);

    await controller.initialize(autoConnect: false);

    const profile = ServerProfile(
      id: 'srv_new',
      name: 'TLS Node',
      host: 'mc.hailan.dev',
      port: 25580,
      token: 'secure-keystore-token-99999',
      useTls: true,
    );
    await controller.saveProfile(profile, selectAfterSave: true, connectAfterSave: false);

    expect(await tokenStore.readToken('srv_new'), 'secure-keystore-token-99999');
    final prefs = await SharedPreferences.getInstance();
    final storedRaw = prefs.getString('lj_profiles_v1') ?? '';
    expect(storedRaw, isNot(contains('secure-keystore-token-99999')));
    expect(storedRaw, contains('mc.hailan.dev'));

    await controller.deleteProfile('srv_new');
    expect(await tokenStore.readToken('srv_new'), isNull);
    expect(controller.profiles, isEmpty);
  });
}
