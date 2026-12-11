import 'package:flutter_test/flutter_test.dart';
import 'package:hailan_connect/models/server_profile.dart';

void main() {
  group('ServerProfile endpoint parsing & security invariants', () {
    test('defaults to TLS enabled and parses plain host + port', () {
      final parsed = ServerProfile.parseEndpoint('mc.example.com', '25580');
      expect(parsed.host, 'mc.example.com');
      expect(parsed.port, 25580);
      expect(parsed.useTls, isTrue);
    });

    test('parses explicit http/https/ws/wss schemes and inline ports', () {
      final httpEp = ServerProfile.parseEndpoint('http://192.168.1.5:25590/ws', '');
      expect(httpEp.host, '192.168.1.5');
      expect(httpEp.port, 25590);
      expect(httpEp.useTls, isFalse);

      final httpsEp = ServerProfile.parseEndpoint('https://panel.mc.cn:8443/api', '25580');
      expect(httpsEp.host, 'panel.mc.cn');
      expect(httpsEp.port, 8443);
      expect(httpsEp.useTls, isTrue);

      final ipv6Ep = ServerProfile.parseEndpoint('[2001:db8::1]:26000', '');
      expect(ipv6Ep.host, '2001:db8::1');
      expect(ipv6Ep.port, 26000);
      expect(ipv6Ep.useTls, isTrue);
    });

    test('wsUri never leaks auth token into URL query parameters', () {
      const profile = ServerProfile(
        id: 'srv_1',
        name: 'Main',
        host: 'mc.example.com',
        port: 25580,
        token: 'super-secret-token-9999',
        useTls: true,
      );
      expect(profile.wsUri.scheme, 'wss');
      expect(profile.wsUri.queryParameters, isEmpty);
      expect(profile.wsUri.toString(), isNot(contains('super-secret-token')));
      expect(profile.wsUri.toString(), isNot(contains('token=')));
    });

    test('toMetadataJson never includes secret token', () {
      const profile = ServerProfile(
        id: 'srv_1',
        name: 'Main',
        host: '1.2.3.4',
        port: 25580,
        token: 'never-persist-in-prefs',
        useTls: true,
        certFingerprint:
            'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99',
      );
      final meta = profile.toMetadataJson();
      expect(meta.containsKey('token'), isFalse);
      expect(meta.values.join(','), isNot(contains('never-persist-in-prefs')));
      expect(meta['useTls'], isTrue);
      expect(meta['certFingerprint'], profile.certFingerprint);
    });

    test('normalizeFingerprint canonicalizes valid SHA-256 and rejects invalid input', () {
      final raw = List.generate(32, (i) => i.toRadixString(16).padLeft(2, '0')).join();
      final norm = ServerProfile.normalizeFingerprint(raw);
      expect(norm, isNotNull);
      expect(norm!.split(':').length, 32);
      expect(norm, startsWith('00:01:02:03'));

      expect(ServerProfile.normalizeFingerprint('too-short'), isNull);
      expect(ServerProfile.normalizeFingerprint(''), isNull);
      expect(ServerProfile.normalizeFingerprint(null), isNull);
    });
  });
}
