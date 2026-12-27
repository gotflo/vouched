import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vouched/vouched.dart';

/// What the checks are worth on real sensors, where people corrected the data by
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
/// A fault is a run of 1 to 3 values that people took out or corrected, and that
/// stands at least 5 times the usual noise away from its neighbours. A healthy
/// value was left as it is, more than 3 samples away from any correction. What
/// lies between, such as a drift or a calibration, does not count.
Future<void> main(List<String> args) async {
  final series = switch (args) {
    ['river', final path] => _river(Directory(path)),
    ['orchard', final path] => _orchard(Directory(path)),
    _ => throw ArgumentError('Give river or orchard, then a folder.'),
  };
  final scores = {for (final name in _filters.keys) name: _Score()};
  var count = 0;
  await for (final s in series) {
    count++;
    final truth = s.truth();
    for (final MapEntry(key: name, value: filter) in _filters.entries) {
      scores[name]!.add(s, truth, filter(s));
    }
  }
  final s = scores.values.first;
  stdout.writeln(
    '$count series, ${s.samples} values: ${s.allLarge} large faults, '
    '${s.allSmall} small ones, ${s.healthy} healthy values. '
    '${s.badDays} days with a fault, ${s.goodDays} healthy days.\n\n'
    '| | ${scores.keys.join(' | ')} |\n'
    '|---|${'---:|' * scores.length}',
  );
  for (final (title, cell) in _lines) {
    stdout.writeln('| $title | ${scores.values.map(cell).join(' | ')} |');
  }
}

String _share(int k, int of, [int digits = 0]) =>
    of == 0 ? 'none' : '${(100 * k / of).toStringAsFixed(digits)}%';

final _lines = <(String, String Function(_Score))>[
  ('large faults left out', (s) => _share(s.large, s.allLarge)),
  ('small faults left out', (s) => _share(s.small, s.allSmall)),
  ('healthy values left out', (s) => _share(s.wrong, s.healthy, 2)),
  ('days with a fault: wrong result', (s) => _share(s.falseDays, s.badDays)),
  ('healthy days: changed', (s) => _share(s.changed, s.goodDays, 1)),
];

/// For each filter, which values are kept.
final _filters = <String, List<bool> Function(_Series)>{
  'no check': (s) => List.filled(s.x.length, true),
  '3 standard deviations': (s) {
    final n = s.x.length;
    final mean = s.x.fold(0.0, (a, v) => a + v) / n;
    final sd = math.sqrt(
      s.x.fold(0.0, (a, v) => a + (v - mean) * (v - mean)) / n,
    );
    return [for (final v in s.x) (v - mean).abs() <= 3 * sd];
  },
  'Hampel, usual settings': (s) => [
    for (var i = 0; i < s.x.length; i++) !_hampel(s.x, i),
  ],
  // The same filter, helped by the usual step of the whole series, under which
  // nothing is a jump.
  'Hampel, floor, limit 4': (s) {
    final step = _median([
      for (var i = 1; i < s.x.length; i++)
        if (s.x[i] != s.x[i - 1]) (s.x[i] - s.x[i - 1]).abs(),
    ]);
    return [
      for (var i = 0; i < s.x.length; i++)
        !_hampel(s.x, i, limit: 4, floor: step),
    ];
  },
  'vouched': (s) {
    // It hears the missing values too, as it would in real life.
    final a = Audit.columns(s.allTimes, s.all);
    return [
      for (var i = 0; i < a.length; i++)
        if (s.all[i].isFinite) a[i].quality == Quality.good,
    ];
  },
};

bool _hampel(Float64List v, int i, {double limit = 3, double floor = 0}) {
  final near = _around(v, i, 3);
  final m = _median(near);
  final mad = _median([for (final x in near) (x - m).abs()]);
  return (v[i] - m).abs() > limit * math.max(1.4826 * mad, floor);
}

/// The values up to [reach] places away. Past an end, the series is folded.
List<double> _around(Float64List v, int i, int reach) => [
  for (var k = i - reach; k <= i + reach; k++)
    v[k < 0
        ? -k
        : k >= v.length
        ? 2 * v.length - 2 - k
        : k],
];

double _median(List<double> v) {
  final s = [
    for (final x in v)
      if (!x.isNaN) x,
  ]..sort();
  if (s.isEmpty) return double.nan;
  return (s[(s.length - 1) ~/ 2] + s[s.length ~/ 2]) / 2;
}

/// Which values people judged faulty, which they judged healthy, and how far each
/// one stands from its neighbours, in usual noise.
typedef _Truth = ({List<bool> fault, List<bool> healthy, List<double> far});

abstract class _Series {
  _Series(this.allTimes, this.all)
    : place = [
        for (var i = 0; i < all.length; i++)
          if (all[i].isFinite) i,
      ] {
    x = Float64List.fromList([for (final i in place) all[i]]);
  }

  /// Every sample, NaN when missing.
  final List<int> allTimes;
  final Float64List all;

  /// Where the finite values are, and these values.
  final List<int> place;
  late final Float64List x;

