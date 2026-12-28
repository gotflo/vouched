import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vouched/vouched.dart';

import 'fault.dart';
import 'numbers.dart';

/// How one sample is drawn.
abstract final class Kind {
  /// On the line.
  static const good = 0;

  /// On the line, paler: nobody judges yet.
  static const learning = 1;

  /// On its own flat line.
  static const stuck = 2;

  /// Dashed: the verdict waits for the next samples.
  static const pending = 3;

  /// Not on the line. A mark or a band stands for it.
  static const hidden = 4;
}

/// Readings in columns, ready to be drawn, with their faults.
final class Series {
  Series._({
    required this.us,
    required this.raw,
    required this.kind,
    required this.why,
    required this.cut,
    required this.faults,
    required this.rules,
    required this.start,
    required this.end,
    required this.low,
    required this.high,
    required this.floor,
    required this.top,
    required this.stretches,
    required this.decimals,
    required this.goodShare,
    required this.lastGood,
  });

  /// Puts [readings] in columns. [pending] are samples too recent to be judged.
  factory Series.of(
    Iterable<Reading> readings, {
    required Rules rules,
    List<Sample> pending = const [],
    DateTime? start,
    DateTime? end,
    DateTime? quietUntil,
  }) {
    final us = <int>[], raw = <double>[], kind = <int>[], cut = <bool>[];
    final whys = <Reason?>[];
    final faults = <Fault>[];
    final stretches = <(int, int)>[];
    var good = 0, seen = 0;
    var low = double.infinity, high = -double.infinity;
    var floor = double.infinity, top = -double.infinity;
    double? lastGood;
    int? first, last;
    DateTime? heard;
    // A clock set again starts another stretch, which may stand before.
    bool goesBack(int t) {
      if (last == null || t >= last) return false;
      stretches.add((first!, last));
      first = null;
      return true;
    }

    // The fault being gathered.
    Reason? reason;
    DateTime? from, to, at;
    double? value;
    var count = 0;
    var leftOut = true;
    void gather() {
      if (reason != null) {
        faults.add(
          Fault(
            reason: reason,
            from: from!,
            to: to!,
            count: count,
            value: value,
            leftOut: leftOut,
            at: at,
          ),
        );
      }
      reason = null;
    }

    var broken = false;
    for (final r in readings) {
      final t = r.time.microsecondsSinceEpoch;
      seen++;
      if (r.silence case final s?) {
        gather();
        faults.add(Fault(reason: null, from: r.time.subtract(s), to: r.time));
        broken = true;
      }
      Reason? why;
      for (final x in r.reasons) {
        if (x != Reason.learning) {
          why = x;
          break;
        }
      }
      final v = r.raw;
      final out = r.value == null || r.reasons.contains(Reason.timeRepeated);
      if (why == null) {
        gather();
      } else if (why != reason || out != leftOut || r.silence != null) {
        gather();
        (reason, from, to, value, count) = (why, r.time, r.time, v, 1);
        at = why == Reason.timeBackwards ? heard : null;
        leftOut = out;
      } else {
        to = r.time;
        count++;
      }
      if (v != null && v.isFinite) {
        top = math.max(top, v);
        floor = math.min(floor, v);
      }
      if (why == null) good++;
      if (why == Reason.timeBackwards) continue;
      broken |= goesBack(t);
      first ??= t;
      last = t;
      if (_spoke(v, rules)) heard = r.time;
      us.add(t);
      raw.add(v ?? double.nan);
      cut.add(broken);
      broken = false;
      whys.add(
        why ?? (r.quality == Quality.unchecked ? Reason.learning : null),
      );
      if (why == null && v != null) {
        low = math.min(low, v);
        high = math.max(high, v);
        lastGood = v;
        kind.add(r.quality == Quality.unchecked ? Kind.learning : Kind.good);
      } else {
        kind.add(why == Reason.stuck && v != null ? Kind.stuck : Kind.hidden);
      }
    }
    gather();
    for (final (time, v) in pending) {
      final t = time.microsecondsSinceEpoch;
      if (last != null && t < last) continue;
      first ??= t;
      last = t;
      // A code and a gap are known at once. Only a spike needs what follows.
      final spoke = _spoke(v, rules);
      if ((heard, rules.gap) case (
        final since?,
        final most?,
      ) when spoke && time.difference(since) > most) {
        faults.add(Fault(reason: null, from: since, to: time));
        broken = true;
      }
      if (spoke) heard = time;
      us.add(t);
      raw.add(v ?? double.nan);
      cut.add(broken);
      broken = false;
      whys.add(null);
      kind.add(
        spoke && !(v! < (rules.min ?? v)) && !(v > (rules.max ?? v))
            ? Kind.pending
            : Kind.hidden,
      );
    }
    if ((heard, quietUntil) case (
      final since?,
      final until?,
    ) when until.isAfter(since)) {
      faults.add(Fault(reason: null, from: since, to: until));
    }
    if (first != null) stretches.add((first!, last!));
    faults.sort((a, b) => a.at.compareTo(b.at));
    if (low > high) {
      // Nothing good: the scale follows what there is.
      for (final v in raw) {
        if (!v.isFinite) continue;
        low = math.min(low, v);
        high = math.max(high, v);
      }
      if (low > high) (low, high) = (0, 1);
    }
    final step = math.max(1, us.length ~/ 400);
    return Series._(
      us: us,
      raw: Float64List.fromList(raw),
      kind: Uint8List.fromList(kind),
      cut: cut,
      why: whys,
      faults: List.unmodifiable(faults),
      rules: rules,
      start:
          start?.microsecondsSinceEpoch ??
          stretches.fold<int?>(null, (m, s) => math.min(m ?? s.$1, s.$1)) ??
          0,
      end:
          end?.microsecondsSinceEpoch ??
          stretches.fold<int?>(null, (m, s) => math.max(m ?? s.$2, s.$2)) ??
          0,
      stretches: stretches,
      low: low,
      high: high,
      floor: floor,
      top: top,
      decimals: usefulDecimals([
        for (var i = 0; i < us.length; i += step)
          if (kind[i] <= Kind.stuck) raw[i],
      ], high - low),
      goodShare: seen == 0 ? 0 : good / seen,
      lastGood: lastGood,
    );
  }

