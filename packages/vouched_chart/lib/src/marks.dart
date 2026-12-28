/// The round instants to write under a chart that goes from [start] to [end],
/// in microseconds, with the step between them. At most [most].
///
/// They follow the clock on the wall: midnight stays midnight on the day the
/// hour changes.
({List<(DateTime, double)> at, Duration step}) timeMarks(
  int start,
  int end,
  int most, {
  required bool utc,
}) {
  final span = end - start;
  if (span <= 0 || most < 1) return (at: const [], step: Duration.zero);
  DateTime wall(int us) {
    final t = DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);
    return utc ? t : t.toLocal();
  }

  DateTime make(int y, int m, int d, [int us = 0]) => utc
      ? DateTime.utc(y, m, d, 0, 0, 0, 0, us)
      : DateTime(y, m, d, 0, 0, 0, 0, us);
  final from = wall(start);
  final found = <(DateTime, double)>[];
  void keep(DateTime t, [int shift = 0]) {
    final us = t.microsecondsSinceEpoch;
    if (us + shift < start || us + shift > end) return;
    if (found.isNotEmpty && us <= found.last.$1.microsecondsSinceEpoch) return;
    found.add((t, (us + shift).toDouble()));
  }

  for (final step in _short) {
    final us = step.inMicroseconds;
    if (span / us > most) continue;
    if (step.inHours < 1) {
      // Real time, set on the hour of the wall. Counted from midnight, it would
      // be an hour away on the day the clocks change.
      final ahead = from.timeZoneOffset.inMicroseconds;
      final late = (start + ahead) % us;
      for (var t = late == 0 ? start : start + us - late; t <= end; t += us) {
        keep(wall(t));
      }
    } else if (step.inHours < 24) {
      for (var day = 0, hour = from.hour - from.hour % step.inHours; ;) {
        final t = make(
          from.year,
          from.month,
          from.day + day,
          hour * Duration.microsecondsPerHour,
        );
        if (t.microsecondsSinceEpoch > end) break;
        keep(t);
        hour += step.inHours;
        if (hour >= 24) {
          hour = 0;
          day++;
        }
      }
    } else {
      // The name of a day stands in the middle of it.
      final shift = step.inDays <= 2 ? Duration.microsecondsPerDay ~/ 2 : 0;
      for (var d = 0; ; d += step.inDays) {
        final t = make(from.year, from.month, from.day + d);
        if (t.microsecondsSinceEpoch + shift > end) break;
        keep(t, shift);
      }
    }
    return (at: found, step: step);
  }
  for (final months in _long) {
    final step = Duration(
      days: months >= 12 ? 365 * (months ~/ 12) : 28 * months,
    );
    if (span / step.inMicroseconds > most) continue;
    final year = from.year - from.year % (months < 12 ? 1 : months ~/ 12);
    for (var m = 1; ; m += months) {
      final t = make(year, m, 1);
      if (t.microsecondsSinceEpoch > end) break;
      keep(t);
    }
    return (at: found, step: step);
  }
  return (at: const [], step: Duration.zero);
}

const _short = [
  Duration(milliseconds: 1),
  Duration(milliseconds: 2),
  Duration(milliseconds: 5),
  Duration(milliseconds: 10),
  Duration(milliseconds: 20),
  Duration(milliseconds: 50),
  Duration(milliseconds: 100),
  Duration(milliseconds: 200),
  Duration(milliseconds: 500),
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 5),
  Duration(seconds: 10),
  Duration(seconds: 15),
  Duration(seconds: 30),
  Duration(minutes: 1),
  Duration(minutes: 2),
  Duration(minutes: 5),
  Duration(minutes: 10),
  Duration(minutes: 15),
  Duration(minutes: 30),
  Duration(hours: 1),
  Duration(hours: 2),
  Duration(hours: 3),
  Duration(hours: 6),
  Duration(hours: 12),
  Duration(days: 1),
  Duration(days: 2),
  Duration(days: 5),
  Duration(days: 10),
];

/// In months.
const _long = [1, 2, 3, 6, 12, 24, 60, 120, 240, 600, 1200, 2400, 6000, 12000];
