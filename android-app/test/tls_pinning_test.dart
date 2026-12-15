import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

import 'package:hailan_connect/models/server_profile.dart';
import 'package:hailan_connect/services/tls_http_client.dart';

Future<bool> _hasOpenSsl() async {
  try {
    final res = await Process.run('openssl', ['version']);
    return res.exitCode == 0;
  } catch (_) {
    return false;
  }
}

void main() {
  test('pinned SHA-256 fingerprint cannot be bypassed by a trusted CA root', () async {
    if (!await _hasOpenSsl()) {
      return;
    }

    final tmpDir = await Directory.systemTemp.createTemp('hailan_tls_pin_test_');
    addTearDown(() => tmpDir.delete(recursive: true));

    final keyPath = '${tmpDir.path}/key.pem';
    final certPath = '${tmpDir.path}/cert.pem';
    final gen = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'ec',
      '-pkeyopt',
      'ec_paramgen_curve:prime256v1',
      '-keyout',
      keyPath,
      '-out',
      certPath,
      '-days',
      '1',
      '-nodes',
      '-subj',
      '/CN=localhost',
      '-addext',
      'subjectAltName=DNS:localhost,IP:127.0.0.1',
    ]);
    expect(gen.exitCode, 0, reason: 'openssl failed: ${gen.stderr}');

    final serverCtx = SecurityContext()
      ..useCertificateChain(certPath)
      ..usePrivateKey(keyPath);
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      serverCtx,
    );
    addTearDown(() => server.close(force: true));

    server.listen((req) {
      req.response
        ..statusCode = HttpStatus.ok
        ..write('ok');
      req.response.close();
    });

    // Simulates a system CA store that explicitly trusts the server's certificate.
    final caTrustedCtx = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificates(certPath);

    Future<int> sendGet(HttpClient client) async {
      try {
        final req = await client.getUrl(Uri.parse('https://127.0.0.1:${server.port}/ping'));
        final resp = await req.close();
        await utf8.decodeStream(resp);
        return resp.statusCode;
      } finally {
        client.close(force: true);
      }
    }

    // 1. Unpinned profile with trusted CA succeeds directly (System CA mode).
    final unpinnedProfile = ServerProfile(
      id: 'srv_ca',
      name: 'CA Node',
      host: '127.0.0.1',
      port: server.port,
      token: 'test-token',
      useTls: true,
    );
    final caStatus = await sendGet(
      createPinnedHttpClient(unpinnedProfile, systemTrustContext: caTrustedCtx),
    );
    expect(caStatus, 200);

    // 2. Unpinned profile against untrusted root triggers TOFU challenge and captures exact SHA-256.
    UntrustedCertificateException? tofuChallenge;
    final untrustedClient = createPinnedHttpClient(
      unpinnedProfile,
      systemTrustContext: SecurityContext(withTrustedRoots: false),
      onUntrustedCert: (err) => tofuChallenge = err,
    );
    await expectLater(sendGet(untrustedClient), throwsA(isA<HandshakeException>()));
    expect(tofuChallenge, isNotNull);
    expect(tofuChallenge!.isMismatch, isFalse);
    final actualFp = tofuChallenge!.sha256Fingerprint;

    // 3. Pinned profile with a DIFFERENT fingerprint MUST reject even when caTrustedCtx trusts the cert!
    final wrongFp = List.filled(32, 'AA').join(':');
    expect(actualFp, isNot(equals(wrongFp)));
    UntrustedCertificateException? mismatchChallenge;
    final mismatchedProfile = unpinnedProfile.copyWith(certFingerprint: wrongFp);
    final mismatchedClient = createPinnedHttpClient(
      mismatchedProfile,
      systemTrustContext: caTrustedCtx,
      onUntrustedCert: (err) => mismatchChallenge = err,
    );
    await expectLater(sendGet(mismatchedClient), throwsA(isA<HandshakeException>()));
    expect(mismatchChallenge, isNotNull);
    expect(mismatchChallenge!.isMismatch, isTrue);
    expect(mismatchChallenge!.expectedFingerprint, wrongFp);
    expect(mismatchChallenge!.sha256Fingerprint, actualFp);

    // 4. Pinned profile with the EXACT matching fingerprint succeeds strictly via TOFU pin.
    final pinnedProfile = unpinnedProfile.copyWith(certFingerprint: actualFp);
    final pinnedStatus = await sendGet(
      createPinnedHttpClient(pinnedProfile, systemTrustContext: caTrustedCtx),
    );
    expect(pinnedStatus, 200);
  });
}
