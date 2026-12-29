import 'dart:math' as math;
import 'dart:typed_data';

import 'engine.dart';
import 'flags.dart';
import 'reading.dart';
import 'rules.dart';
import 'stats.dart';
import 'words.dart';

/// Below this, nothing serious can be learned.
const fewestToLearn = 30;

const _second = Duration.microsecondsPerSecond;

/// The highest limit a spike check can have, in robust deviations.
const _highest = 5.0;

/// In microseconds since 1970.
const _year2000 = 946684800 * _second;

/// Codes that loggers and sensors write when they have nothing to say, and that
/// are hardly ever a real value. The value -127 is what a disconnected DS18B20
/// thermometer gives through its most used library, and the last one is the
/// filler of NetCDF files.
final _codes = <double>{
  -99, -99.9, -99.99, -127, -999, -999.9, -999.99, -9999, -9999.9, -99999, //
  -32768, 1e20, 1e30, 9.969209968386869e36,
};

/// Codes just as common, that a sensor may also really measure: 999 ppm, or
/// 65535 at the top of its scale.
final _maybeCodes = <double>{
  999, 999.9, 999.99, 9999, 9999.9, 99999, 32767, 65535, 6999, 7999, //
};

/// From when to when the samples are dated, but for a few dated far from all the
/// others: a clock that was not set writes 1970 or 2000.
(int, int) usualDates(List<int> us) {
  final every = math.max(1, us.length ~/ 4096);
  final some = [for (var i = 0; i < us.length; i += every) us[i]]..sort();
  final cut = some.length ~/ 20;
  if (cut == 0) return (earliest, latest);
  final low = some[cut], high = some[some.length - 1 - cut];
  final whole = apart(low, high);
  if (whole == 0 || whole > latest ~/ 100) return (earliest, latest);
  return (low - 10 * whole, high + 10 * whole);
}

/// Works out the rules that suit these samples. Times are in microseconds, a
/// missing value is NaN.
Rules learn(
  List<int> us,
  Float64List values, {
  double? min,
  double? max,
  Set<double> placeholders = const {},
  LeaveOut leaveOut = LeaveOut.sure,
}) {
  final settings = <Setting>[rangeSetting(min, max)];
  final questions = <Question>[];

  final found = _findCodes(values, placeholders);
  final codes = {...placeholders, ...found.where(_codes.contains)};
  final doubtful = found.difference(codes);
  if (codes.isNotEmpty) {
    final given = placeholders.length == codes.length;
    settings.add(
      Setting(
        'placeholder',
        given ? Decided.declared : Decided.learned,
        given
            ? 'said to mean "nothing": ${codes.map(exact).join(', ')}'
            : 'known to mean "nothing": ${codes.map(exact).join(', ')}, '
                  'far from every other value',
        method: 'placeholder.known',
      ),
    );
  }
  for (final code in doubtful) {
    questions.add(
      Question(
        'code',
        '${exact(code)} appears ${_times(values.where((v) => v == code).length)}'
            ', far from every other value. Is it a code for "nothing", the end of '
            'the scale, or a real value? If it is not real, declare it as a '
            'placeholder. If it is real, leave out nothing.',
      ),
    );
  }

  bool usable(double v) =>
      v.isFinite &&
      !codes.contains(v) &&
      !doubtful.contains(v) &&
      (min == null || v >= min) &&
      (max == null || v <= max);
  final at = <int>[
    for (var i = 0; i < values.length; i++)
      if (usable(values[i])) i,
  ];
  if (at.length < fewestToLearn) {
    return Rules(
      min: min,
      max: max,
      placeholders: codes,
      doubtful: doubtful,
      leaveOut: leaveOut,
      learned: false,
      settings: [
        ...settings,
        Setting(
          'learning',
          Decided.off,
          '${at.length} usable samples, $fewestToLearn are needed',
        ),
      ],
      questions: questions,
    );
  }

  final timing = _Timing.of([for (final i in at) us[i]]);
  settings.addAll(timing.settings);
  questions.addAll(timing.questions);

  final x = Float64List.fromList([for (final i in at) values[i]]);
  final levels = _Levels.of(x);
  final stuck = _stuck(x, levels, questions);
  settings.add(stuck.setting);
  if (levels.values.length == 1) {
    questions.add(
      Question(
        'constant',
        'The value is always ${exact(x.first)}. Is the sensor stuck, or is the '
            'signal really that steady?',
      ),
    );
  }
  if (_zeroStandsApart(levels.values)) {
    questions.add(
      Question(
        'zero',
        '0 appears ${_times(x.where((v) => v == 0).length)}, far from every '
            'other value. Does it mean "no signal"? If so, declare it as a '
            'placeholder.',
      ),
    );
  }
  if (_twoGroups(x, levels.values) case (final low, final high)?) {
    // A wind vane that points north reads 358, then 2.
    final turns =
        levels.values.first >= 0 &&
        levels.values.last <= 360 &&
        low < 90 &&
        high > 270;
    questions.add(
      turns
          ? Question(
              'direction',
              'The values keep going back and forth between about '
                  '${number(low)} and about ${number(high)}, and stay from 0 '
                  'to 360. Is it a direction in degrees? Then 359 and 1 are '
                  'neighbours, which the spike check and the means do not '
                  'know.',
            )
          : Question(
              'two_sensors',
              'The values keep going back and forth between about '
                  '${number(low)} and about ${number(high)}. Are two sensors '
                  'mixed in this series?',
            ),
    );
  }

  final spike = _spike(
    [for (final i in at) us[i]],
    x,
    levels,
    timing.gap?.inMicroseconds,
    // A signal that rests, such as rain, speaks in short peaks.
    longest: stuck.rest == null ? 3 : 1,
  );
  settings.add(spike.setting);
  if (spike.question case final question?) questions.add(question);
  var rule = spike.rule;
  if (rule != null) {
    final marks = _Marks([for (final i in at) us[i]], x, rule, timing);
    final events = rule.longest > 1 && marks.eventsComeBack;
    final often = rule.sure && !events && stuck.rest == null
        ? marks.farAway
        : 0;
    if (events) {
      questions.add(
        const Question(
          'short_events',
          'Short peaks of the same size keep coming back, two or three values '
              'wide. They are taken for the signal, such as a pump that starts. '
              'If they are faults, set "longest" to 3 in the spike rule.',
        ),
      );
    }
    if (often != 0) {
      questions.add(
        Question(
          'events',
          '${_times(often.abs())}, the value goes far ${often > 0 ? 'above' : 'below'} '
              'the others and comes back at once. Is it real, such as a door '
              'that opens, a shower or a sprint? Then change nothing. Is the '
              'sensor often wrong, such as one that gets dirty? Then leave out '
              'all that is marked.',
        ),
      );
    }
    rule = SpikeRule(
      limit: rule.limit,
      floor: rule.floor,
      before: rule.before,
      after: rule.after,
      slope: rule.slope,
      longest: events ? 1 : rule.longest,
      sure: rule.sure && !events && often == 0 && stuck.rest == null,
    );
  }

  return Rules(
    cadence: timing.cadence,
    gap: timing.gap,
    min: min,
    max: max,
    placeholders: codes,
    doubtful: doubtful,
    spike: rule,
    stuckAfter: stuck.after,
    restsAt: stuck.rest,
    sharedTimes: timing.shared,
    leaveOut: leaveOut,
    settings: settings,
    questions: questions,
  );
}

