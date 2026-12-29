import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'engine.dart';
import 'flags.dart';
import 'gate.dart';
import 'impact.dart';
import 'learn.dart';
import 'reading.dart';
import 'rules.dart';
import 'sight.dart';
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

/// A stay far from the usual level, between two large jumps.
final class Excursion {
  /// Says when the signal left, and when it was back.
  const Excursion(this.from, this.to, this.count, this.level, this.usual);

  /// When the signal left, and when it was back.
  final DateTime from, to;

  /// How many values are far away.
  final int count;

  /// The middle of these values, and the usual level around them.
  final double level, usual;

  /// How long it lasts.
  Duration get length => _between(from, to);

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'from': from.toIso8601String(),
    'to': to.toIso8601String(),
    'count': count,
    'level': level,
    'usual': usual,
  };

  @override
  String toString() => describe();

  /// One line for a report. Without [zone], the time is written as it is, with
  /// no word on its time zone.
  String describe({bool zone = true}) {
    final iso = from.toIso8601String();
    final when = zone || !from.isUtc ? iso : iso.substring(0, iso.length - 1);
    return '$when  about ${number(level)} for ${span(length)}, '
        'usually about ${number(usual)}';
  }
}

/// Readings made when they are asked for, so that a sum over millions of them
/// takes no room.
final class _Readings extends ListBase<Reading> {
  _Readings(this._first, int end, this._read) : _length = end - _first;

  final int _first, _length;
  final Reading Function(int) _read;

  // A sum looks at two neighbours, several times each.
  final _made = <Reading?>[null, null], _places = [-1, -1];

  @override
  int get length => _length;

  @override
  Reading operator [](int i) {
    RangeError.checkValidIndex(i, this);
    final slot = i & 1;
    if (_places[slot] == i) return _made[slot]!;
    _places[slot] = i;
    return _made[slot] = _read(_first + i);
  }

  @override
  set length(int _) => throw UnsupportedError('These readings cannot change.');

  @override
  void operator []=(int _, Reading _) =>
      throw UnsupportedError('These readings cannot change.');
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
  /// "nothing". Everything else is learned, unless you give [rules]: then these
  /// three are added to them.
  ///
  /// What is surely wrong is left out of the results. What is only doubtful is
  /// marked and stays in, and [toReview] says where to look. [leaveOut] changes
  /// that.
  ///
  /// Give the samples in the order they were read, oldest or newest first. A
  /// time that goes back is refused.
  factory Audit.of(
    Iterable<Sample> samples, {
    double? min,
    double? max,
    Set<double> placeholders = const {},
    LeaveOut? leaveOut,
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
      leaveOut: leaveOut,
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
    LeaveOut? leaveOut,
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
    var used =
        rules?.copyWith(
          min: min,
          max: max,
          placeholders: placeholders.isEmpty
              ? null
              : {...rules.placeholders, ...placeholders},
        ) ??
        learn(us, x, min: min, max: max, placeholders: placeholders);
    if (leaveOut != null) used = used.copyWith(leaveOut: leaveOut);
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
    final judged = _doubted;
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
      // Once the end of a run is left out, so is all of it.
      if (doubted && _mask[i] & leftOut != 0) {
        for (var k = i - 1; k >= 0; k--) {
          if (_mask[k] & ~judged != 0) continue;
          if (_raw[k] != _raw[i] || _mask[k] & leftOut != 0) break;
          _mask[k] |= leftOut;
        }
      }
      if (doubted || _mask[i] == 0) inside = doubted;
    }
  }

  /// The verdicts that leave a value in the signal, only doubted.
  static final _doubted =
      Reason.stuck.bit | Reason.spike.bit | Reason.learning.bit | leftOut;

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

  /// The reading at place [i], in the order they were read, oldest first.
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

