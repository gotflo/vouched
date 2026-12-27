import 'dart:math' as math;
import 'dart:typed_data';

import 'engine.dart';
import 'flags.dart';
import 'gate.dart';
import 'impact.dart';
import 'learn.dart';
import 'reading.dart';
import 'rules.dart';
import 'stats.dart';
import 'summary.dart';
import 'words.dart';

/// The time between two dates, which stops at [longest].
Duration _between(DateTime from, DateTime to) => Duration(
  microseconds: apart(from.microsecondsSinceEpoch, to.microsecondsSinceEpoch),
);

/// Readings in a row with the same problem, or a silence.
final class Episode {
  Episode._(this.reason, this.from, this.to, this.count, this.example);

  /// What is wrong, or null for a silence.
  final Reason? reason;

  /// Whether it is a silence.
  bool get isGap => reason == null;

  /// When it starts and ends.
  final DateTime from, to;

  /// How many readings it holds, 0 for a silence.
  final int count;

  /// The first value concerned, if there is one.
  final double? example;

  /// How long it lasts.
  Duration get length => _between(from, to);

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'what': reason?.name ?? 'gap',
    'from': from.toIso8601String(),
    'to': to.toIso8601String(),
    'count': count,
    if (example?.isFinite ?? false) 'example': example,
  };

  @override
  String toString() => describe();

  /// One line for a report. Without [zone], the time is written as it is, with
  /// no word on its time zone.
  String describe({bool zone = true}) {
    final what = reason?.label ?? 'gap';
    final value = example == null ? '' : ' (${exact(example!)})';
    final iso = from.toIso8601String();
    final when = zone || !from.isUtc ? iso : iso.substring(0, iso.length - 1);
    return switch (count) {
      0 => '$when  $what of ${span(length)}',
      1 => '$when  $what$value',
      _ => '$when  $what$value, $count samples over ${span(length)}',
    };
  }
}

/// A whole series, checked against rules learned from itself.
///
/// Every value is kept with its verdict, in columns, so that a million samples
/// stay light. [report] says it all in plain words.
final class Audit {
  Audit._(this.rules, this.source, this.reversed, int n)
    : _us = List.filled(n, 0),
      _raw = Float64List(n),
      _mask = Uint16List(n),
      _silence = List.filled(n, 0);

  /// Checks [samples]. Give [min] and [max] if you know what is physically
  /// possible, and [placeholders] if the sensor has its own code for
  /// "nothing". Everything else is learned, unless you give [rules].
  factory Audit.of(
    Iterable<Sample> samples, {
    double? min,
    double? max,
    Set<double> placeholders = const {},
    Rules? rules,
    String? source,
  }) {
    final us = <int>[], values = <double>[];
    for (final (time, value) in samples) {
      us.add(time.microsecondsSinceEpoch);
      values.add(value ?? double.nan);
    }
    return Audit.columns(
      us,
      values,
      min: min,
      max: max,
      placeholders: placeholders,
      rules: rules,
      source: source,
    );
  }

  /// The same, for long series already in columns. Times are in microseconds
  /// since 1970, and a missing value is NaN.
  factory Audit.columns(
    List<int> microseconds,
    List<double> values, {
    double? min,
    double? max,
    Set<double> placeholders = const {},
    Rules? rules,
    String? source,
  }) {
    if (microseconds.length != values.length) {
      throw ArgumentError('There must be one time per value.');
    }
    checkRange(min, max);
    // Many loggers write the newest line first.
    final reversed = _isReversed(microseconds);
    final us = reversed ? microseconds.reversed.toList() : microseconds;
    final x = Float64List.fromList(
      reversed ? values.reversed.toList() : values,
    );
    final used =
        rules ?? learn(us, x, min: min, max: max, placeholders: placeholders);
    final a = Audit._(used, source, reversed, x.length);
    var i = 0;
    final engine = Engine(used, (t, raw, mask, silence) {
      a._us[i] = t;
      a._raw[i] = raw;
      a._mask[i] = mask;
      a._silence[i] = silence;
      i++;
    });
    for (var k = 0; k < x.length; k++) {
      engine.add(us[k], x[k]);
    }
    engine.close();
    a._markStuckFromTheStart();
    return a;
  }

  /// A live gate only knows that a value is stuck once it has lasted. Here, the
  /// whole run is known.
  void _markStuckFromTheStart() {
    final stuck = Reason.stuck.bit;
    // These keep the value in the run, the others leave it out.
    final judged = stuck | Reason.spike.bit | Reason.learning.bit;
    var inside = false;
    for (var i = 0; i < length; i++) {
      final doubted = _mask[i] & stuck != 0;
      if (doubted && !inside) {
        for (var k = i - 1; k >= 0; k--) {
          if (_mask[k] & ~judged != 0) {
            continue;
          }
          if (_raw[k] != _raw[i]) break;
          _mask[k] |= stuck;
        }
      }
      if (doubted || _mask[i] == 0) inside = doubted;
    }
  }

