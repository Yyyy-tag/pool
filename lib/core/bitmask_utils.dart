/// Bitmask & range helpers for Zhengfang JWGLXT v9.
class ZhengfangBitmask {
  /// Converts 1-based week numbers (e.g. [1, 2, 3]) to Zhengfang `zcd` bitmask.
  /// Week 1 -> 1 (2^0), Week 2 -> 2 (2^1), Week w -> 1 << (w - 1).
  static int weeksToBitmask(Iterable<int> weeks) {
    int mask = 0;
    for (final w in weeks) {
      if (w >= 1 && w <= 30) {
        mask |= (1 << (w - 1));
      }
    }
    return mask;
  }

  /// Converts 1-based period numbers (e.g. [1, 2]) to Zhengfang `jcd` bitmask.
  /// Period 1 -> 1, Period 2 -> 2, Period 1+2 -> 3, Period 3+4 -> 12.
  static int periodsToBitmask(Iterable<int> periods) {
    int mask = 0;
    for (final p in periods) {
      if (p >= 1 && p <= 16) {
        mask |= (1 << (p - 1));
      }
    }
    return mask;
  }

  /// Parses Zhengfang week string like:
  /// "1-16周", "1-16周(单)", "2-14周(双)", "1-4周,7-12周,15周"
  /// into a sorted set of active week numbers.
  static Set<int> parseWeeksText(String raw) {
    final result = <int>{};
    if (raw.trim().isEmpty) return result;

    final segments = raw.split(RegExp(r'[,，、;；]'));
    for (final segment in segments) {
      final s = segment.trim();
      if (s.isEmpty) continue;

      final isOdd = s.contains('单');
      final isEven = s.contains('双');

      final rangeMatch = RegExp(r'(\d+)\s*[-~至]\s*(\d+)').firstMatch(s);
      if (rangeMatch != null) {
        final start = int.tryParse(rangeMatch.group(1)!) ?? 1;
        final end = int.tryParse(rangeMatch.group(2)!) ?? start;
        for (int w = start; w <= end; w++) {
          if (isOdd && w.isEven) continue;
          if (isEven && w.isOdd) continue;
          result.add(w);
        }
        continue;
      }

      final singleMatch = RegExp(r'(\d+)').firstMatch(s);
      if (singleMatch != null) {
        final w = int.tryParse(singleMatch.group(1)!);
        if (w != null) result.add(w);
      }
    }
    return result;
  }

  /// Parses Zhengfang period string `jcs` like "1-2", "3-4节", "5" -> (start, end).
  static ({int start, int end}) parsePeriodRange(String raw) {
    final rangeMatch = RegExp(r'(\d+)\s*[-~至]\s*(\d+)').firstMatch(raw);
    if (rangeMatch != null) {
      final a = int.tryParse(rangeMatch.group(1)!) ?? 1;
      final b = int.tryParse(rangeMatch.group(2)!) ?? a;
      return (start: a <= b ? a : b, end: a <= b ? b : a);
    }
    final singleMatch = RegExp(r'(\d+)').firstMatch(raw);
    if (singleMatch != null) {
      final a = int.tryParse(singleMatch.group(1)!) ?? 1;
      return (start: a, end: a);
    }
    return (start: 1, end: 2);
  }

  /// Computes current teaching week (1..25) from semester Monday start date.
  static int computeCurrentWeek(DateTime termStartMonday, {DateTime? now}) {
    final target = now ?? DateTime.now();
    final startDay =
        DateTime(termStartMonday.year, termStartMonday.month, termStartMonday.day);
    final today = DateTime(target.year, target.month, target.day);
    final diffDays = today.difference(startDay).inDays;
    if (diffDays < 0) return 1;
    final week = (diffDays ~/ 7) + 1;
    return week.clamp(1, 25);
  }
}