  /// The same, for those left out of the results.
  late final Map<Reason, int> _out = () {
    final n = <Reason, int>{};
    for (final m in _mask) {
      if (worstOf(m) != Quality.refused) continue;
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
        final since = _heardBefore(i);
        // From a clock not set to the right time, nothing was silent.
        if (!since.isBefore(_start) && !at(i).isAfter(_last)) {
          found.add(Episode._(null, since, at(i), 0, null));
        }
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
      _Readings(0, length, (i) => this[i]),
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
    if (length == 0) throw StateError('There is no sample.');
    return _impact(0, length, from ?? _start, to ?? _end, refused: true);
  }

  /// The same, when only the samples from place [first] up to [end] matter.
  /// Without [refused], it is the marked values that make the difference: both
  /// sides leave out what cannot be used, and the second one all that is marked.
  Impact _impact(
    int first,
    int end,
    DateTime from,
    DateTime to, {
    required bool refused,
  }) {
    Summary sum(Reading Function(int) read) => Summary.of(
      _Readings(first, end, read),
      from: from,
      to: to,
      cadence: rules.cadence,
      gap: rules.gap,
      minCoverage: 0,
    );
    return Impact(
      sum(
        (i) => readingOf(
          _us[i],
          _raw[i],
          _raw[i].isFinite && (refused || _isUsable(i)) ? 0 : _mask[i],
          0,
          source,
        ),
      ),
      sum(
        (i) => refused || _mask[i] & ~Reason.learning.bit == 0
            ? this[i]
            : readingOf(_us[i], _raw[i], _mask[i] | leftOut, 0, source),
      ),
    );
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

  /// The earliest sample and the latest. They are not the first and the last
  /// when the clock was set back, nor those of a clock that was not set.
  late final (DateTime, DateTime) _dates = () {
    final (from, to) = usualDates(_us);
    int? low, high;
    for (final t in _us) {
      if (t < from || t > to) continue;
      if (low == null || t < low) low = t;
      if (high == null || t > high) high = t;
    }
    return (
      DateTime.fromMicrosecondsSinceEpoch(low!, isUtc: true),
      DateTime.fromMicrosecondsSinceEpoch(high!, isUtc: true),
    );
  }();

  DateTime get _start => _dates.$1;
  DateTime get _last => _dates.$2;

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
    if (_sorted case final sorted?) {
      yield* sorted.windows(size, minCoverage: minCoverage);
      return;
    }
    for (final (first, end, from, to) in _slices(size)) {
      yield Summary.of(
        // One more on each side, to know where the edges stand.
        _Readings(
          math.max(0, first - 1),
          math.min(length, end + 1),
          (i) => this[i],
        ),
        from: DateTime.fromMicrosecondsSinceEpoch(from, isUtc: true),
        to: DateTime.fromMicrosecondsSinceEpoch(to, isUtc: true),
        cadence: rules.cadence,
        gap: rules.gap,
        minCoverage: minCoverage,
      );
    }
  }

  /// The windows of [size] that hold something: the first sample and the one
  /// after the last, then when the window starts and ends.
  Iterable<(int, int, int, int)> _slices(Duration size) sync* {
    if (length == 0) return;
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
      yield (i, to, start, end);
      i = to;
      start = end;
    }
  }

  /// What these checks can see in this signal, and so what they cannot.
  late final Sight sight = () {
    final values = <double>[], starts = <int>[];
    var cut = true;
    for (var i = 0; i < length; i++) {
      if (_silence[i] > 0) cut = true;
      if (_mask[i] & ~_doubted != 0) continue;
      if (cut) starts.add(values.length);
      cut = false;
      values.add(_raw[i]);
    }
    return look(rules, Float64List.fromList(values), starts);
  }();

  /// Whether the sensor gave a value there, wrong or not.
  bool _isUsable(int i) =>
      _mask[i] & (refusing | Reason.maybePlaceholder.bit) == 0;

  /// The times when the signal jumps to a level far from its usual one, and does
  /// not stay: a sensor out of its water, a loose wire, or a real event. One
  /// sensor alone cannot tell, so these values are kept, and a person decides.
  ///
  /// A jump is large when it is more than twice what the signal usually covers
  /// in a day, or in an hour or a minute for a short series, and at least 20
  /// times the noise. The usual level is
  /// the one of the 30 days around, or hours, or minutes: a level that lasts as
  /// long is the usual one. Two stays less than a day apart are one.
  late final List<Excursion> excursions =
      _sorted?.excursions ?? _findExcursions();