  static bool _isReversed(List<int> us) {
    var back = 0, forth = 0;
    for (var i = 1; i < us.length; i++) {
      if (us[i] < us[i - 1]) back++;
      if (us[i] > us[i - 1]) forth++;
    }
    return back > 9 * forth && back > 1;
  }

  /// What the series was checked against, each setting with its reason.
  final Rules rules;

  /// The name of the sensor, if you gave it.
  final String? source;

  /// Whether the samples came newest first. They are then put back in order.
  final bool reversed;

  final List<int> _us, _silence;
  final Float64List _raw;
  final Uint16List _mask;

  /// How many samples there are.
  int get length => _us.length;

  /// The reading at place [i], in order of time.
  Reading operator [](int i) =>
      readingOf(_us[i], _raw[i], _mask[i], _silence[i], source);

  /// Every reading.
  Iterable<Reading> get readings => Iterable.generate(length, (i) => this[i]);

  /// The QARTOD flag of every sample.
  Uint8List get qartod => Uint8List.fromList([
    for (final m in _mask) m & Reason.missing.bit != 0 ? 9 : worstOf(m).qartod,
  ]);

  /// How many samples have each problem. Nothing is listed for the good ones.
  late final Map<Reason, int> counts = () {
    final n = <Reason, int>{};
    for (final m in _mask) {
      if (m == 0) continue;
      for (final r in reasonsOf(m)) {
        n[r] = (n[r] ?? 0) + 1;
      }
    }
    return n;
  }();

  /// How many samples have this [quality].
  int count(Quality quality) =>
      _mask.where((m) => worstOf(m) == quality).length;

  /// Everything that happened, in order of time: silences, and problems
  /// gathered when they follow one another.
  late final List<Episode> episodes = _episodes();

  List<Episode> _episodes() {
    DateTime at(int i) =>
        DateTime.fromMicrosecondsSinceEpoch(_us[i], isUtc: true);
    final found = <Episode>[];
    var i = 0;
    while (i < length) {
      if (_silence[i] > 0) {
        found.add(Episode._(null, _heardBefore(i), at(i), 0, null));
      }
      final m = _mask[i] & ~Reason.learning.bit;
      if (m == 0) {
        i++;
        continue;
      }
      var end = i + 1;
      while (end < length &&
          _silence[end] == 0 &&
          _mask[end] & ~Reason.learning.bit == m) {
        end++;
      }
      final value = _raw[i];
      found.add(
        Episode._(
          reasonsOf(m).first,
          at(i),
          at(end - 1),
          end - i,
          value.isNaN ? null : value,
        ),
      );
      i = end;
    }
    return found;
  }

  /// When the silence that ends at place [i] started. Past the longest time
  /// that can be counted, it is the sample before.
  DateTime _heardBefore(int i) => DateTime.fromMicrosecondsSinceEpoch(
    _silence[i] < longest || i == 0 ? _us[i] - _silence[i] : _us[i - 1],
    isUtc: true,
  );

  /// Sums up a part of the series, or all of it. See [Summary.of].
  Summary summary({DateTime? from, DateTime? to, double minCoverage = 0.5}) {
    if (length == 0) throw StateError('There is no sample.');
    return Summary.of(
      readings,
      from: from ?? _start,
      to: to ?? _end,
      cadence: rules.cadence,
      gap: rules.gap,
      minCoverage: minCoverage,
    );
  }

  /// What the checks change to the mean, the highest and the lowest value, over
  /// the whole series or from [from] up to [to].
  Impact impact({DateTime? from, DateTime? to}) {
    final after = summary(from: from, to: to, minCoverage: 0);
    final before = Summary.of(
      [
        for (var i = 0; i < length; i++)
          readingOf(
            _us[i],
            _raw[i],
            _raw[i].isFinite ? 0 : _mask[i],
            0,
            source,
          ),
      ],
      from: from ?? _start,
      to: to ?? _end,
      cadence: rules.cadence,
      gap: rules.gap,
      minCoverage: 0,
    );
    return Impact(before, after);
  }

  /// The same series in order of time, when the clock was set back on the way.
  late final Audit? _sorted = () {
    final kept = [
      for (var i = 0; i < length; i++)
        if (_mask[i] & Reason.timeBackwards.bit == 0) i,
    ];
    var back = false;
    for (var k = 1; k < kept.length && !back; k++) {
      back = _us[kept[k]] < _us[kept[k - 1]];
    }
    if (!back) return null;
    kept.sort((a, b) {
      final time = _us[a].compareTo(_us[b]);
      return time != 0 ? time : a.compareTo(b);
    });
    final gap = rules.gap?.inMicroseconds;
    final a = Audit._(rules, source, false, kept.length);
    for (final (k, i) in kept.indexed) {
      a._us[k] = _us[i];
      a._raw[k] = _raw[i];
      a._mask[k] = _mask[i];
      final since = k == 0 ? 0 : apart(a._us[k - 1], a._us[k]);
      a._silence[k] = gap != null && since > gap ? since : 0;
    }
    return a;
  }();

  /// The earliest sample. It is not the first one when the clock was set back.
  DateTime get _start =>
      DateTime.fromMicrosecondsSinceEpoch(_us.reduce(math.min), isUtc: true);