/// What [rule] marks in the values it was learned from: faults, or events that
/// this signal is there to tell?
final class _Marks {
  _Marks(this.us, this.x, this.rule, this.timing);

  final List<int> us;
  final Float64List x;
  final SpikeRule rule;
  final _Timing timing;

  /// Whether enough steps are larger than [far] for a second reading of the
  /// signal to be worth its time.
  bool _jumps(double far, int fewest) {
    var n = 0;
    for (var i = 1; i < x.length; i++) {
      if ((x[i] - x[i - 1]).abs() > far && ++n >= fewest) return true;
    }
    return false;
  }

  late final List<int> _masks = () {
    final masks = List.filled(x.length, 0);
    var n = 0;
    final engine = Engine(
      Rules(
        cadence: timing.cadence,
        gap: timing.gap,
        sharedTimes: timing.shared,
        spike: rule,
      ),
      (_, _, mask, _) => masks[n++] = mask,
    );
    for (var i = 0; i < x.length; i++) {
      engine.add(us[i], x[i]);
    }
    engine.close();
    return masks;
  }();

  /// How many times the value goes surely far away on the same side, when that is
  /// too often for accidents: more than 0 if it goes up, less if it goes down.
  int get farAway {
    if (!_jumps(sureSpike * rule.limit * rule.floor, fewestEvents)) return 0;
    var up = 0, down = 0;
    for (var i = 1; i < x.length; i++) {
      if (_masks[i] & leftOut == 0 || _masks[i - 1] & leftOut != 0) continue;
      x[i] > x[i - 1] ? up++ : down++;
    }
    final most = math.max(up, down);
    if (most < fewestEvents || most * eventsIn <= x.length) return 0;
    return up >= down ? up : -down;
  }

