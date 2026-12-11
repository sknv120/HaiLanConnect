class ServerProfile {
  final String id;
  final String name;
  final String host;
  final int port;
  final String token;
  final bool useTls;
  final String? certFingerprint;

  const ServerProfile({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.token,
    this.useTls = true,
    this.certFingerprint,
  });

  String get httpBaseUrl => '${useTls ? 'https' : 'http'}://$host:$port';

  Uri get wsUri => Uri(
        scheme: useTls ? 'wss' : 'ws',
        host: host,
        port: port,
        path: '/ws',
      );

  String get endpointLabel => '$host:$port';

  bool get hasPinnedCert =>
      certFingerprint != null && certFingerprint!.trim().isNotEmpty;

  /// Normalizes a SHA-256 hex fingerprint into uppercase colon-separated pairs
  /// (`AA:BB:CC:...`, 32 bytes). Returns `null` if input is empty or malformed.
  static String? normalizeFingerprint(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();
    if (cleaned.length != 64) return null;
    final buf = StringBuffer();
    for (int i = 0; i < 64; i += 2) {
      if (i > 0) buf.write(':');
      buf.write(cleaned.substring(i, i + 2));
    }
    return buf.toString();
  }

  /// Parses flexible host input (e.g. `1.2.3.4`, `mc.example.com`,
  /// `https://mc.example.com`, `http://192.168.1.5:25580`) into normalized `(host, port, useTls)`.
  static ({String host, int port, bool useTls}) parseEndpoint(
    String rawHost,
    String rawPort, {
    bool fallbackTls = true,
  }) {
    var text = rawHost.trim();
    var useTls = fallbackTls;
    final rawPortTrim = rawPort.trim();
    int? parsedPort = int.tryParse(rawPortTrim);
    final isDefaultPort = rawPortTrim.isEmpty || rawPortTrim == '25580';

    final lower = text.toLowerCase();
    if (lower.startsWith('https://')) {
      useTls = true;
      text = text.substring(8);
    } else if (lower.startsWith('http://')) {
      useTls = false;
      text = text.substring(7);
    } else if (lower.startsWith('wss://')) {
      useTls = true;
      text = text.substring(6);
    } else if (lower.startsWith('ws://')) {
      useTls = false;
      text = text.substring(5);
    }

    // Strip any trailing path
    final slash = text.indexOf('/');
    if (slash >= 0) {
      text = text.substring(0, slash);
    }

    // Extract inline `:port` when not an IPv6 bracketed literal
    if (text.startsWith('[')) {
      final close = text.indexOf(']');
      if (close > 0) {
        final after = text.substring(close + 1);
        text = text.substring(1, close);
        if (after.startsWith(':')) {
          final inlinePort = int.tryParse(after.substring(1));
          if (inlinePort != null && inlinePort >= 1 && inlinePort <= 65535 && isDefaultPort) {
            parsedPort = inlinePort;
          }
        }
      }
    } else {
      final colon = text.lastIndexOf(':');
      if (colon > 0 && text.indexOf(':') == colon) {
        final maybePort = int.tryParse(text.substring(colon + 1));
        if (maybePort != null && maybePort >= 1 && maybePort <= 65535) {
          if (isDefaultPort) {
            parsedPort = maybePort;
          }
          text = text.substring(0, colon);
        }
      }
    }

    final finalPort = (parsedPort ?? 25580).clamp(1, 65535);
    return (host: text.trim(), port: finalPort, useTls: useTls);
  }

  ServerProfile copyWith({
    String? id,
    String? name,
    String? host,
    int? port,
    String? token,
    bool? useTls,
    String? certFingerprint,
    bool clearCertFingerprint = false,
  }) {
    return ServerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      token: token ?? this.token,
      useTls: useTls ?? this.useTls,
      certFingerprint: clearCertFingerprint
          ? null
          : (certFingerprint ?? this.certFingerprint),
    );
  }

  /// Non-secret metadata persisted in SharedPreferences. NEVER contains `token`!
  Map<String, dynamic> toMetadataJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'useTls': useTls,
        if (certFingerprint != null && certFingerprint!.isNotEmpty)
          'certFingerprint': certFingerprint,
      };

  factory ServerProfile.fromJson(
    Map<String, dynamic> json, {
    String? tokenOverride,
  }) {
    final rawFp = json['certFingerprint']?.toString();
    return ServerProfile(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Paper Server').toString(),
      host: (json['host'] ?? '').toString(),
      port: (json['port'] is int)
          ? json['port'] as int
          : int.tryParse((json['port'] ?? '25580').toString()) ?? 25580,
      token: tokenOverride ?? (json['token'] ?? '').toString(),
      useTls: json['useTls'] == null ? true : json['useTls'] == true,
      certFingerprint: normalizeFingerprint(rawFp),
    );
  }
}