  int day(int k) => (allTimes[place[k]] - allTimes[place.first]) ~/ 86400000000;

  /// What people took out or corrected, and what stays unsure.
  (List<List<bool>> taken, List<bool> unsure) corrections(double noise);

  _Truth truth() {
    final off = [
      for (var k = 0; k < x.length; k++)
        (x[k] - _median(_around(x, k, 3)..removeAt(3))).abs(),
    ];
    final tiny = x.fold(0.0, (a, v) => math.max(a, v.abs())) * 1e-12;
    final noise = _median([
      for (final d in off)
        if (d > tiny) d,
    ]);
    final far = List.filled(all.length, 0.0);
    for (final (k, i) in place.indexed) {
      far[i] = noise.isNaN ? 0 : off[k] / noise;
    }
    final (taken, unsure) = corrections(noise);
    final fault = List.filled(all.length, false);
    for (final t in taken) {
      for (final (from, to) in _runs(t)) {
        if (to - from > 3) continue;
        fault.fillRange(from, to, true);
      }
    }
    for (final (from, to) in _runs(fault).toList()) {
      if (far.sublist(from, to).reduce(math.max) < 5) {
        fault.fillRange(from, to, false);
      }
    }
    final near = List.filled(all.length, false);
    for (var i = 0; i < all.length; i++) {
      if (!all[i].isNaN && !fault[i] && !taken.any((t) => t[i])) continue;
      near.fillRange(math.max(0, i - 3), math.min(all.length, i + 4), true);
    }
    return (
      fault: [for (final i in place) fault[i]],
      healthy: [for (final i in place) !near[i] && !unsure[i]],
      far: [for (final i in place) far[i]],
    );
  }
}

/// The runs of true values. With their [place], a missing sample cuts a run.
Iterable<(int, int)> _runs(List<bool> v, [List<int>? place]) sync* {
  var from = 0;
  for (var i = 0; i < v.length; i++) {
    if (!v[i]) continue;
    if (i == 0 || !v[i - 1]) from = i;
    final next = i + 1;
    if (next < v.length &&
        v[next] &&
        (place == null || place[next] == place[i] + 1)) {
      continue;
    }
    yield (from, next);
    from = next;
  }
}

final class _Score {
  int samples = 0, healthy = 0, wrong = 0;
  int allLarge = 0, allSmall = 0, large = 0, small = 0;
  int badDays = 0, falseDays = 0, goodDays = 0, changed = 0;

  void add(_Series s, _Truth t, List<bool> kept) {
    samples += kept.length;
    for (var k = 0; k < kept.length; k++) {
      if (!t.healthy[k]) continue;
      healthy++;
      if (!kept[k]) wrong++;
    }
    for (final (from, to) in _runs(t.fault, s.place)) {
      final big = t.far.sublist(from, to).reduce(math.max) >= 20;
      final seen = kept.sublist(from, to).contains(false);
      big ? allLarge++ : allSmall++;
      if (seen) big ? large++ : small++;
    }
    _days(s, t, kept);
  }

  /// The highest, the lowest and the mean of each day, against those of the same
  /// day without its faults. Long removals and drifts stay in on both sides: no
  /// filter of this kind is meant to see them. A result is wrong when it is off by more than a tenth of what the
  /// signal usually covers in a day.
  void _days(_Series s, _Truth t, List<bool> kept) {
    final n = s.day(kept.length - 1) + 1;
    final right = List.generate(n, (_) => _Day());
    final got = List.generate(n, (_) => _Day());
    final all = List.filled(n, 0), good = List.filled(n, 0);
    final hit = List.filled(n, false);
    for (var k = 0; k < kept.length; k++) {
      final d = s.day(k);
      all[d]++;
      if (t.healthy[k]) good[d]++;
      if (t.fault[k]) hit[d] = true;
      if (!t.fault[k]) right[d].add(s.x[k]);
      if (kept[k]) got[d].add(s.x[k]);
    }
    final usual = _median([
      for (final d in right)
        if (d.count > 0) d.count.toDouble(),
    ]);
    bool full(int d) => right[d].count > 0 && right[d].count >= usual / 2;
    final range = _median([
      for (var d = 0; d < n; d++)
        if (full(d)) right[d].high - right[d].low,
    ]);
    if (!(range > 0)) return;
    for (var d = 0; d < n; d++) {
      if (!full(d)) continue;
      // Too little left is no result, not a wrong one.
      final off =
          got[d].count >= right[d].count / 2 &&
          got[d].distance(right[d]) > range / 10;
      if (hit[d]) {
        badDays++;
        if (off) falseDays++;
      } else if (good[d] >= 0.8 * all[d]) {
        goodDays++;
        if (off) changed++;
      }
    }
  }
}

final class _Day {
  int count = 0;
  double sum = 0, high = double.negativeInfinity, low = double.infinity;

  void add(double v) {
    count++;
    sum += v;
    high = math.max(high, v);
    low = math.min(low, v);
  }

  double distance(_Day o) => [
    (high - o.high).abs(),
    (low - o.low).abs(),
    (sum / count - o.sum / o.count).abs(),
  ].reduce(math.max);
}