  /// Whether the runs of two or three marked values look like one event that
  /// keeps coming back: same side, same size. Faults come in all sizes.
  bool get eventsComeBack {
    const fewest = 5;
    if (!_jumps(runTimes * rule.limit * rule.floor / 2, 2 * fewest)) {
      return false;
    }
    bool marked(int i) => _masks[i] & Reason.spike.bit != 0;
    final sizes = <double>[];
    for (var i = 1; i + 3 < x.length; i++) {
      if (!marked(i) || marked(i - 1)) continue;
      var to = i;
      while (to + 1 < x.length && marked(to + 1)) {
        to++;
      }
      if (to > i && to < i + rule.longest && to + 1 < x.length) {
        final top = [for (var k = i; k <= to; k++) x[k]]..sort();
        sizes.add(median(top) - (x[i - 1] + x[to + 1]) / 2);
      }
      i = to;
    }
    if (sizes.length < fewest) return false;
    sizes.sort();
    final usual = median(sizes);
    final alike = sizes.where((s) => (s - usual).abs() <= 0.15 * usual.abs());
    return alike.length >= 0.8 * sizes.length;
  }
}

String _times(int n) => n == 1 ? 'once' : '$n times';

/// The values that look like a code for "nothing": those of the lists, then the
/// ends of the signal, since each maker has its own code. The lowest and the
/// highest value may be one when they keep coming back, always the same. A 0
/// is left to a question: it is also how many devices say that they are off.
Set<double> _findCodes(Float64List values, Set<double> declared) {
  final usable = [
    for (final v in values)
      if (v.isFinite && !declared.contains(v)) v,
  ];
  bool listed(double v) => _codes.contains(v) || _maybeCodes.contains(v);
  final known = _standingApart(usable, {...usable.where(listed)});
  final rest = known.isEmpty
      ? usable
      : [
          for (final v in usable)
            if (!known.contains(v)) v,
        ];
  if (rest.isEmpty) return known;
  // A signal at rest most of the time, such as rain, speaks in far values.
  final ordered = Float64List.fromList(rest)..sort();
  // A sensor broken most of the time writes its code more often than anything
  // else. A value that holds half of the signal is rather where it rests, but
  // not when it is the only one below 0.
  final first = ordered.first;
  final next = ordered.indexWhere((v) => v > first);
  if (first < 0 &&
      first == first.roundToDouble() &&
      next > rest.length / 2 &&
      ordered[next] >= 0 &&
      _comesFromNowhere(rest, ordered, first)) {
    return {...known, first};
  }
  if (quantile(ordered, 0.25) == quantile(ordered, 0.75)) return known;
  // Makers choose whole numbers.
  final ends = {ordered.first, ordered.last}
    ..remove(0)
    ..removeWhere((e) {
      if (e != e.roundToDouble()) return true;
      final times = rest.where((v) => v == e).length;
      return times < 3 || times > rest.length / 2;
    });
  return {
    ...known,
    ..._standingApart(ordered, ends, whole: true),
    for (final e in ends)
      if (_comesFromNowhere(rest, ordered, e)) e,
  };
}

/// Whether [end], the lowest or the highest value, is reached and left at once.
/// A signal that covers a lot has its codes within its own reach: -200 is not
/// far from values that go from 0 to 1000. But a real extreme is approached
/// step by step. A code has nothing around it, and comes after any value.
bool _comesFromNowhere(List<double> inTime, Float64List ordered, double end) {
  final low = end == ordered.first;
  final others = [
    for (final v in ordered)
      if (v != end) v,
  ];
  if (others.length < fewestToLearn) return false;
  final nearest = low ? others.first : others.last;
  final alone = (nearest - end).abs();
  // The widest space elsewhere, without the few largest and smallest values.
  final from = others.length ~/ 100, to = others.length - from;
  var widest = 0.0, different = 1;
  for (var i = from + 1; i < to; i++) {
    final space = others[i] - others[i - 1];
    if (space > 0) different++;
    if (space > widest) widest = space;
  }
  if (different < 20 || alone < 5 * widest) return false;
  if (alone < 0.5 * (quantile(others, 0.75) - quantile(others, 0.25))) {
    return false;
  }
  // The values just before and just after: anywhere for a code, near this end
  // for a real extreme.
  final beside = <double>[
    for (var i = 0; i < inTime.length; i++)
      if (inTime[i] != end &&
          (i > 0 && inTime[i - 1] == end ||
              i + 1 < inTime.length && inTime[i + 1] == end))
        inTime[i],
  ]..sort();
  final usual = median(beside);
  return usual > quantile(others, 0.1) && usual < quantile(others, 0.9);
}

/// Those of [candidates] that stand far from every other one of [values].
Set<double> _standingApart(
  List<double> values,
  Set<double> candidates, {
  bool whole = false,
}) {
  if (candidates.isEmpty) return const {};
  final others = [
    for (final v in values)
      if (!candidates.contains(v)) v,
  ];
  if (others.length < fewestToLearn) return const {};
  final levels = _Levels.of(others);
  final low = quantile(levels.sorted, 0.25);
  final high = quantile(levels.sorted, 0.75);
  // Among whole numbers, one step is near, even when a few values such as 32.02
  // make the resolution look finer.
  final unit =
      whole && low == low.roundToDouble() && high == high.roundToDouble()
      ? 1.0
      : 0.0;
  final reach = 10 * math.max(unit, math.max(high - low, levels.step));
  final centre = median(levels.sorted);
  // If the signal often goes half as far on that side, it can go there too.
  bool visited(double code) {
    final half = (code - centre) / 2;
    final near = others.where((v) => (v - centre) / half >= 1).length;
    return near > math.max(1, others.length / 1000);
  }

  return {
    for (final v in candidates)
      if ((v < low - reach || v > high + reach) && !visited(v)) v,
  };
}

