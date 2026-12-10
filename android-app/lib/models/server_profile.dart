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
        queryParameters: {'token': token},
      );

  String get endpointLabel => '$host:$port';

  String toShareUri() {
    return Uri(
      scheme: 'hailan',
      host: 'connect',
      queryParameters: {
        'host': host,
        'port': port.toString(),
        'token': token,
        'name': name,
        if (useTls) 'tls': 'true',
      },
    ).toString();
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

  static ServerProfile? tryParseUri(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final uri = Uri.parse(trimmed);
      final scheme = uri.scheme.toLowerCase();
      if (scheme != 'hailan' && scheme != 'lianjie') return null;
      final host = (uri.queryParameters['host'] ?? '').trim();
      final token = (uri.queryParameters['token'] ?? '').trim();
      final port = int.tryParse(uri.queryParameters['port'] ?? '25580') ?? 25580;
      final name = (uri.queryParameters['name'] ?? '').trim();
      final tlsRaw = (uri.queryParameters['tls'] ?? 'false').toLowerCase();
      if (host.isEmpty || token.isEmpty) return null;
      return ServerProfile(
        id: 'srv_${DateTime.now().millisecondsSinceEpoch}',
        name: name.isEmpty ? host : name,
        host: host,
        port: port.clamp(1, 65535),
        token: token,
        useTls: tlsRaw == 'true' || tlsRaw == '1',
      );
    } catch (_) {
      return null;
    }
  }
}
