import 'package:flutter/material.dart';

/// User-selectable visual density for seasonal holiday effects (configured in Settings).
enum FestiveIntensity {
  subtle('轻盈', '柔和点缀，极简留白'),
  balanced('标准', '层次均衡，推荐体验'),
  vivid('浓郁', '冰霜更浓，积雪更厚');

  final String label;
  final String description;
  const FestiveIntensity(this.label, this.description);

  static FestiveIntensity fromIndex(int index) =>
      values[index.clamp(0, values.length - 1)];

  double get frostOpacityScale => switch (this) {
        FestiveIntensity.subtle => 0.72,
        FestiveIntensity.balanced => 1.0,
        FestiveIntensity.vivid => 1.24,
      };

  double get frostSizeScale => switch (this) {
        FestiveIntensity.subtle => 0.84,
        FestiveIntensity.balanced => 1.0,
        FestiveIntensity.vivid => 1.18,
      };

  double get snowMaxHeight => switch (this) {
        FestiveIntensity.subtle => 10.0,
        FestiveIntensity.balanced => 15.0,
        FestiveIntensity.vivid => 20.0,
      };

  double get snowDepositScale => switch (this) {
        FestiveIntensity.subtle => 0.75,
        FestiveIntensity.balanced => 1.0,
        FestiveIntensity.vivid => 1.38,
      };

  int get farSnowCount => switch (this) {
        FestiveIntensity.subtle => 22,
        FestiveIntensity.balanced => 36,
        FestiveIntensity.vivid => 48,
      };

  int get midSnowCount => switch (this) {
        FestiveIntensity.subtle => 14,
        FestiveIntensity.balanced => 24,
        FestiveIntensity.vivid => 34,
      };

  int get nearSnowCount => switch (this) {
        FestiveIntensity.subtle => 4,
        FestiveIntensity.balanced => 7,
        FestiveIntensity.vivid => 10,
      };
}

enum FestiveKind {
  winterSnow,
  newYear,
  springFestival,
  dragonBoat,
  midAutumn,
  nationalDay,
  halloween,
}

class FestiveThemeInfo {
  final FestiveKind kind;
  final String name;
  final String shortLabel;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final Color secondaryGlowColor;
  final List<Color> particleColors;
  final List<String> greetings;

  const FestiveThemeInfo({
    required this.kind,
    required this.name,
    required this.shortLabel,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.secondaryGlowColor,
    required this.particleColors,
    required this.greetings,
  });

  String greetingForTap(int tapCount) {
    if (greetings.isEmpty) return name;
    return greetings[tapCount.abs() % greetings.length];
  }
}

/// Pure date-driven holiday resolver supporting both Gregorian and precomputed
/// Chinese lunar festival dates (2025–2035) with zero external dependencies.
abstract final class FestiveCalendar {
  // Exact Gregorian dates for Chinese New Year's Day (正月初一) across 2025–2035.
  static const Map<int, (int month, int day)> _springFestivalDay = {
    2025: (1, 29),
    2026: (2, 17),
    2027: (2, 6),
    2028: (1, 26),
    2029: (2, 13),
    2030: (2, 3),
    2031: (1, 23),
    2032: (2, 11),
    2033: (1, 31),
    2034: (2, 19),
    2035: (2, 8),
  };

  // Exact Gregorian dates for Dragon Boat Festival (农历五月初五) across 2025–2035.
  static const Map<int, (int month, int day)> _dragonBoatDay = {
    2025: (5, 31),
    2026: (6, 19),
    2027: (6, 9),
    2028: (5, 28),
    2029: (6, 16),
    2030: (6, 5),
    2031: (6, 24),
    2032: (6, 12),
    2033: (6, 1),
    2034: (6, 20),
    2035: (6, 10),
  };

  // Exact Gregorian dates for Mid-Autumn Festival (农历八月十五) across 2025–2035.
  static const Map<int, (int month, int day)> _midAutumnDay = {
    2025: (10, 6),
    2026: (9, 25),
    2027: (9, 15),
    2028: (10, 3),
    2029: (9, 22),
    2030: (9, 12),
    2031: (10, 1),
    2032: (9, 19),
    2033: (9, 8),
    2034: (9, 27),
    2035: (9, 16),
  };