/// The different values of a signal, and the smallest step between them.
final class _Levels {
  _Levels._(
    this.sorted,
    this.values,
    this.step,
    this.most,
    this.share,
    this.bulk,
  );

  factory _Levels.of(List<double> x) {
    final sorted = Float64List.fromList(x)..sort();
    final values = <double>[], counts = <int>[];
    for (var i = 0; i < sorted.length; i++) {
      if (i > 0 && sorted[i] == sorted[i - 1]) {
        counts.last++;
      } else {
        values.add(sorted[i]);
        counts.add(1);
      }
    }
    var best = 0;
    for (var i = 1; i < counts.length; i++) {
      if (counts[i] > counts[best]) best = i;
    }
    final share = counts[best] / x.length;

    final sizes = Float64List.fromList([for (final v in x) v.abs()])..sort();
    final bulk = sizes[(0.9 * (sizes.length - 1)).floor()];
    var step = double.infinity;
    for (var i = 1; i < values.length; i++) {
      final d = values[i] - values[i - 1];
      if (d > _stored(bulk, values[i - 1], values[i]) && d < step) step = d;
    }
    // With one or two usual values, the smallest step may be the very fault
    // that is looked for.
    final usual = <double>[];
    var held = 0;
    for (var i = 0; i < counts.length; i++) {
      if (counts[i] < 3) continue;
      usual.add(values[i]);
      held += counts[i];
    }
    // When one value holds nearly everything, the few others may all be faults,
    // even repeated ones: they say nothing of the resolution.
    bool isLonely(int i) =>
        i == best ||
        counts[i] < 0.02 * x.length &&
            (values[i] - values[best]).abs() >
                3 * math.max(_decimal(values[best]), _decimal(values[i]));
    final alone =
        share >= 0.9 &&
        values.length > 1 &&
        Iterable<int>.generate(values.length).every(isLonely);
    if (alone) {
      step = _decimal(values[best]);
    } else if (usual.length == 1 && share >= 0.5) {
      step = _decimal(usual.single);
    } else if (usual.length == 2 && held >= 0.9 * x.length) {
      step = (usual[0] - usual[1]).abs() / 2;
    }
    return _Levels._(
      sorted,
      values,
      step.isFinite ? step : _decimal(values[best]),
      values[best],
      share,
      bulk,
    );
  }

  /// Every sample in order of size, then the different values only.
  final List<double> sorted, values;

  /// The resolution of the sensor, as far as the data can tell.
  final double step;

  /// The value seen most often, and the share of samples that have it.
  final double most, share;

  /// The size that nine values in ten stay under.
  final double bulk;

  /// Whether the difference [d] between [a] and [b] is more than what the way
  /// numbers are stored can explain.
  bool tells(double d, double a, double b) => d > _stored(bulk, a, b);
}

/// The largest difference between [a] and [b] that can come from the way
/// numbers are stored. It follows the size of most values, [bulk], and of
/// these two: a lone 4294967295 among temperatures must not hide the steps of
/// all the others.
double _stored(double bulk, double a, double b) =>
    1e-9 * math.max(bulk, math.max(a.abs(), b.abs()));

/// The last decimal a value is written with: 0.1 for 20.5, 1 for 20.
double _decimal(double v) {
  var unit = 1.0;
  for (var i = 0; i < 9; i++) {
    final scaled = v / unit;
    if ((scaled - scaled.roundToDouble()).abs() <= 1e-6 * scaled.abs()) break;
    unit /= 10;
  }
  return math.max(unit, v.abs() * 1e-9);
}

/// Whether 0 is alone, far below the others: often an absence, sometimes a
/// real zero. Only a person can tell.
bool _zeroStandsApart(List<double> levels) {
  if (levels.length < 6 || levels.first != 0) return false;
  var widest = 0.0;
  for (var i = 2; i < levels.length; i++) {
    widest = math.max(widest, levels[i] - levels[i - 1]);
  }
  return levels[1] > 10 * widest;
}