  /// Whether [v] is a value, and not a way to say "nothing".
  static bool _spoke(double? v, Rules rules) =>
      v != null &&
      v.isFinite &&
      !rules.placeholders.contains(v) &&
      !rules.doubtful.contains(v);

  /// When, in microseconds since 1970, in order inside each stretch. A plain
  /// list: a browser has no list of 64 bit integers.
  final List<int> us;

  /// What the sensor said, NaN for nothing.
  final Float64List raw;

  /// See [Kind].
  final Uint8List kind;

  /// What is wrong with each sample, or null.
  final List<Reason?> why;

  /// Whether a gap comes just before.
  final List<bool> cut;

  /// Everything wrong, in order of time.
  final List<Fault> faults;

  /// The settings in use.
  final Rules rules;

  /// The first and the last instant to show.
  final int start, end;

  /// The smallest and the largest good value.
  final double low, high;

  /// The smallest and the largest value of all, faults included.
  final double floor, top;

  /// From when to when the clock went on without being set back. One, unless
  /// the sensor lost its time.
  final List<(int, int)> stretches;

  /// How many decimals the sensor deserves.
  final int decimals;

  /// The share of the samples without a fault.
  final double goodShare;

  /// The last value without a fault.
  final double? lastGood;

  /// How long the last gap lasts, or null without one.
  Duration? get silence {
    for (final f in faults.reversed) {
      if (f.isGap) return f.length;
    }
    return null;
  }

  /// Whether there is nothing to draw.
  bool get isEmpty => us.isEmpty;

  /// How many faults of each kind, in order of appearance.
  Map<Reason?, int> get tally {
    final n = <Reason?, int>{};
    for (final f in faults) {
      n[f.reason] = (n[f.reason] ?? 0) + 1;
    }
    return n;
  }

  /// The sample nearest to an instant.
  int? nearest(double at) {
    if (us.isEmpty) return null;
    if (stretches.length > 1) {
      var best = 0;
      for (var i = 1; i < us.length; i++) {
        if ((us[i] - at).abs() < (us[best] - at).abs()) best = i;
      }
      return best;
    }
    var a = 0, b = us.length - 1;
    while (a < b) {
      final m = (a + b) >> 1;
      us[m] < at ? a = m + 1 : b = m;
    }
    return a > 0 && at - us[a - 1] < us[a] - at ? a - 1 : a;
  }
}
