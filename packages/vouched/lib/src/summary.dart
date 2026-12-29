import 'dart:collection';
import 'dart:math' as math;

import 'reading.dart';
import 'stats.dart';

/// Where to read each of [all] in order of time, without those dated backwards,
/// or null when they already are in order.
List<int>? _inOrder(List<Reading> all) {
  int at(int i) => all[i].time.microsecondsSinceEpoch;
  var fine = true;
  for (var i = 0; i < all.length && fine; i++) {
    fine =
        !all[i].reasons.contains(Reason.timeBackwards) &&
        (i == 0 || at(i) >= at(i - 1));
  }
  if (fine) return null;
  final places = [
    for (var i = 0; i < all.length; i++)
      if (!all[i].reasons.contains(Reason.timeBackwards)) i,
  ];
  for (var k = 1; k < places.length; k++) {
    if (at(places[k]) >= at(places[k - 1])) continue;
    // Two sensors put end to end, for instance.
    final times = [for (var i = 0; i < all.length; i++) at(i)];
    return places..sort((a, b) {
      final time = times[a].compareTo(times[b]);
      return time != 0 ? time : a.compareTo(b);
    });
  }
  return places;
}

/// Some readings of a list, read where they are.
final class _Picked extends ListBase<Reading> {
  _Picked(this._all, this._places);

  final List<Reading> _all;
  final List<int> _places;

  @override
  int get length => _places.length;

  @override
  Reading operator [](int i) => _all[_places[i]];

  @override
  set length(int _) => throw UnsupportedError('These readings cannot change.');

  @override
  void operator []=(int _, Reading _) =>
      throw UnsupportedError('These readings cannot change.');
}

/// What a window of readings comes down to, and how much of it was measured.
final class Summary {
  Summary._(
    this.from,
    this.to,
    this.coverage,
    this.sources,
    this.used,
    this.seen,
    this.mean,
    this.min,
    this.max,
  );

