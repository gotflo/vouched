import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'field/score.dart';
import 'field/series.dart';

/// What the checks are worth on real sensors, whose faults people marked by
/// hand. Both sets are public, under CC BY 4.0:
///
/// - river, https://doi.org/10.4211/hs.61a71043bc5240bea4baf3ec18872e9d
///   (unzip Results.zip);
/// - orchard, https://doi.org/10.4211/hs.760ee7dd79ec4d819fc106aed1e79f0a
///   (pecan_coarse_qc.csv.gz and pecan_fine_qc.csv.gz).
///
///     dart run tool/field.dart river path/to/Results
///     dart run tool/field.dart orchard path/to/folder
///
/// For your own sensors, put one file per series in a folder, with the columns
/// time,value,fault, where the fault is 0 or 1:
///
///     dart run tool/field.dart marked path/to/folder
///
/// A fault is a run of 1 to 3 values that people took out or corrected, and that
/// stands at least 5 times the usual noise away from its neighbours. A healthy
/// value was left as it is, more than 3 samples away from any correction. What
/// people took out in longer runs is counted apart. A drift or a calibration
/// does not count.
///
/// Between brackets, the values that 90% of the draws give when the series are
/// drawn again at random, 2,000 times: 25 or 60 sensors are few.
Future<void> main(List<String> args) async {
  if (args case [_, final path] when !Directory(path).existsSync()) {
    stderr.writeln('There is no folder $path.');
    exit(2);
  }
  final series = switch (args) {
    ['river', final path] => readRiver(Directory(path)),
    ['orchard', final path] => readOrchard(Directory(path)),
    ['marked', final path] => readMarked(Directory(path)),
    _ => throw ArgumentError('Give river, orchard or marked, then a folder.'),
  };
  final scored = <Future<Scored>>[];
  await for (final s in series) {
    scored.add(_later(s));
  }
  _print(await Future.wait(scored));
}

/// As many series at once as the computer can take without being stuck.
final _places = List.filled(
  math.max(1, Platform.numberOfProcessors ~/ 2),
  Future<void>.value(),
);
var _next = 0;

Future<Scored> _later(Series s) {
  final place = _next++ % _places.length;
  final result = _places[place].then((_) => Isolate.run(() => score(s)));
  _places[place] = result.then((_) {});
  return result;
}

typedef _Line = (String title, List<Tally> part, Tally of, int digits);

const _lines = <_Line>[
  ('faults alone, left out', [Tally.aloneOut], Tally.alone, 0),
  ('runs of 2 or 3, left out whole', [Tally.runsOut], Tally.runs, 0),
  ('faulty values left out', [Tally.faultValuesOut], Tally.faultValues, 0),
  ('healthy values left out', [Tally.healthyOut], Tally.healthy, 2),
  (
    'days with a fault: wrong or lost',
    [Tally.badWrong, Tally.badLost],
    Tally.badDays,
    0,
  ),
  (
    'healthy days: changed or lost',
    [Tally.goodChanged, Tally.goodLost],
    Tally.goodDays,
    1,
  ),
  ('longer removals, left out', [Tally.longOut], Tally.longValues, 1),
];

