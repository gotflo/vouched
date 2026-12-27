import 'dart:math' as math;

import 'reading.dart';
import 'summary.dart';
import 'words.dart';

/// What the checks change to a result: the same window summed up twice, with
/// every number the sensor gave, then with the values that can be used.
final class Impact {
  /// Compares a window [before] and [after] the checks.
  const Impact(this.before, this.after);

  /// The window with every number the sensor gave.
  final Summary before;

  /// The window without the values that failed a check.
  final Summary after;

  /// How far apart the two are, for the result that moves the most, in the unit
  /// of the signal. Infinite when the checks leave no value.
  double get size {
    var most = 0.0;
    for (final (_, a, b) in _results) {
      if (a.value case final was?) {
        final now = b.value;
        most = math.max(
          most,
          now == null ? double.infinity : (was - now).abs(),
        );
      }
    }
    return most;
  }

  List<(String, Reading, Reading)> get _results => [
    ('mean', before.mean, after.mean),
    ('highest', before.max, after.max),
    ('lowest', before.min, after.min),
  ];

  /// Each result that changes, in plain words. Empty when none does.
  List<String> get changes => [
    for (final (name, a, b) in _results)
      if (a.value case final was? when b.value == null)
        '$name: none, instead of ${number(was)}'
      else if ((a.value, b.value) case (
        final was?,
        final now?,
      ) when number(was) != number(now))
        '$name: ${number(now)} instead of ${number(was)}',
  ];

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    for (final (name, a, b) in _results)
      name: {'before': _finite(a.value), 'after': _finite(b.value)},
  };

  // JSON has no word for a mean too large to be written.
  static double? _finite(double? v) => v != null && v.isFinite ? v : null;

  @override
  String toString() => changes.isEmpty
      ? 'The checks change no result in a visible way'
      : changes.join('\n');
}

/// A part of the series whose results depend on what the checks doubted: the
/// part a person should look at.
final class Review {
  /// Says what the checks change from [from] to [to].
  const Review(this.from, this.to, this.impact, this.share);

  /// The part to look at, [to] excluded.
  final DateTime from, to;

  /// Its results with the doubted values, then without them.
  final Impact impact;

  /// How much the most affected result moves, compared with what the signal
  /// usually covers in such a part: 1 is as much.
  final double share;

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'from': from.toIso8601String(),
    'to': to.toIso8601String(),
    if (share.isFinite) 'share': share,
    'impact': impact.toJson(),
  };

  @override
  String toString() => describe();

  /// One line for a report. Without [zone], the time is written as it is, with
  /// no word on its time zone.
  String describe({bool zone = true}) {
    final iso = from.toIso8601String();
    final when = to.difference(from) >= const Duration(days: 1)
        ? iso.substring(0, 10)
        : zone || !from.isUtc
        ? iso
        : iso.substring(0, iso.length - 1);
    if (impact.after.mean.value == null) {
      return '$when  no value left for ${span(to.difference(from))}; with all of '
          'them, the mean was ${number(impact.before.mean.value ?? double.nan)}';
    }
    final changes = impact.changes;
    if (changes.isEmpty) {
      return '$when  the mean, highest or lowest moves by ${number(impact.size)}';
    }
    return '$when  ${changes.join(', ')}';
  }
}