  /// Sums up the [readings] dated from [from] up to [to], [to] excluded.
  ///
  /// The time after a refused reading, or inside a gap, counts as not measured.
  /// A suspect reading counts, unless its time is the one before, repeated: a
  /// highest or lowest value that is suspect says so. So does the mean when
  /// suspect readings hold more than a twentieth of the time, or move it by more
  /// than a fifth of the standard deviation of the others. Below [minCoverage],
  /// there is no result: a mean over a tenth of the window is not the mean of
  /// the window.
  ///
  /// [cadence] and [gap] come from the rules. Without them, the median
  /// interval is used, and 2.5 times that.
  ///
  /// The order of [readings] does not matter. Give the one that precedes the
  /// window and the one that follows it, if you have them: they tell how far
  /// the values at the edges reach.
  factory Summary.of(
    Iterable<Reading> readings, {
    required DateTime from,
    required DateTime to,
    Duration? cadence,
    Duration? gap,
    double minCoverage = 0.5,
  }) {
    if (!to.isAfter(from)) throw ArgumentError('The window is empty.');
    if (!(minCoverage >= 0 && minCoverage <= 1)) {
      throw RangeError.value(minCoverage, 'minCoverage', 'Not from 0 to 1');
    }
    for (final d in [cadence, gap]) {
      if (d != null && d.isNegative) {
        throw ArgumentError('A duration is negative.');
      }
    }
    final start = from.microsecondsSinceEpoch, end = to.microsecondsSinceEpoch;
    // A list is read where it is: a copy of millions of readings is heavy.
    var all = readings is List<Reading> ? readings : readings.toList();
    if (_inOrder(all) case final places?) all = _Picked(all, places);
    int at(int i) => all[i].time.microsecondsSinceEpoch;

    final steps = [
      if (cadence == null)
        for (var i = 1; i < all.length; i++)
          if (at(i) > at(i - 1)) apart(at(i - 1), at(i)),
    ]..sort();
    final between = steps.isEmpty ? 0 : median(steps).round();
    // How long samples that share a time last together.
    int usual(int together) =>
        cadence == null ? between : cadence.inMicroseconds * together;

    var mean = 0.0, weight = 0.0;
    var used = 0, seen = 0;
    double? low, high;
    Reading? lowest, highest;
    var unchecked = false;
    var doubted = 0.0;
    // The mean and the spread without what is suspect.
    var calm = 0.0, calmed = 0.0, squares = 0.0;
    final doubts = <Reason>{};
    final bySource = <String, double>{};
    var i = 0;
    while (i < all.length && at(i) < end) {
      // Samples that share a time share the interval that follows. A time
      // repeated by mistake has no part in it.
      var next = i, together = 0;
      while (next < all.length && at(next) == at(i)) {
        if (!all[next].reasons.contains(Reason.timeRepeated)) together++;
        next++;
      }
      together = math.max(1, together);
      final silence = apart(at(i), next < all.length ? at(next) : end);
      final longest = gap?.inMicroseconds ?? 2.5 * usual(together);
      final held = silence > longest || next == all.length
          ? math.min(silence, usual(together))
          : silence;
      // A value read just before the window covers its beginning.
      final until = held < apart(at(i), end) ? at(i) + held : end;
      final covered = apart(math.max(at(i), start), until);
      final part = covered <= 0 ? 0.0 : covered / together;
      for (; i < next; i++) {
        final r = all[i];
        final inside = at(i) >= start;
        if (inside) seen++;
        final v = r.value;
        final kept =
            r.quality != Quality.refused &&
            !r.reasons.contains(Reason.timeRepeated);
        if (v == null || !kept) continue;
        if (!inside && part == 0) continue;
        if (inside) used++;
        unchecked |= r.quality == Quality.unchecked;
        if (low == null || v < low) {
          low = v;
          lowest = r;
        }
        if (high == null || v > high) {
          high = v;
          highest = r;
        }
        if (part == 0) continue;
        weight += part;
        if (r.quality == Quality.suspect) {
          doubted += part;
          doubts.addAll(r.reasons);
        } else {
          calmed += part;
          final off = v - calm;
          calm += off * (part / calmed);
          squares += part * off * (v - calm);
        }
        // Step by step, so that huge values do not overflow in a sum, nor in
        // the distance between two of them.
        final step = v - mean, share = part / weight;
        mean += step.isFinite ? step * share : v * share - mean * share;
        if (r.source case final s?) {
          bySource[s] = (bySource[s] ?? 0) + part;
        }
      }
    }

    // As decimals: the whole of time is longer than an integer can count.
    final coverage = math.min(1.0, weight / (end.toDouble() - start));
    final enough = weight > 0 && coverage >= minCoverage;
    // One value far away can hold little time and still make the mean.
    final moved =
        doubted > 0 &&
        calmed > 0 &&
        (mean - calm).abs() > 0.2 * math.sqrt(squares / calmed);
    Reading result(double? v, String method, Iterable<Reason> doubts) =>
        Reading(
          time: to,
          value: enough ? v : null,
          quality: !enough
              ? Quality.refused
              : doubts.isNotEmpty
              ? Quality.suspect
              : unchecked
              ? Quality.unchecked
              : Quality.good,
          reasons: [
            if (!enough)
              Reason.lowCoverage
            else ...[
              ...doubts,
              if (unchecked) Reason.learning,
            ],
          ],
          source: bySource.length == 1 ? bySource.keys.single : null,
          method: method,
          coverage: coverage,
        );
    return Summary._(
      from,
      to,
      coverage,
      {
        for (final e in bySource.entries)
          if (weight > 0) e.key: e.value / weight,
      },
      used,
      seen,
      result(
        weight > 0 ? mean : null,
        'mean.time_weighted',
        moved || doubted > 0.05 * weight ? doubts : const [],
      ),
      result(low, 'extreme.minimum', _doubts(lowest)),
      result(high, 'extreme.maximum', _doubts(highest)),
    );
  }

  static Iterable<Reason> _doubts(Reading? r) =>
      r != null && r.quality == Quality.suspect
      ? r.reasons.where((x) => x != Reason.learning)
      : const [];

  /// The window.
  final DateTime from, to;

  /// The share of the window really measured, from 0 to 1.
  final double coverage;

  /// The share of the result that each source gave. Empty if none was named.
  final Map<String, double> sources;

  /// How many readings of the window were used, and how many it holds.
  ///
  /// Both are 0 in a window shorter than the rhythm that falls between two
  /// samples. Its mean is then the value read just before it.
  final int used, seen;

  /// The mean, where each value counts for the time it covers.
  final Reading mean;

  /// The smallest and the largest value.
  final Reading min, max;

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'from': from.toIso8601String(),
    'to': to.toIso8601String(),
    'coverage': coverage,
    if (sources.isNotEmpty) 'sources': sources,
    'used': used,
    'seen': seen,
    'mean': mean.toJson(),
    'min': min.toJson(),
    'max': max.toJson(),
  };
}
