class EconomyStatus {
  final bool available;
  final String provider;
  final String currencySingular;
  final String currencyPlural;

  const EconomyStatus({
    required this.available,
    required this.provider,
    required this.currencySingular,
    required this.currencyPlural,
  });

  factory EconomyStatus.fromJson(Map<String, dynamic> json) {
    return EconomyStatus(
      available: json['available'] == true,
      provider: (json['provider'] ?? '').toString(),
      currencySingular: (json['currencySingular'] ?? '').toString(),
      currencyPlural: (json['currencyPlural'] ?? '').toString(),
    );
  }
}

class EconomyRankEntry {
  final int rank;
  final String uuid;
  final String name;
  final bool online;
  final double balance;
  final String formatted;

  const EconomyRankEntry({
    required this.rank,
    required this.uuid,
    required this.name,
    required this.online,
    required this.balance,
    required this.formatted,
  });

  factory EconomyRankEntry.fromJson(Map<String, dynamic> json) {
    return EconomyRankEntry(
      rank: (json['rank'] is num) ? (json['rank'] as num).toInt() : 0,
      uuid: (json['uuid'] ?? '').toString(),
      name: (json['name'] ?? 'Unknown').toString(),
      online: json['online'] == true,
      balance: (json['balance'] is num) ? (json['balance'] as num).toDouble() : 0.0,
      formatted: (json['formatted'] ?? '').toString(),
    );
  }
}

class EconomyTopResponse {
  final EconomyStatus status;
  final List<EconomyRankEntry> entries;

  const EconomyTopResponse({
    required this.status,
    required this.entries,
  });

  factory EconomyTopResponse.fromJson(Map<String, dynamic> json) {
    final statusMap = json['status'] is Map
        ? Map<String, dynamic>.from(json['status'] as Map)
        : const <String, dynamic>{};
    final listRaw = json['entries'] as List? ?? const [];
    return EconomyTopResponse(
      status: EconomyStatus.fromJson(statusMap),
      entries: listRaw
          .whereType<Map>()
          .map((e) => EconomyRankEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}