  /// Returns the active seasonal festival for [date] (defaults to local `DateTime.now()`),
  /// or `null` on ordinary non-holiday days.
  static FestiveThemeInfo? resolve([DateTime? date]) {
    final now = date ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final m = today.month;
    final d = today.day;

    // 1. Chinese New Year (Eve to Lantern Festival: Day -1 .. +14)
    final cny = _dateFromTable(_springFestivalDay, today.year);
    if (cny != null) {
      final diff = today.difference(cny).inDays;
      if (diff >= -1 && diff <= 14) {
        final isLantern = diff == 14;
        return FestiveThemeInfo(
          kind: FestiveKind.springFestival,
          name: isLantern ? '元宵灯火' : '新春佳节',
          shortLabel: isLantern ? '元宵' : '新春',
          subtitle: isLantern ? '花灯如昼，喜乐团圆' : '岁启新章，万事顺意',
          icon: Icons.celebration_rounded,
          accentColor: const Color(0xFFDC2626),
          secondaryGlowColor: const Color(0xFFF59E0B),
          particleColors: const [
            Color(0xFFEF4444),
            Color(0xFFF59E0B),
            Color(0xFFFDE047),
            Color(0xFFFB7185),
          ],
          greetings: isLantern
              ? const [
                  '元宵喜乐，万家灯火照亮方块世界 🏮',
                  '花灯映月，愿服务器稳如 20.0 TPS ✨',
                  '良宵佳节，和伙伴们一起畅游吧 🎆',
                ]
              : const [
                  '新春大吉，祝你和玩家们新年快乐 🏮',
                  '恭贺新禧，新的一年满帧低延迟零宕机 🧧',
                  '烟火贺岁，愿你的服务器人气长虹 🎆',
                ],
        );
      }
    }

    // 2. New Year's Day (Dec 31 – Jan 3)
    if ((m == 12 && d == 31) || (m == 1 && d <= 3)) {
      return const FestiveThemeInfo(
        kind: FestiveKind.newYear,
        name: '元旦迎新',
        shortLabel: '新年',
        subtitle: '辞旧迎新，星火璀璨',
        icon: Icons.auto_awesome_rounded,
        accentColor: Color(0xFFD97706),
        secondaryGlowColor: Color(0xFF38BDF8),
        particleColors: [
          Color(0xFFFBBF24),
          Color(0xFF38BDF8),
          Color(0xFFFB7185),
          Color(0xFFA78BFA),
        ],
        greetings: [
          '新年快乐，愿新的一年 TPS 稳稳 20.0 🎆',
          '星河辞岁，服务器与运维一切顺遂 ✨',
          '跨年狂欢，长按主页卡片再放一场烟花 🎇',
        ],
      );
    }

    // 3. Winter Solstice & Christmas Season (Dec 18 – Dec 27)
    if (m == 12 && d >= 18 && d <= 27) {
      final isSolstice = d == 21 || d == 22;
      final isChristmas = d >= 24 && d <= 26;
      return FestiveThemeInfo(
        kind: FestiveKind.winterSnow,
        name: isChristmas ? '冬日圣诞' : (isSolstice ? '冬至瑞雪' : '冬日飘雪'),
        shortLabel: isChristmas ? '圣诞' : (isSolstice ? '冬至' : '冬雪'),
        subtitle: isChristmas
            ? '瑞雪星光，冬夜温暖常伴'
            : (isSolstice ? '冬至阳生，岁寒常暖' : '雪落轻盈，静享冬日氛围'),
        icon: Icons.ac_unit_rounded,
        accentColor: const Color(0xFF0284C7),
        secondaryGlowColor: const Color(0xFF7DD3FC),
        particleColors: const [
          Color(0xFFFFFFFF),
          Color(0xFFBAE6FD),
          Color(0xFF7DD3FC),
          Color(0xFFE0F2FE),
        ],
        greetings: isChristmas
            ? const [
                '圣诞快乐，愿漫天飞雪带来好运与满载 ❄️',
                '冬夜星光，愿服务器整晚丝滑在线 🎄',
                '平安喜乐，划过屏幕边角可融化冰霜 ☃️',
              ]
            : isSolstice
                ? const [
                    '冬至安康，记得添衣保暖 ❄️',
                    '瑞雪兆丰年，服务器稳跑 20.0 TPS ☃️',
                    '长夜将尽，方块世界灯火常明 ✨',
                  ]
                : const [
                    '冬日飘雪，愿服务器始终稳如 20.0 TPS ❄️',
                    '岁末微雪，低延迟满帧陪伴每一刻 ✨',
                    '划过边角可融霜，拂过底栏可扫雪 ☃️',
                  ],
      );
    }

    // 4. Mid-Autumn Festival (Day -1 .. +1; check before National Day when overlapping)
    final midAutumn = _dateFromTable(_midAutumnDay, today.year);
    if (midAutumn != null && today.difference(midAutumn).inDays.abs() <= 1) {
      return const FestiveThemeInfo(
        kind: FestiveKind.midAutumn,
        name: '中秋明月',
        shortLabel: '中秋',
        subtitle: '清辉满月，天灯寄愿',
        icon: Icons.nightlight_round,
        accentColor: Color(0xFFB45309),
        secondaryGlowColor: Color(0xFFFDE68A),
        particleColors: [
          Color(0xFFFDE68A),
          Color(0xFFFBBF24),
          Color(0xFFF59E0B),
          Color(0xFFFEF3C7),
        ],
        greetings: [
          '中秋快乐，月圆人安，服务器稳稳在线 🌕',
          '一轮明月映方块，天灯伴你度良宵 🏮',
          '但愿人长久，低延迟常相伴 ✨',
        ],
      );
    }

    // 5. National Day Holiday (Oct 1 – Oct 7)
    if (m == 10 && d >= 1 && d <= 7) {
      return const FestiveThemeInfo(
        kind: FestiveKind.nationalDay,
        name: '欢度国庆',
        shortLabel: '国庆',
        subtitle: '金秋同庆，烟火生辉',
        icon: Icons.festival_rounded,
        accentColor: Color(0xFFE11D48),
        secondaryGlowColor: Color(0xFFF59E0B),
        particleColors: [
          Color(0xFFF43F5E),
          Color(0xFFF59E0B),
          Color(0xFFFDE047),
          Color(0xFFFB923C),
        ],
        greetings: [
          '国庆快乐，假期高峰服内依旧丝滑 🎆',
          '金秋十月，祝你假期愉快万事顺心 ✨',
          '盛世华诞，点亮礼花共庆佳节 🎉',
        ],
      );
    }

    // 6. Dragon Boat Festival (Day -1 .. +1)
    final dragonBoat = _dateFromTable(_dragonBoatDay, today.year);
    if (dragonBoat != null && today.difference(dragonBoat).inDays.abs() <= 1) {
      return const FestiveThemeInfo(
        kind: FestiveKind.dragonBoat,
        name: '端午安康',
        shortLabel: '端午',
        subtitle: '粽叶清风，仲夏安澜',
        icon: Icons.eco_rounded,
        accentColor: Color(0xFF059669),
        secondaryGlowColor: Color(0xFF34D399),
        particleColors: [
          Color(0xFF10B981),
          Color(0xFF34D399),
          Color(0xFF6EE7B7),
          Color(0xFFA7F3D0),
        ],
        greetings: [
          '端午安康，愿清风与好心情常伴 🌿',
          '仲夏艾香，服务器全天清凉稳跑 ✨',
          '粽情端午，祝你和伙伴们假日开心 🍃',
        ],
      );
    }

    // 7. Halloween (Oct 29 – Nov 1)
    if ((m == 10 && d >= 29) || (m == 11 && d == 1)) {
      return const FestiveThemeInfo(
        kind: FestiveKind.halloween,
        name: '万圣星夜',
        shortLabel: '万圣',
        subtitle: '幽光星屑，奇趣之夜',
        icon: Icons.auto_fix_high_rounded,
        accentColor: Color(0xFF7C3AED),
        secondaryGlowColor: Color(0xFFF97316),
        particleColors: [
          Color(0xFFA78BFA),
          Color(0xFFF97316),
          Color(0xFFC084FC),
          Color(0xFFFBBF24),
        ],
        greetings: [
          '万圣夜奇遇开启，小心苦力怕敲门 🎃',
          '星夜微光，今晚也要守护好主城 ✨',
          '不给糖就发粒子，长按主页卡片再撒一把星尘 🪄',
        ],
      );
    }

    return null;
  }

  static DateTime? _dateFromTable(Map<int, (int, int)> table, int year) {
    final entry = table[year];
    if (entry == null) return null;
    return DateTime(year, entry.$1, entry.$2);
  }
}