/// The raw value and the one corrected by technicians, every 15 minutes, for five
/// years, five quantities and five places.
final class _River extends _Series {
  _River(super.times, super.all, this.corrected, this.kind);

  final Float64List corrected;
  final List<int> kind;

  @override
  (List<List<bool>>, List<bool>) corrections(double noise) {
    final n = all.length;
    final gap = Float64List.fromList([
      for (var i = 0; i < n; i++) all[i] - corrected[i],
    ]);
    // A drift is corrected smoothly. A fault stands out from the corrections
    // around it.
    final out = [
      for (var i = 0; i < n; i++) (gap[i] - _median(_around(gap, i, 5))).abs(),
    ];
    const calibration = 2;
    final moved = [for (final d in out) d > 5 * noise];
    final removed = [
      for (var i = 0; i < n; i++) all[i].isFinite && corrected[i].isNaN,
    ];
    final unsure = [for (var i = 0; i < n; i++) out[i].isNaN || out[i] > noise];
    for (final t in [moved, removed]) {
      for (final (from, to) in _runs(t).toList()) {
        if (!kind.sublist(from, to).contains(calibration)) continue;
        if (to - from > 3) continue;
        t.fillRange(from, to, false);
        unsure.fillRange(math.max(0, from - 3), math.min(n, to + 3), true);
      }
    }
    return ([moved, removed], unsure);
  }
}

Stream<_Series> _river(Directory root) async* {
  final years = RegExp(r'^(.+)_(\d{4})$');
  final groups = <String, List<Directory>>{};
  for (final d in root.listSync().whereType<Directory>()) {
    final name = years.firstMatch(d.uri.pathSegments.lastWhere((p) => p != ''));
    if (name != null) (groups[name[1]!] ??= []).add(d);
  }
  if (groups.isEmpty) throw ArgumentError('No series in ${root.path}.');
  for (final name in groups.keys.toList()..sort()) {
    final times = <int>[], raw = <double>[], right = <double>[], kind = <int>[];
    for (final d in groups[name]!..sort((a, b) => a.path.compareTo(b.path))) {
      final file = d.listSync().whereType<File>().firstWhere(
        (f) => f.path.contains('File_2'),
      );
      // The file opens with the list of its labels.
      final lines = const LineSplitter()
          .convert(latin1.decode(file.readAsBytesSync()))
          .skipWhile((l) => !l.contains('QC0'))
          .skip(1);
      for (final l in lines) {
        final c = l.split(',');
        if (c.length < 5) continue;
        times.add(DateTime.parse('${c[0]}Z').microsecondsSinceEpoch);
        raw.add(double.tryParse(c[1]) ?? double.nan);
        right.add(double.tryParse(c[2]) ?? double.nan);
        kind.add((double.tryParse(c.last) ?? 0).toInt());
      }
    }
    yield _River(
      times,
      Float64List.fromList(raw),
      Float64List.fromList(right),
      kind,
    );
  }
}

/// Soil sensors read every 5 minutes, where each value was approved or taken out
/// by hand.
final class _Orchard extends _Series {
  _Orchard(super.times, super.all, this.flags);

  static const approved = 1, takenOut = -2;
  final List<int> flags;

  @override
  (List<List<bool>>, List<bool>) corrections(double noise) => (
    [
      [
        for (var i = 0; i < flags.length; i++)
          all[i].isFinite && flags[i] == takenOut,
      ],
    ],
    [for (final f in flags) f != approved],
  );
}

Stream<_Series> _orchard(Directory root) async* {
  for (final site in ['coarse', 'fine']) {
    final file = root.listSync().whereType<File>().firstWhere(
      (f) => f.path.contains('pecan_${site}_qc.csv'),
    );
    // Some browsers unzip the file and leave its name as it was.
    final head = (await file.openRead(0, 2).first);
    final zipped = head[0] == 0x1f && head[1] == 0x8b;
    final bytes = zipped
        ? file.openRead().transform(gzip.decoder)
        : file.openRead();
    List<String>? titles;
    final times = <int>[];
    final columns = <(int, int, List<double>, List<int>)>[];
    await for (final l
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      final c = l.split(',');
      if (titles == null) {
        titles = c;
        for (final (i, t) in c.indexed) {
          // The eosfd instrument is left out: people approved almost none of it.
          if (!t.endsWith('_qcflag') || t.startsWith('eosfd')) continue;
          final value = c.indexOf(t.substring(0, t.length - 7));
          columns.add((value, i, [], []));
        }
        continue;
      }
      final t = DateTime.parse(c[0]).microsecondsSinceEpoch;
      if (times.isNotEmpty && times.last == t) continue;
      times.add(t);
      for (final (value, flag, values, flags) in columns) {
        values.add(double.tryParse(c[value]) ?? double.nan);
        flags.add(int.tryParse(c[flag]) ?? 0);
      }
    }
    for (final (_, _, values, flags) in columns) {
      yield _Orchard(times, Float64List.fromList(values), flags);
    }
  }
}
