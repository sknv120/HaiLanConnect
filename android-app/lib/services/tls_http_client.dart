import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/io_client.dart';

import '../models/server_profile.dart';

/// Raised when a TLS server presents a self-signed or unrecognized certificate
/// whose SHA-256 fingerprint does not match the pinned fingerprint (TOFU flow).
class UntrustedCertificateException implements Exception {
  final String profileId;
  final String host;
  final int port;
  final String sha256Fingerprint;
  final String? expectedFingerprint;
  final String subject;
  final String issuer;
  final DateTime validUntil;

  const UntrustedCertificateException({
    required this.profileId,
    required this.host,
    required this.port,
    required this.sha256Fingerprint,
    this.expectedFingerprint,
    required this.subject,
    required this.issuer,
    required this.validUntil,
  });

  bool get isMismatch =>
      expectedFingerprint != null && expectedFingerprint!.isNotEmpty;

  @override
  String toString() {
    if (isMismatch) {
      return '安全警告：服务器 $host:$port 的 TLS 证书指纹已变更，请核实后再决定是否信任';
    }
    return '首次连接 $host:$port 需要核对并信任服务器 TLS 证书指纹';
  }
}

/// Computes uppercase colon-separated SHA-256 hex digest matching Java `TlsContextFactory`.
String computeCertSha256Fingerprint(X509Certificate cert) {
  final digest = sha256.convert(cert.der);
  final bytes = digest.bytes;
  final buf = StringBuffer();
  for (int i = 0; i < bytes.length; i++) {
    if (i > 0) buf.write(':');
    buf.write(bytes[i].toRadixString(16).padLeft(2, '0').toUpperCase());
  }
  return buf.toString();
}

/// Creates a `dart:io` [HttpClient] with strict separation between two trust modes:
///
/// 1. **Pinned TOFU mode** (`profile.certFingerprint` is set):
///    Uses an empty [SecurityContext] (`withTrustedRoots: false`) so *every* TLS
///    handshake—even against certificates signed by a system-trusted CA—is forced
///    through `badCertificateCallback` and accepted **only** when its leaf SHA-256
///    fingerprint matches [profile.certFingerprint].
/// 2. **System CA + First-Use TOFU mode** (`profile.certFingerprint` is empty):
///    Uses the platform's trusted root store (or [systemTrustContext] in tests)
///    so valid CA-signed certificates (e.g. Let's Encrypt / reverse proxy) succeed
///    directly, while self-signed/unknown certificates are rejected and surfaced
///    via [onUntrustedCert] for interactive TOFU pinning.
HttpClient createPinnedHttpClient(
  ServerProfile profile, {
  Duration timeout = const Duration(seconds: 12),
  void Function(UntrustedCertificateException)? onUntrustedCert,
  SecurityContext? systemTrustContext,
}) {
  final expected = ServerProfile.normalizeFingerprint(profile.certFingerprint);
  final HttpClient client = expected != null
      ? HttpClient(context: SecurityContext(withTrustedRoots: false))
      : HttpClient(context: systemTrustContext);
  client.connectionTimeout = timeout;

  client.badCertificateCallback = (X509Certificate cert, String host, int port) {
    final actual = computeCertSha256Fingerprint(cert);
    if (expected != null && actual == expected) {
      return true;
    }
    onUntrustedCert?.call(
      UntrustedCertificateException(
        profileId: profile.id,
        host: profile.host,
        port: profile.port,
        sha256Fingerprint: actual,
        expectedFingerprint: expected,
        subject: cert.subject,
        issuer: cert.issuer,
        validUntil: cert.endValidity,
      ),
    );
    return false;
  };

  return client;
}

IOClient createPinnedIoClient(
  ServerProfile profile, {
  Duration timeout = const Duration(seconds: 12),
  void Function(UntrustedCertificateException)? onUntrustedCert,
  SecurityContext? systemTrustContext,
}) {
  return IOClient(
    createPinnedHttpClient(
      profile,
      timeout: timeout,
      onUntrustedCert: onUntrustedCert,
      systemTrustContext: systemTrustContext,
    ),
  );
}