void _print(List<Scored> all) {
  final names = all.first.$1.keys.toList();
  int sum(String name, Tally t) =>
      all.fold(0, (n, s) => n + s.$1[name]![t.index]);
  final any = names.first;
  stdout.writeln(
    '${all.length} series, ${sum(any, Tally.all)} values. '
    '${sum(any, Tally.faultValues)} faulty ones: '
    '${sum(any, Tally.alone)} alone, the others in ${sum(any, Tally.runs)} '
    'runs of 2 or 3. ${sum(any, Tally.longValues)} more were taken out in '
    'longer runs. ${sum(any, Tally.badDays)} days with a fault, '
    '${sum(any, Tally.goodDays)} healthy days.\n',
  );
  final chance = math.Random(1);
  final draws = [
    for (var k = 0; k < 2000; k++)
      [for (var i = 0; i < all.length; i++) chance.nextInt(all.length)],
  ];
  stdout.writeln(
    '| | ${_lines.map((l) => l.$1).join(' | ')} | both, in days |\n'
    '|---|${'---:|' * (_lines.length + 1)}',
  );
  for (final name in names) {
    final cells = [
      for (final (_, part, of, digits) in _lines)
        _share(
          [
            for (final (counts, _) in all)
              (
                part.fold(0, (n, t) => n + counts[name]![t.index]),
                counts[name]![of.index],
              ),
          ],
          draws,
          digits,
        ),
    ];
    final bad = sum(name, Tally.badWrong) + sum(name, Tally.badLost);
    final good = sum(name, Tally.goodChanged) + sum(name, Tally.goodLost);
    stdout.writeln(
      '| $name | ${cells.join(' | ')} | $bad + $good = ${bad + good} |',
    );
  }

  int extra(Extra e) => all.fold(0, (n, s) => n + s.$2[e.index]);
  String of(Extra part, Extra whole, [int digits = 0]) => _share(
    [for (final (_, c) in all) (c[part.index], c[whole.index])],
    draws,
    digits,
  );
  stdout.writeln(
    '''

People said something against ${of(Extra.doubted, Extra.all, 1)} of all values, and against:
- ${of(Extra.spikeDoubted, Extra.spike)} of the ${extra(Extra.spike)} marked as spikes;
- ${of(Extra.stuckDoubted, Extra.stuck)} of the ${extra(Extra.stuck)} marked as stuck;
- ${of(Extra.codeDoubted, Extra.code)} of the ${extra(Extra.code)} taken for a code;
- ${of(Extra.excursionsDoubted, Extra.excursions)} of the ${extra(Extra.excursions)} excursions listed, and ${of(Extra.anyStayDoubted, Extra.anyStay)} of the stays placed at random.

Spikes added to healthy values, in ${all.where((s) => s.$2[Extra.added.index] > 0).length} series:
- of the size that sight.spike gives: ${of(Extra.addedSeen, Extra.added, 1)} of ${extra(Extra.added)} seen, and ${_lowest(all)} in the worst series;
- of half this size: ${of(Extra.addedHalfSeen, Extra.addedHalf, 1)};
- of twice this size: ${of(Extra.addedTwiceSeen, Extra.addedTwice, 1)}.

Faults alone, against the size that sight.spike gives for each series:
- larger: ${of(Extra.aboveSeen, Extra.above)} of ${extra(Extra.above)} seen;
- smaller than half of it: ${of(Extra.belowSeen, Extra.below)} of ${extra(Extra.below)} seen.

For one sensor and one year:
- ${(365.25 * extra(Extra.reviewed) / extra(Extra.days)).toStringAsFixed(1)} days to review, ${(365.25 * extra(Extra.reviewedHelped) / extra(Extra.days)).toStringAsFixed(1)} with the list drawn from the helped Hampel filter;
- ${(365.25 * extra(Extra.excursions) / extra(Extra.days)).toStringAsFixed(1)} excursions, which hold ${(100 * extra(Extra.longCovered) / sum(any, Tally.longValues)).toStringAsFixed(1)}% of the longer removals.''',
  );
}

String _lowest(List<Scored> all) {
  final shares = [
    for (final (_, c) in all)
      if (c[Extra.added.index] > 0)
        c[Extra.addedSeen.index] / c[Extra.added.index],
  ];
  return shares.isEmpty
      ? 'none'
      : '${(100 * shares.reduce(math.min)).toStringAsFixed(0)}%';
}

/// The share over all the series, then its interval.
String _share(List<(int, int)> parts, List<List<int>> draws, int digits) {
  double share(Iterable<int> of) {
    var part = 0, whole = 0;
    for (final i in of) {
      part += parts[i].$1;
      whole += parts[i].$2;
    }
    return whole == 0 ? double.nan : 100 * part / whole;
  }

  final all = share(Iterable.generate(parts.length));
  if (all.isNaN) return 'none';
  final others = [
    for (final d in draws)
      if (share(d) case final v when !v.isNaN) v,
  ]..sort();
  String at(double q) =>
      others[(q * (others.length - 1)).round()].toStringAsFixed(digits);
  return '${all.toStringAsFixed(digits)}% (${at(0.05)} to ${at(0.95)})';
}
