class ConsoleLogEntry {
  final int id;
  final int timestampMs;
  final String level;
  final String logger;
  final String thread;
  final String message;

  const ConsoleLogEntry({
    required this.id,
    required this.timestampMs,
    required this.level,
    required this.logger,
    required this.thread,
    required this.message,
  });

  String get formattedTime {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  factory ConsoleLogEntry.fromJson(Map<String, dynamic> json) {
    return ConsoleLogEntry(
      id: (json['id'] is num) ? (json['id'] as num).toInt() : 0,
      timestampMs: (json['timestampMs'] is num)
          ? (json['timestampMs'] as num).toInt()
          : DateTime.now().millisecondsSinceEpoch,
      level: (json['level'] ?? 'INFO').toString().toUpperCase(),
      logger: (json['logger'] ?? 'Server').toString(),
      thread: (json['thread'] ?? 'main').toString(),
      message: (json['message'] ?? '').toString(),
    );
  }
}