/// The middles of two groups of values far apart that take turns, or null.
(double, double)? _twoGroups(Float64List x, List<double> levels) {
  if (levels.length < 6) return null;
  var cut = 1;
  for (var i = 2; i < levels.length; i++) {
    if (levels[i] - levels[i - 1] > levels[cut] - levels[cut - 1]) cut = i;
  }
  final empty = levels[cut] - levels[cut - 1];
  final spread = math.max(
    levels[cut - 1] - levels.first,
    levels.last - levels[cut],
  );
  if (cut < 3 || levels.length - cut < 3 || empty < 5 * spread) return null;
  var above = 0, turns = 0;
  for (var i = 0; i < x.length; i++) {
    final high = x[i] >= levels[cut];
    if (high) above++;
    if (i > 0 && high != x[i - 1] >= levels[cut]) turns++;
  }
  final share = above / x.length;
  if (share < 0.2 || share > 0.8 || turns < 0.2 * x.length) return null;
  return (
    levels.first / 2 + levels[cut - 1] / 2,
    levels[cut] / 2 + levels.last / 2,
  );
}

final class _Timing {
  _Timing(
    this.cadence,
    this.gap,
    this.settings, {
    this.shared = false,
    this.questions = const [],
  });

  factory _Timing.of(List<int> us) {
    final steps = <int>[];
    var same = 0, back = 0;
    int? clockChange;
    var ahead = 0;
    for (var i = 1; i < us.length; i++) {
      final d = apart(us[i - 1], us[i]);
      if (d > 0) {
        steps.add(d);
      } else if (d == 0) {
        same++;
      } else {
        back++;
        clockChange = d;
      }
    }
    if (steps.length < 5) {
      return _Timing(null, null, const [
        Setting(
          'gap',
          Decided.off,
          'the times hardly change, so silences cannot be seen',
          method: 'gap.limit',
        ),
      ]);
    }
    final ordered = [...steps]..sort();
    final usual = median(ordered);
    final spread = madToSd * mad(steps, usual);
    final shared = same > 0.1 * us.length;
    var limit = math.max(2.5 * usual, usual + 6 * spread);
    final over = steps.where((d) => d > limit).length / steps.length;
    final irregular = over > 0.05 || spread > 0.3 * usual;
    if (irregular) limit = 3 * quantile(ordered, 0.99);
    final cadence = shared ? usual * (steps.length + 1) / us.length : usual;

    Duration d(double v) => Duration(microseconds: v.round());
    const hour = 3600 * _second;
    if (usual < hour / 6) {
      ahead = steps
          .where((d) => (d - hour - usual).abs() <= 0.5 * usual)
          .length;
    }
    final early = us.where((t) => t < _year2000).length;
    final (first, last) = usualDates(us);
    final astray = [
      for (final t in us)
        if (t < first || t > last) t,
    ];
    return _Timing(
      d(cadence),
      d(limit),
      [
        Setting(
          'cadence',
          Decided.learned,
          shared
              ? 'one sample every ${span(d(cadence))}, but times are only '
                    'given every ${span(d(usual))}'
              : 'one sample every ${span(d(cadence))}',
          method: 'cadence.median',
        ),
        Setting(
          'gap',
          Decided.learned,
          irregular
              ? 'the signal is irregular by nature, so a gap starts beyond '
                    '${span(d(limit))}'
              : 'a gap starts beyond ${span(d(limit))}',
          method: 'gap.limit',
        ),
      ],
      shared: shared,
      questions: [
        if (back == 1 && (clockChange! + hour).abs() <= 3 * usual)
          const Question(
            'summer_time',
            'Time goes back by one hour, once. Was it the change from summer '
                'time? Dates in UTC avoid this.',
          )
        else if (ahead == 1 && back == 0)
          const Question(
            'summer_time',
            'Time jumps ahead by one hour, once. Was it the change to summer '
                'time, or a real silence? Dates in UTC avoid this.',
          ),
        if (astray.isNotEmpty)
          Question(
            'clock',
            '${astray.length == 1 ? '1 sample is' : '${astray.length} samples are'}'
                ' dated far from all the others, such as '
                '${DateTime.fromMicrosecondsSinceEpoch(astray.first, isUtc: true).toIso8601String().substring(0, 10)}'
                '. The durations and the results leave that out. Was the clock of '
                'the device set?',
          )
        else if (early > 0 && early < us.length)
          Question(
            'clock',
            '$early samples are dated before the year 2000, the others after. '
                'Was the clock of the device set?',
          ),
        // One step back is a clock put right. Many are another matter.
        if (back > math.max(2, us.length / 20))
          Question(
            'order',
            'Time goes back $back times. Are the samples in the order they '
                'were measured? If not, sort them by time first.',
          ),
      ],
    );
  }

  final Duration? cadence, gap;
  final bool shared;
  final List<Setting> settings;
  final List<Question> questions;
}