  /// The latest sample, for the same reason.
  DateTime get _last =>
      DateTime.fromMicrosecondsSinceEpoch(_us.reduce(math.max), isUtc: true);

  /// When the latest sample stops counting.
  DateTime get _end {
    final last = _last.microsecondsSinceEpoch;
    var together = 1;
    while (together < length && _us[length - 1 - together] == last) {
      together++;
    }
    final usual = rules.cadence ?? const Duration(seconds: 1);
    final lasts = (rules.sharedTimes ? usual * together : usual).inMicroseconds;
    return DateTime.fromMicrosecondsSinceEpoch(
      lasts < apart(last, latest) ? last + lasts : latest,
      isUtc: true,
    );
  }

  /// Cuts the series into windows of [size] and sums up each of them.
  ///
  /// They start on round times in UTC, counted from 1970: an hour starts at
  /// 10:00, a day at midnight, seven days on a Thursday. A window with nothing
  /// but silence is left out: [episodes] holds the gaps.
  Iterable<Summary> windows(Duration size, {double minCoverage = 0.5}) sync* {
    if (size <= Duration.zero) throw ArgumentError('The window is empty.');
    if (length == 0) return;
    if (_sorted case final sorted?) {
      yield* sorted.windows(size, minCoverage: minCoverage);
      return;
    }
    final step = size.inMicroseconds;
    int opening(int us) => us - us % step;
    var i = 0;
    var start = opening(_us.first);
    while (i < length) {
      // The last window stops with the dates themselves.
      final end = step < apart(start, latest) ? start + step : latest;
      if (end <= start) return;
      var to = i;
      while (to < length && _us[to] < end) {
        to++;
      }
      if (to == i && _silence[i] > 0) {
        // Nothing until the next sample, which may be years away.
        final next = opening(_us[i]);
        final quiet =
            _heardBefore(i).microsecondsSinceEpoch +
            (rules.cadence?.inMicroseconds ?? 0);
        if (next > start && start >= quiet) {
          start = next;
          continue;
        }
      }
      yield Summary.of(
        // One more on each side, to know where the edges stand.
        [for (var k = i > 0 ? i - 1 : 0; k <= to && k < length; k++) this[k]],
        from: DateTime.fromMicrosecondsSinceEpoch(start, isUtc: true),
        to: DateTime.fromMicrosecondsSinceEpoch(end, isUtc: true),
        cadence: rules.cadence,
        gap: rules.gap,
        minCoverage: minCoverage,
      );
      i = to;
      start = end;
    }
  }

  /// A plain map, ready for `jsonEncode`. It holds the report, not the data.
  Map<String, Object?> toJson() => {
    'source': ?source,
    'samples': length,
    if (length > 0) ...{
      'from': _start.toIso8601String(),
      'to': _last.toIso8601String(),
      'coverage': summary(minCoverage: 0).coverage,
    },
    for (final q in Quality.values) q.name: count(q),
    'reasons': {for (final e in counts.entries) e.key.name: e.value},
    'gaps': episodes.where((e) => e.isGap).length,
    if (length > 0) 'impact': impact().toJson(),
    if (reversed) 'reversed': true,
    'rules': rules.toJson(),
    'episodes': [for (final e in episodes) e.toJson()],
  };

  @override
  String toString() =>
      'Audit(${source == null ? '' : '$source, '}$length samples, '
      '${count(Quality.good)} good)';

  /// Everything there is to know, in plain English. For a person: a program
  /// reads [toJson].
  String report() {
    if (length == 0) return 'No sample.';
    final b = StringBuffer();
    final good = count(Quality.good);
    final whole = summary(minCoverage: 0);
    if (source != null) b.writeln(source);
    b
      ..writeln(
        '$length samples over ${span(_between(whole.from, whole.to))}, '
        '${percent(good / length)} good',
      )
      ..writeln('${percent(whole.coverage)} of the time was really measured');
    if (reversed) b.writeln('The newest came first: put back in order');
    final gaps = episodes.where((e) => e.isGap).toList();
    if (counts.isNotEmpty || gaps.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Found');
      if (gaps.isNotEmpty) {
        final lost = gaps.fold(0.0, (d, e) => d + e.length.inMicroseconds);
        final all = Duration(
          microseconds: lost < longest ? lost.round() : longest,
        );
        b.writeln('  gap: ${gaps.length}, ${span(all)} in all');
      }
      for (final r in Reason.values) {
        if (counts[r] case final n?) b.writeln('  ${r.label}: $n');
      }
      final changes = impact().changes;
      if (changes.isNotEmpty) {
        b
          ..writeln()
          ..writeln('Without what was found');
        for (final c in changes) {
          b.writeln('  $c');
        }
      }
    }
    b
      ..writeln()
      ..writeln('Settings');
    for (final s in rules.settings) {
      b.writeln('  $s');
    }
    if (rules.questions.isNotEmpty) {
      b
        ..writeln()
        ..writeln('For you to answer');
      for (final q in rules.questions) {
        b.writeln('  $q');
      }
    }
    return b.toString().trimRight();
  }
}