  List<Excursion> _findExcursions() {
    final size = _usualWindow;
    if (size == null) return const [];
    final usual = _usuallyCovers(size);
    if (usual <= 0) return const [];
    final large = math.max(2 * usual, 20 * (rules.spike?.floor ?? 0));
    final step = size.inMicroseconds, around = 30 * step;
    bool isKept(int i) =>
        _mask[i] & ~(Reason.learning.bit | Reason.stuck.bit) == 0;
    double middle(Iterable<int> places) =>
        median([for (final i in places) _raw[i]]..sort());

    final parts = <int>[], middles = <double>[];
    for (final (first, end, from, _) in _slices(size)) {
      final some = [
        for (var i = first; i < end; i++)
          if (isKept(i)) i,
      ];
      if (some.isEmpty) continue;
      parts.add(from);
      middles.add(middle(some));
    }
    double level(int from, int to) => median(
      [
        for (
          var p = _firstAfter(parts, from - around - step);
          p < parts.length && parts[p] <= to + around;
          p++
        )
          middles[p],
      ]..sort(),
    );

    final at = [
      for (var i = 0; i < length; i++)
        if (isKept(i)) i,
    ];
    final stays = <({int from, int to, double usual})>[];
    var from = 0;
    for (var k = 1; k <= at.length; k++) {
      if (k < at.length && (_raw[at[k]] - _raw[at[k - 1]]).abs() <= large) {
        continue;
      }
      final start = _us[at[from]], end = _us[at[k - 1]];
      // What starts the series, or ends it, may be another usual level.
      final whole = apart(_us[at.first], _us[at.last]);
      final short = from == 0 || k == at.length ? whole ~/ 10 : around;
      if (k - from < at.length && end - start <= math.min(short, around)) {
        final here = level(start, end);
        if ((middle(at.getRange(from, k)) - here).abs() > large / 2) {
          if (stays.isNotEmpty && start - _us[at[stays.last.to - 1]] < step) {
            stays.last = (
              from: stays.last.from,
              to: k,
              usual: stays.last.usual,
            );
          } else {
            stays.add((from: from, to: k, usual: here));
          }
        }
      }
      from = k;
    }
    DateTime time(int us) =>
        DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);
    return [
      for (final s in stays)
        () {
          final away = [
            for (final i in at.getRange(s.from, s.to))
              if ((_raw[i] - s.usual).abs() > large / 2) i,
          ];
          return Excursion(
            time(_us[at[s.from]]),
            s.to < at.length ? time(_us[at[s.to]]) : _end,
            away.length,
            middle(away),
            s.usual,
          );
        }(),
    ];
  }

  /// The place of the first of these [times], in order, that is not before [t].
  static int _firstAfter(List<int> times, int t) {
    var low = 0, high = times.length;
    while (low < high) {
      final half = (low + high) >> 1;
      times[half] < t ? low = half + 1 : high = half;
    }
    return low;
  }

  /// What the good values usually cover in a part of this [size].
  double _usuallyCovers(Duration size) {
    final covered = <double>[];
    for (final (first, end, _, _) in _slices(size)) {
      var low = double.infinity, high = double.negativeInfinity;
      for (var i = first; i < end; i++) {
        if (_mask[i] & ~Reason.learning.bit != 0) continue;
        low = math.min(low, _raw[i]);
        high = math.max(high, _raw[i]);
      }
      if (high >= low) covered.add(high - low);
    }
    return covered.isEmpty ? 0 : median(covered..sort());
  }

  /// The parts of the series whose results depend on what the checks doubted,
  /// the most affected first: where a person should look, and decide. A spike
  /// that was left out counts too. A code for "nothing", a value outside the
  /// range and a time that goes back leave no doubt, and do not. Neither does a
  /// code that may mean "nothing": one answer settles them all, and
  /// [Rules.questions] asks for it.
  ///
  /// A part is listed when its highest value, its lowest or its mean moves by
  /// more than [least] of what the signal usually covers in such a part. Its
  /// length is a day, or another round time if the series is too short or too
  /// slow for days, unless you give a [window]. Parts in a row with no value
  /// left are given as one.
  List<Review> toReview({Duration? window, double least = 0.1}) {
    if (_sorted case final sorted?) {
      return sorted.toReview(window: window, least: least);
    }
    if (!(least >= 0)) throw RangeError.value(least, 'least', 'Below 0');
    final size = window ?? _usualWindow;
    if (size == null || length == 0) return const [];
    if (size <= Duration.zero) throw ArgumentError('The window is empty.');
    final usual = _usuallyCovers(size);
    Review? over(int first, int end, int from, int to) {
      final start = DateTime.fromMicrosecondsSinceEpoch(from, isUtc: true);
      final stop = DateTime.fromMicrosecondsSinceEpoch(to, isUtc: true);
      // One more on each side, to know where the edges stand.
      final change = _impact(
        math.max(0, first - 1),
        math.min(length, end + 1),
        start,
        stop,
        refused: false,
      );
      final share = usual > 0
          ? change.size / usual
          : change.size > 0
          ? double.infinity
          : 0.0;
      return share > least ? Review(start, stop, change, share) : null;
    }

    final found = <Review>[];
    // Parts in a row with nothing left are one and the same trouble.
    (int, int, int, int)? empty;
    for (final (first, end, from, to) in _slices(size)) {
      var doubt = false;
      for (var i = first; i < end && !doubt; i++) {
        doubt = _mask[i] & ~Reason.learning.bit != 0 && _isUsable(i);
      }
      final part = doubt ? over(first, end, from, to) : null;
      if (part == null || part.impact.after.mean.value != null) {
        empty = null;
        if (part != null) found.add(part);
        continue;
      }
      if (empty case (
        final before,
        _,
        final since,
        final until,
      ) when until == from) {
        empty = (before, end, since, to);
        found.last = over(before, end, since, to) ?? part;
      } else {
        empty = (first, end, from, to);
        found.add(part);
      }
    }
    // Two parts touched alike differ by the last bits, which are not the same on
    // every machine. Then the first one in time comes first.
    double rank(Review r) => r.share.isFinite
        ? double.parse(r.share.toStringAsPrecision(9))
        : r.share;
    return found..sort((a, b) {
      final order = rank(b).compareTo(rank(a));
      return order != 0 ? order : a.from.compareTo(b.from);
    });
  }

  /// The first of the usual lengths that cuts the series into three parts at
  /// least, with ten samples in each. Null when there is none.
  Duration? get _usualWindow {
    if (length == 0) return null;
    final whole = _between(_start, _last);
    final step = rules.cadence ?? Duration.zero;
    for (final size in const [
      Duration(days: 1),
      Duration(hours: 1),
      Duration(minutes: 10),
      Duration(minutes: 1),
      Duration(seconds: 10),
      Duration(seconds: 1),
      // For a sensor read a few times a day, or a few times a month.
      Duration(days: 30),
      Duration(days: 365),
    ]) {
      if (whole >= size * 3 && step * 10 <= size) return size;
    }
    return null;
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
    'left_out': {for (final e in _out.entries) e.key.name: e.value},
    'gaps': episodes.where((e) => e.isGap).length,
    if (length > 0) 'impact': impact().toJson(),
    'sight': sight.toJson(),
    'review': [for (final r in toReview()) r.toJson()],
    'excursions': [for (final e in excursions) e.toJson()],
    if (reversed) 'reversed': true,
    'rules': rules.toJson(),
    'episodes': [for (final e in episodes) e.toJson()],
  };

  /// What became of the [n] values marked for this reason, when it can differ.
  String _fate(Reason r, int n) {
    if (r.quality != Quality.suspect || r == Reason.timeRepeated) return '';
    return switch (_out[r] ?? 0) {
      0 => ', kept',
      final out when out == n => ', left out',
      final out => ', $out left out',
    };
  }

  @override
  String toString() =>
      'Audit(${source == null ? '' : '$source, '}$length samples, '
      '${count(Quality.good)} good)';

  /// Everything there is to know, in plain English. For a person: a program
  /// reads [toJson]. Without [zone], times are written as they are, with no word
  /// on their time zone.
  String report({bool zone = true}) {
    if (length == 0) return 'No sample.';
    final b = StringBuffer();
    final good = count(Quality.good);
    final whole = summary(minCoverage: 0);
    // Good only stands for the checks that could be made.
    final off = [
      if (rules.learned) ...[
        if (rules.spike == null) 'spikes',
        if (rules.stuckAfter == null) 'stuck values',
        if (rules.gap == null) 'silences',
      ],
    ];
    if (source != null) b.writeln(source);
    b
      ..writeln(
        '$length ${length == 1 ? 'sample' : 'samples'} over ${span(_between(whole.from, whole.to))}, '
        '${percent(good / length)} good'
        '${off.isEmpty ? '' : ', without looking for ${off.join(' or ')}'}',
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
        if (counts[r] case final n?) {
          b.writeln('  ${r.label}: $n${_fate(r, n)}');
        }
      }
      final changes = impact().changes;
      if (changes.isNotEmpty) {
        b
          ..writeln()
          ..writeln('Without what was left out');
        for (final c in changes) {
          b.writeln('  $c');
        }
      }
    }
    final review = toReview();
    if (review.isNotEmpty) {
      b
        ..writeln()
        ..writeln(
          'Look here first: what changes if the marked values are wrong',
        );
      for (final r in review.take(5)) {
        b.writeln('  ${r.describe(zone: zone)}');
      }
      if (review.length > 5) {
        b.writeln('  and ${review.length - 5} more: see toReview');
      }
      // Nobody looks at every day of a year.
      final parts = (_sorted ?? this)._slices(_usualWindow!).length;
      if (review.length > 5 && review.length > 0.2 * parts) {
        const faults = {'events', 'many_spikes'};
        final asked = rules.questions.any((q) => faults.contains(q.about));
        b.writeln(
          '  That is ${percent(review.length / parts)} of the series: '
          '${asked ? 'answer the questions below first' : 'these checks may not suit it'}',
        );
      }
    }
    if (excursions.isNotEmpty) {
      b
        ..writeln()
        ..writeln(
          'Far from the usual level for a while, and kept: is it real?',
        );
      for (final e in excursions.take(5)) {
        b.writeln('  ${e.describe(zone: zone)}');
      }
      if (excursions.length > 5) {
        b.writeln('  and ${excursions.length - 5} more: see excursions');
      }
    }
    b
      ..writeln()
      ..writeln('What it can see here');
    for (final line in sight.lines) {
      b.writeln('  $line');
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