({int? after, double? rest, Setting setting}) _stuck(
  Float64List x,
  _Levels levels,
  List<Question> questions,
) {
  ({int? after, double? rest, Setting setting}) off(String because) => (
    after: null,
    rest: null,
    setting: Setting('stuck', Decided.off, because, method: 'stuck.geometric'),
  );
  if (levels.values.length == 1) return off('the value never changes');

  final runs = <({int from, int length})>[];
  var from = 0;
  for (var i = 1; i <= x.length; i++) {
    if (i < x.length && x[i] == x[i - 1]) continue;
    runs.add((from: from, length: i - from));
    from = i;
  }

  // Rain stays at 0 for days. A value that fills half of the signal, even
  // without its longest stay, is where the signal rests.
  final stays = [
    for (final r in runs)
      if (x[r.from] == levels.most) r.length,
  ];
  final longest = stays.reduce(math.max);
  final rests =
      stays.length >= 3 &&
      levels.share * x.length - longest >= 0.5 * (x.length - longest);
  final rest = rests ? levels.most : null;
  final judged = [
    for (final r in runs)
      if (x[r.from] != rest) r,
  ];

  // One of the longest may be the fault that is looked for.
  final lengths = [for (final r in judged) r.length]..sort();
  lengths.length -= math.min(
    lengths.length,
    math.max(1, (lengths.length / 100).ceil()),
  );
  if (lengths.length < 10) {
    return off('the value changes too rarely to tell stuck from steady');
  }
  final n = lengths.fold(0, (a, b) => a + b);
  final p = math.max(1 - lengths.length / n, 1 / (n + 2));
  final chance = (math.log(1e-6) / math.log(p)).ceil();
  var after = [5, chance, 3 * lengths.last].reduce(math.max);

  // Two kinds of long stays are not faults.
  final long = [
    for (final r in judged)
      if (r.length > after) r,
  ];
  final low = quantile(levels.sorted, 0.05);
  final high = quantile(levels.sorted, 0.95);
  // When noise is smaller than the resolution, a sensor is still whenever
  // nothing happens: a cellar at night. Its value then moves on by one step.
  // With more noise than that, only a frozen sensor stays still.
  final near = 1.5 * levels.step;
  var moves = 0, large = 0;
  for (var i = 1; i < x.length; i++) {
    final move = (x[i] - x[i - 1]).abs();
    if (move > 0) moves++;
    if (move > near) large++;
  }
  final coarse = large <= 0.1 * moves;
  final times = <double, int>{};
  for (final r in long) {
    times[x[r.from]] = (times[x[r.from]] ?? 0) + 1;
  }
  var calm = 0;
  var comesBack = false;
  for (final r in long) {
    final end = r.from + r.length;
    final value = x[r.from];
    // A sensor freezes anywhere. Twice at the very same value, among the usual
    // ones, is rather a level the signal goes back to.
    final twice = times[value]! > 1;
    if (twice && value >= low && value <= high) {
      comesBack = true;
      calm = math.max(calm, r.length);
    } else if (coarse && end < x.length) {
      final before = r.from == 0 ? value : x[r.from - 1];
      if ((x[end] - value).abs() <= near && (before - value).abs() <= near) {
        calm = math.max(calm, r.length);
      }
    }
  }
  if (comesBack) {
    questions.add(
      Question(
        'steady',
        'The value has stayed exactly the same for up to $calm samples, several '
            'times. It is taken for a steady signal. If it is never that '
            'steady, the sensor freezes: set a shorter limit for stuck values.',
      ),
    );
  }
  if (calm > 0) after = 3 * calm;

  final last = lengths.last;
  return (
    after: after,
    rest: rest,
    setting: Setting(
      'stuck',
      Decided.learned,
      [
        if (rest != null)
          'the signal rests at ${exact(rest)}, which can last; for other '
              'values, ',
        if (calm > 0)
          'the same value has lasted $calm samples '
              '${comesBack ? 'more than once' : 'and moved on by one step'}, '
              'as a steady signal does, '
        else
          'the same value usually lasts $last '
              '${last == 1 ? 'sample' : 'samples'} at most, ',
        'so more than $after is a stuck value',
      ].join(),
      method: 'stuck.geometric',
    ),
  );
}

/// The step the signal usually takes from one sample to the next. The smallest
/// difference between two values is not enough: a few values written with one
/// more decimal make it ten times too small. The median change can be the fault
/// itself, so it stops at 10 times the usual space between two values, and it is
/// not used for a signal at rest.
///
/// Past those 10 times, the signal does not step, it slopes. Once the [slopes]
/// are taken out, only the rest of each change counts.
///
/// With [free], it does not stop there: see [_spike].
double _usualStep(
  Float64List x,
  _Levels levels, {
  Float64List? slopes,
  bool free = false,
}) {
  if (levels.share >= 0.5) return levels.step;
  final values = levels.values;
  double? usual(double Function(int i) change) {
    final some = Float64List(x.length);
    var n = 0;
    for (var i = 1; i < x.length; i++) {
      final c = change(i);
      if (levels.tells(c, x[i - 1], x[i])) some[n++] = c;
    }
    return n == 0 ? null : quantileOf(Float64List.sublistView(some, 0, n), 0.5);
  }

  final spaces = <double>[
    for (var i = 1; i < values.length; i++)
      if (levels.tells(values[i] - values[i - 1], values[i - 1], values[i]))
        values[i] - values[i - 1],
  ]..sort();
  final change = usual((i) => (x[i] - x[i - 1]).abs());
  if (change == null || spaces.isEmpty) return levels.step;
  final space = math.max(levels.step, median(spaces));
  if (free || change <= 10 * space) return math.max(levels.step, change);
  if (slopes == null) return 10 * space;
  final rest = usual((i) => (x[i] - x[i - 1] - slopes[i - 1]).abs()) ?? space;
  return rest.clamp(space, 10 * space);
}

