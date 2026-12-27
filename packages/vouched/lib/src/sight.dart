import 'dart:math' as math;
import 'dart:typed_data';

import 'rules.dart';
import 'stats.dart';
import 'words.dart';

/// What the checks can see in one signal, and so what they cannot.
///
/// A smaller spike, a shorter freeze or a shorter silence can pass for good.
/// A slow drift and a steady error are never seen: one sensor alone cannot
/// tell.
final class Sight {
  /// Writes down what can be seen.
  const Sight({this.spike, this.run, this.range, this.stuck, this.gap});

  /// The size of a spike of one value that is seen 9 times out of 10, in the
  /// unit of the signal, when it falls anywhere among good values. One that
  /// falls at the edge of a silence, or as the level changes, is seen less.
  /// Null when spikes are not looked for.
  final double? spike;

  /// The same for two or three wrong values in a row, which have to stand much
  /// further. It is a careful figure: many are seen from half of it. Null when
  /// they are not looked for.
  final double? run;

  /// What the signal usually covers, from one end to the other. A [spike] larger
  /// than this means that the spike check is nearly blind here.
  final double? range;

  /// How many equal values in a row are seen as a stuck sensor. Null when
  /// that is not looked for.
  final int? stuck;

  /// The silence that is seen as a gap. Null when that is not looked for.
  final Duration? gap;

  /// Each limit in plain words.
  List<String> get lines => [
    if (spike case final v?)
      'a spike of ${number(v)} or more, 9 times out of 10${_beyond(v)}'
    else
      'no spike: this check is off',
    if (run case final v?)
      'two or three wrong values in a row, from ${number(v)}${_beyond(v)}',
    if (stuck case final n?) 'a value stuck for $n samples',
    if (gap case final d?) 'a gap of more than ${span(d)}',
    'never a slow drift, nor a steady error',
  ];

  String _beyond(double v) =>
      v > (range ?? v) ? ', more than the signal usually covers' : '';

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'spike': ?spike,
    'run': ?run,
    'range': ?range,
    'stuck': ?stuck,
    if (gap case final d?) 'gap_s': d.inMicroseconds / 1e6,
  };

  @override
  String toString() => lines.join('\n');
}

/// At how many places a spike is tried.
const _places = 2000;

/// Works out what [rules] can see in these usable [values], cut into stretches
/// that start at [starts].
///
/// No spike is really added. Past a certain size, a spike no longer moves the
/// middle nor the spread of its window: the smallest one that shows follows.
Sight look(Rules rules, Float64List values, List<int> starts) {
  final rule = rules.spike;
  double? smallest, run;
  if (rule != null) {
    final size = rule.before + rule.after + 1;
    // Six values stand around a run, whatever the rule says.
    final window = SmallWindow(math.max(size, 6));
    final needed = <double>[], together = <double>[], spreads = <double>[];
    // One place in each part of the series, never at a fixed pace: every 24
    // hours, all the places would fall at the same time of the day.
    final every = math.max(1, values.length ~/ _places);
    var stretch = 0, chance = 1;
    for (var part = 0; part < values.length; part += every) {
      chance = chance * 48271 % 0x7FFFFFFF;
      final i = part + chance % every;
      while (stretch + 1 < starts.length && starts[stretch + 1] <= i) {
        stretch++;
      }
      final from = starts[stretch];
      final to = stretch + 1 < starts.length
          ? starts[stretch + 1]
          : values.length;
      if (i - rule.before >= from && i + rule.after < to) {
        if (rule.longest > 1 && rule.before >= 3 && i + 4 < to) {
          // What a run has to leave: the values around it.
          window.clear();
          final left = middleOf(values[i - 3], values[i - 2], values[i - 1]);
          final right = middleOf(values[i + 2], values[i + 3], values[i + 4]);
          for (var j = i - 3; j <= i + 4; j++) {
            if (j != i && j != i + 1) window.add(values[j]);
          }
          window.compute();
          spreads.add(madToSd * window.deviation);
          final low = math.min(values[i], values[i + 1]);
          final high = math.max(values[i], values[i + 1]);
          together
            ..add(math.max(left, right) - low)
            ..add(high - math.min(left, right));
        }
        final slope = rule.slope && rule.before >= 3 && rule.after >= 3
            ? slopeAt(values, i)
            : 0.0;
        for (final way in const [1.0, -1.0]) {
          window.clear();
          for (var j = i - rule.before; j <= i + rule.after; j++) {
            if (j != i) window.add(values[j] - slope * (j - i));
          }
          window
            ..add(way * double.maxFinite / 4)
            ..compute();
          final sd = math.max(rule.floor, madToSd * window.deviation);
          final least =
              way * (window.middle - values[i]) + rule.limit * sd * slack;
          if (least.isFinite) needed.add(math.max(0, least));
        }
      }
    }
    // A little more: a spike has to pass the limit, not to reach it.
    if (needed.isNotEmpty) smallest = quantile(needed..sort(), 0.9) * slack;
    if (together.isNotEmpty) {
      final usual = math.max(rule.floor, median([...spreads]..sort()));
      for (var k = 0; k < together.length; k++) {
        together[k] +=
            runTimes * rule.limit * math.max(usual, spreads[k ~/ 2]) * slack;
      }
      run = quantile(together..sort(), 0.9) * slack;
    }
  }
  final after = rules.stuckAfter;
  final sorted = Float64List.fromList(values)..sort();
  final range = values.isEmpty
      ? null
      : quantile(sorted, 0.99) - quantile(sorted, 0.01);
  double? finite(double? v) => v != null && v.isFinite ? v : null;
  return Sight(
    spike: finite(smallest),
    run: finite(run),
    range: finite(range),
    stuck: after == null ? null : after + 1,
    gap: rules.gap,
  );
}
