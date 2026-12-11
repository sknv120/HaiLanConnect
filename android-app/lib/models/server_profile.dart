class ServerProfile {
  final String id;
  final String name;
  final String host;
  final int port;
  final String token;
  final bool useTls;

  const ServerProfile({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.token,
    this.useTls = false,
  });

  String get httpBaseUrl => '${useTls ? 'https' : 'http'}://$host:$port';

  Uri get wsUri => Uri(
        scheme: useTls ? 'wss' : 'ws',
        host: host,
        port: port,
        path: '/ws',
      );

  String get endpointLabel => '$host:$port';

  /// Parses flexible host input (e.g. `1.2.3.4`, `mc.example.com`,
  /// `https://mc.example.com`, `1.2.3.4:25580`) into normalized `(host, port, useTls)`.
  static ({String host, int port, bool useTls}) parseEndpoint(
    String rawHost,
    String rawPort, {
    bool fallbackTls = false,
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
  }) {
    return ServerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      token: token ?? this.token,
      useTls: useTls ?? this.useTls,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'token': token,
        'useTls': useTls,
      };

  factory ServerProfile.fromJson(Map<String, dynamic> json) {
    return ServerProfile(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Paper Server').toString(),
      host: (json['host'] ?? '').toString(),
      port: (json['port'] is int)
          ? json['port'] as int
          : int.tryParse((json['port'] ?? '25580').toString()) ?? 25580,
      token: (json['token'] ?? '').toString(),
      useTls: json['useTls'] == true,
    );
  }
}