({SpikeRule? rule, Setting setting, Question? question}) _spike(
  List<int> us,
  Float64List x,
  _Levels levels,
  int? gap, {
  required int longest,
}) {
  ({SpikeRule? rule, Setting setting, Question? question}) off(
    String because, [
    Question? question,
  ]) => (
    rule: null,
    setting: Setting('spike', Decided.off, because, method: 'spike.hampel'),
    question: question,
  );
  if (levels.values.length == 1) return off('the value never changes');

  const reach = 3;
  final n = x.length;
  // Each value against its neighbours as they are, then against the line they
  // draw: on a slope the neighbours spread out, and a jump hides among them.
  final flat = _Distances(n), sloped = _Distances(n);
  final slopes = Float64List(n);
  final window = SmallWindow(2 * reach + 1);
  bool joined(int i) => gap == null || apart(us[i - 1], us[i]).abs() <= gap;
  for (var i = 0; i < n; i++) {
    var from = i, to = i;
    while (from > 0 && i - from < reach && joined(from)) {
      from--;
    }
    while (to + 1 < n && to - i < reach && joined(to + 1)) {
      to++;
    }
    if (to - from + 1 < 4) continue;
    window.clear();
    for (var k = from; k <= to; k++) {
      window.add(x[k]);
    }
    flat.set(i, x[i], window);
    if (i - from < reach || to - i < reach) {
      sloped.set(i, x[i], window);
      continue;
    }
    final slope = slopeAt(x, i);
    slopes[i] = slope;
    window.clear();
    for (var k = from; k <= to; k++) {
      window.add(x[k] - slope * (k - i));
    }
    sloped.set(i, x[i], window);
  }
  // The slope is taken out when that lets a jump show that is smaller by a
  // quarter at least.
  final a = flat.judge(levels, _usualStep(x, levels));
  final b = sloped.judge(levels, _usualStep(x, levels, slopes: slopes));
  var slope = b.visible < 0.75 * a.visible;
  var j = slope ? b : a;
  // A flow that goes from 32 to 33 and back, with a few values such as 32.02,
  // has close values and large steps. When more than one sample in 20 would be
  // marked, and half of them hold a value the signal takes often, these steps
  // are the signal. Marked values that never come back can be the faults of a
  // bad sensor: a probe at the end of its scale that drops now and then.
  if (!j.peaks && !j.rests && 2 * j.common >= j.marked && j.marked > 0.05 * n) {
    // A floor wider than what the other values cover would come from the faults
    // themselves, as with a loose wire that reads 0 one time in ten.
    final covered = (slope ? sloped : flat).covered(x, j.limit);
    final free = flat.judge(levels, _usualStep(x, levels, free: true));
    if (free.marked < j.marked / 2 && free.floor <= covered * slack) {
      j = free;
      slope = false;
    }
  }
  // The wide limit tells whether peaks are the signal. Kept as it is, it lets
  // plain faults through as soon as the noise comes and goes.
  final usual = j.usual, limit = math.min(j.limit, _highest), floor = j.floor;

  final smallest = limit * floor;
  if (!smallest.isFinite) {
    return off('the values are too large to be compared');
  }
  // An anomaly is rare. When jumps come back all the time, the question is
  // whether they are the signal itself.
  if (j.peaks) {
    return off(
      '${percent(j.flagged / n)} of samples belong to sharp peaks several '
      'samples wide: they are taken for the signal, not for faults',
      Question(
        'peaks',
        '${percent(j.flagged / n)} of the values belong to sharp peaks two '
            'samples wide or more. They are taken for the signal, and spikes '
            'are not looked for. If they are faults, set the spike check by '
            'hand.',
      ),
    );
  }
  if (j.rests) {
    return off(
      'the signal rests at ${number(levels.most)} most of the time: a jump is '
      'its normal way to speak',
      // Rain, a flow or a count rest at 0. A probe that rests at 57 and keeps
      // falling may well be broken.
      levels.most == 0
          ? null
          : Question(
              'rests',
              'The signal rests at ${number(levels.most)}, and '
                  '${percent(j.flagged / n)} of the values jump away from it. '
                  'They are taken for the signal, and spikes are not looked '
                  'for. If they are faults, declare what is physically '
                  'possible.',
            ),
    );
  }
  final near = slope ? 'the line their neighbours draw' : 'their neighbours';
  final range = quantile(levels.sorted, 0.99) - quantile(levels.sorted, 0.01);
  final many = j.marked > 0.05 * n;
  return (
    rule: SpikeRule(
      limit: limit,
      floor: floor,
      before: reach,
      after: reach,
      slope: slope,
      longest: longest,
      sure: !many,
    ),
    question: many
        ? Question(
            'many_spikes',
            '${percent(j.marked / n)} of the values are marked as spikes, too '
                'many for accidents. Is the sensor faulty, or does it keep '
                'jumping between two levels? If they are faults, leave out all '
                'that is marked. If it is its normal way, take "spike" out of '
                'the rules.',
          )
        : null,
    setting: Setting(
      'spike',
      Decided.learned,
      [
        if (usual < 0.01)
          'samples hardly leave $near, so the limit is '
              '${number(limit)} deviations'
        else if (usual > limit)
          'more than 1% of samples stand far from $near, so the '
              'limit is the highest one, ${number(limit)} deviations'
        else
          '99% of samples stay within ${number(usual)} deviations of '
              '$near, so the limit is ${number(limit)}',
        ', and never less than ${number(smallest)} in the unit of the signal',
        if (range > 0 && smallest > range)
          ', which is more than its usual range: smaller jumps stay unseen',
      ].join(),
      method: 'spike.hampel',
    ),
  );
}

/// How many times [value] comes in [sorted].
int _timesIn(List<double> sorted, double value) {
  int first(bool Function(double v) stop) {
    var lo = 0, hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (stop(sorted[mid])) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  return first((v) => v > value) - first((v) => v >= value);
}

/// How far each value stands from the middle of its neighbours, and how much
/// they spread.
final class _Distances {
  _Distances(int n)
    : away = Float64List(n),
      own = Float64List(n),
      at = Float64List(n);

  final Float64List away, own, at;
  var _scores = Float64List(0);

  /// What the values that stay within [limit] cover, once judged.
  double covered(Float64List x, double limit) {
    final kept = <double>[
      for (var i = 0; i < x.length; i++)
        if (_scores[i] <= math.min(limit, _highest) * slack) x[i],
    ]..sort();
    return kept.length < 2 ? 0 : quantile(kept, 0.99) - quantile(kept, 0.01);
  }

  void set(int i, double value, SmallWindow window) {
    window.compute();
    at[i] = value;
    away[i] = (value - window.middle).abs();
    own[i] = madToSd * window.deviation;
  }

  /// The limit these distances lead to, and the smallest jump it lets show.
  ({
    double floor,
    double usual,
    double limit,
    int flagged,
    int marked,
    int common,
    bool peaks,
    bool rests,
    double visible,
  })
  judge(_Levels levels, double step) {
    final n = away.length;
    final floor = math.max(
      step,
      madToSd * quantileOf(Float64List.fromList(away), 0.5),
    );
    final scores = _scores = Float64List(n);
    final sd = Float64List(n);
    for (var i = 0; i < n; i++) {
      sd[i] = math.max(own[i], floor);
      scores[i] = away[i] / sd[i];
    }
    // The largest may be the fault itself.
    final usual = quantileOf(Float64List.fromList(scores), 0.99, spared: 1);
    final limit = (1.5 * usual).clamp(3.0, 10.0);

    // Among the marked samples, those whose value the signal takes at least
    // once in 100 samples.
    final bar = math.min(limit, _highest) * slack,
        often100 = math.max(3, n ~/ 100);
    var flagged = 0, alone = 0, marked = 0, common = 0;
    for (var i = 0; i < n; i++) {
      if (scores[i] > bar && _timesIn(levels.sorted, at[i]) >= often100) {
        common++;
      }
      if (scores[i] > _highest * slack) marked++;
      if (scores[i] <= limit * slack) continue;
      flagged++;
      final before = i > 0 && scores[i - 1] > limit * slack;
      final after = i + 1 < n && scores[i + 1] > limit * slack;
      if (!before && !after) alone++;
    }
    final often = flagged > math.max(4, 0.01 * n);
    final peaks = often && alone < flagged / 2;
    final rests = often && !peaks && levels.share >= 0.5;
    final none = peaks || rests || !(limit * floor).isFinite;
    return (
      floor: floor,
      usual: usual,
      limit: limit,
      flagged: flagged,
      marked: limit > _highest ? marked : flagged,
      common: common,
      peaks: peaks,
      rests: rests,
      visible: none ? double.infinity : limit * quantileOf(sd, 0.5),
    );
  }
}
