import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vouched/vouched.dart';

import 'series.dart';

/// What is counted for one filter on one series. Everything is a number of
/// something, so that series add up, and can be drawn again at random.
enum Tally {
  all,
  out,
  faultValues,
  faultValuesOut,
  alone,
  aloneOut,
  runs,
  runsOut,
  healthy,
  healthyOut,
  badDays,
  badWrong,
  badLost,
  goodDays,
  goodChanged,
  goodLost,
  longValues,
  longOut,
}

/// What is counted once for each series, on what only vouched does.
enum Extra {
  stuck,
  stuckDoubted,
  code,
  codeDoubted,
  spike,
  spikeDoubted,
  all,
  doubted,
  above,
  aboveSeen,
  below,
  belowSeen,
  days,
  reviewed,
  reviewedHelped,
  excursions,
  excursionsDoubted,
  longCovered,
  anyStay,
  anyStayDoubted,
  addedHalf,
  addedHalfSeen,
  added,
  addedSeen,
  addedTwice,
  addedTwiceSeen,
}

typedef Counts = Int64List;

/// The counts of every filter, then those of [Extra].
typedef Scored = (Map<String, Counts>, Counts);

/// For each filter, which values are kept.
final filters = <String, List<bool> Function(Series)>{
  'no check': (s) => List.filled(s.x.length, true),
  '3 standard deviations': (s) {
    final n = s.x.length;
    final mean = s.x.fold(0.0, (a, v) => a + v) / n;
    final sd = math.sqrt(
      s.x.fold(0.0, (a, v) => a + (v - mean) * (v - mean)) / n,
    );
    return [for (final v in s.x) (v - mean).abs() <= 3 * sd];
  },
  'Hampel, usual settings': (s) => _hampel(s.x, 3, 0),
  // The same filter, helped by the usual step of the whole series, under which
  // nothing is a jump.
  'Hampel, floor, limit 4': (s) => _hampel(
    s.x,
    4,
    medianOf([
      for (var i = 1; i < s.x.length; i++)
        if (s.x[i] != s.x[i - 1]) (s.x[i] - s.x[i - 1]).abs(),
    ]),
  ),
  'vouched, live, all marks': (s) =>
      _live(s, (q) => q.index <= Quality.unchecked.index),
  'vouched, live': (s) => _live(s, (q) => q != Quality.refused),
};

/// What a gate that learns on its way keeps, as the values come in.
List<bool> _live(Series s, bool Function(Quality) keeps) {
  final gate = Gate();
  final kept = <bool>[];
  void hear(List<Reading> ready) {
    for (final r in ready) {
      kept.add(keeps(r.quality));
    }
  }

  for (var i = 0; i < s.all.length; i++) {
    final time = DateTime.fromMicrosecondsSinceEpoch(
      s.allTimes[i],
      isUtc: true,
    );
    hear(gate.add(time, s.all[i]));
  }
  hear(gate.close());
  return [for (final i in s.place) kept[i]];
}

List<bool> _hampel(Float64List v, double limit, double floor) {
  final n = v.length;
  final near = Middle(), spread = Middle();
  return [
    for (var i = 0; i < n; i++)
      () {
        near.clear();
        spread.clear();
        for (var k = i - 3; k <= i + 3; k++) {
          near.add(v[folded(k, n)]);
        }
        final m = near.value;
        for (var k = i - 3; k <= i + 3; k++) {
          spread.add((v[folded(k, n)] - m).abs());
        }
        return (v[i] - m).abs() <=
            limit * math.max(1.4826 * spread.value, floor);
      }(),
  ];
}

Scored score(Series s) {
  final truth = s.truth();
  // It hears the missing values too, as it would in real life.
  final audit = Audit.columns(s.allTimes, s.all);
  // What it marks, then what it leaves out of the results by itself.
  final kept = [
    for (final i in s.place) audit[i].quality.index <= Quality.unchecked.index,
  ];
  final used = [for (final i in s.place) audit[i].quality != Quality.refused];
  final days = _Days(s, truth);
  final results = {
    for (final MapEntry(key: name, value: filter) in filters.entries)
      name: _count(s, truth, days, filter(s)),
    'vouched, all marks': _count(s, truth, days, kept),
    'vouched': _count(s, truth, days, used),
  };

  // The days it asks to look at, once a person has decided as these did.
  final listed = {
    for (final r in audit.toReview(window: const Duration(days: 1)))
      for (
        var d = r.from.microsecondsSinceEpoch ~/ 86400000000;
        d < r.to.microsecondsSinceEpoch ~/ 86400000000;
        d++
      )
        d,
  };
  List<bool> read(List<bool> kept, Set<int> listed) => [
    for (var k = 0; k < kept.length; k++)
      listed.contains(s.day(k)) ? !truth.fault[k] : kept[k],
  ];
  results['vouched, list read'] = _count(s, truth, days, read(kept, listed));
  // A person who only judges the values marked, and adds none.
  results['vouched, marks of the list read'] = _count(s, truth, days, [
    for (var k = 0; k < kept.length; k++)
      kept[k] || listed.contains(s.day(k)) && !truth.fault[k],
  ]);
  // As many days, chosen by one line of code.
  final all = filters['no check']!(s);
  results['largest steps, list read'] = _count(
    s,
    truth,
    days,
    read(all, days.first(listed.length, (d) => d.step)),
  );
  results['farthest ends, list read'] = _count(
    s,
    truth,
    days,
    read(all, days.first(listed.length, (d) => d.ends)),
  );
  // The same list can be drawn from another filter.
  final helped = filters['Hampel, floor, limit 4']!(s);
  final others = days.touched(helped);
  results['Hampel, floor, limit 4, list read'] = _count(
    s,
    truth,
    days,
    read(helped, others),
  );
  final extra = _extra(s, truth, audit, listed.length);
  extra[Extra.reviewedHelped.index] = others.length;
  _addJumps(s, truth, audit, kept, extra);
  return (results, extra);
}

/// How many jumps are added to each series.
const _places = 300;

/// Adds a jump to one healthy value, among eight good neighbours on each side,
/// and asks a gate that holds the rules of the series. The size is the one the
/// audit announces, then half of it, then twice.
void _addJumps(Series s, Truth t, Audit audit, List<bool> kept, Counts counts) {
  final jump = audit.sight.spike;
  final n = s.x.length;
  if (jump == null || n <= 100) return;
  final gap = audit.rules.gap?.inMicroseconds ?? 1 << 52;
  bool quiet(int k) {
    for (var j = k - 8; j <= k + 8; j++) {
      if (!kept[j]) return false;
      if (j == k + 8) break;
      final a = s.place[j], b = s.place[j + 1];
      if (b != a + 1 || s.allTimes[b] - s.allTimes[a] > gap) return false;
    }
    return true;
  }

  final chance = math.Random(n);
  var done = 0;
  for (var k = 0; k < 20 * _places && done < _places; k++) {
    final at = 20 + chance.nextInt(n - 40);
    if (!t.healthy[at] || !quiet(at)) continue;
    done++;
    final sign = chance.nextBool() ? 1 : -1;
    for (final (size, all, seen) in const [
      (0.5, Extra.addedHalf, Extra.addedHalfSeen),
      (1.0, Extra.added, Extra.addedSeen),
      (2.0, Extra.addedTwice, Extra.addedTwiceSeen),
    ]) {
      final place = s.place[at], from = math.max(0, place - 40);
      final gate = Gate.withRules(audit.rules);
      final read = [
        for (var i = from; i <= place + 8; i++)
          ...gate.add(
            DateTime.fromMicrosecondsSinceEpoch(s.allTimes[i], isUtc: true),
            i == place ? s.all[i] + sign * size * jump : s.all[i],
          ),
        ...gate.close(),
      ];
      counts[all.index]++;
      if (!read[place - from].isGood) counts[seen.index]++;
    }
  }
}

Counts _extra(Series s, Truth t, Audit audit, int reviewed) {
  final c = Counts(Extra.values.length);
  void add(Extra e, [int n = 1]) => c[e.index] += n;
  for (final i in s.place) {
    final doubted = s.isDoubted(i);
    add(Extra.all);
    if (doubted) add(Extra.doubted);
    final reasons = audit[i].reasons;
    for (final (reason, all, right) in const [
      (Reason.stuck, Extra.stuck, Extra.stuckDoubted),
      (Reason.placeholder, Extra.code, Extra.codeDoubted),
      (Reason.maybePlaceholder, Extra.code, Extra.codeDoubted),
      (Reason.spike, Extra.spike, Extra.spikeDoubted),
    ]) {
      if (!reasons.contains(reason)) continue;
      add(all);
      if (doubted) add(right);
    }
  }
  final jump = audit.sight.spike;
  if (jump != null) {
    for (final (from, to) in runsOf(t.fault, s.place)) {
      if (to - from > 1) continue;
      final size = t.far[from] * t.noise;
      final seen = !audit[s.place[from]].isGood;
      if (size >= jump) {
        add(Extra.above);
        if (seen) add(Extra.aboveSeen);
      } else if (size < jump / 2) {
        add(Extra.below);
        if (seen) add(Extra.belowSeen);
      }
    }
  }
  add(Extra.days, {for (var k = 0; k < s.x.length; k++) s.day(k)}.length);
  add(Extra.reviewed, reviewed);
  final chance = math.Random(s.x.length);
  var k = 0;
  for (final e in audit.excursions) {
    final from = e.from.microsecondsSinceEpoch;
    final to = e.to.microsecondsSinceEpoch;
    while (k < s.place.length && s.allTimes[s.place[k]] < from) {
      k++;
    }
    var all = 0, doubted = 0;
    while (k < s.place.length && s.allTimes[s.place[k]] < to) {
      all++;
      if (s.isDoubted(s.place[k])) doubted++;
      if (t.long[k]) add(Extra.longCovered);
      k++;
    }
    add(Extra.excursions);
    if (2 * doubted > all) add(Extra.excursionsDoubted);
    // Stays of the same length, placed at random.
    for (var draw = 0; draw < 40; draw++) {
      final from = chance.nextInt(s.x.length - all + 1);
      var doubted = 0;
      for (var j = from; j < from + all; j++) {
        if (s.isDoubted(s.place[j])) doubted++;
      }
      add(Extra.anyStay);
      if (2 * doubted > all) add(Extra.anyStayDoubted);
    }
  }
  return c;
}

Counts _count(Series s, Truth t, _Days days, List<bool> kept) {
  final c = Counts(Tally.values.length);
  void add(Tally e) => c[e.index]++;
  for (var k = 0; k < kept.length; k++) {
    add(Tally.all);
    if (!kept[k]) add(Tally.out);
    if (t.fault[k]) {
      add(Tally.faultValues);
      if (!kept[k]) add(Tally.faultValuesOut);
    }
    if (t.healthy[k]) {
      add(Tally.healthy);
      if (!kept[k]) add(Tally.healthyOut);
    }
    if (t.long[k]) {
      add(Tally.longValues);
      if (!kept[k]) add(Tally.longOut);
    }
  }
  for (final (from, to) in runsOf(t.fault, s.place)) {
    final whole = !kept.sublist(from, to).contains(true);
    add(to - from == 1 ? Tally.alone : Tally.runs);
    if (whole) add(to - from == 1 ? Tally.aloneOut : Tally.runsOut);
  }
  days.count(kept, add);
  return c;
}

/// The highest, the lowest and the mean of each day, against those of the same
/// day without its faults. Long removals and drifts stay in on both sides. A
/// result is wrong when it is off by more than a tenth of what the signal
/// usually covers in a day, and lost when half of the values are gone.
final class _Days {
  _Days(this.s, this.t) {
    final first = s.day(0), n = s.day(s.x.length - 1) - first + 1;
    right = List.generate(n, (_) => _Day());
    all = Int32List(n);
    good = Int32List(n);
    hit = List.filled(n, false);
    of = Int32List(s.x.length);
    for (var k = 0; k < s.x.length; k++) {
      final d = of[k] = s.day(k) - first;
      all[d]++;
      if (t.healthy[k]) good[d]++;
      if (t.fault[k]) hit[d] = true;
      if (!t.fault[k]) right[d].add(s.x[k]);
    }
    usual = medianOf([
      for (final d in right)
        if (d.count > 0) d.count.toDouble(),
    ]);
    range = medianOf([
      for (final d in right)
        if (full(d)) d.high - d.low,
    ]);
  }

  final Series s;
  final Truth t;
  late final List<_Day> right;
  late final Int32List all, good, of;
  late final List<bool> hit;
  late final double usual, range;

  bool full(_Day d) => d.count > 0 && d.count >= usual / 2;

  /// The days whose results move by more than a tenth of the usual range, once
  /// the values that are not [kept] are gone.
  Set<int> touched(List<bool> kept) {
    final n = right.length;
    final before = List.generate(n, (_) => _Day());
    final after = List.generate(n, (_) => _Day());
    for (var k = 0; k < kept.length; k++) {
      before[of[k]].add(s.x[k]);
      if (kept[k]) after[of[k]].add(s.x[k]);
    }
    final range = medianOf([
      for (final d in after)
        if (d.count > 0) d.high - d.low,
    ]);
    return {
      for (var d = 0; d < n; d++)
        if (after[d].count < before[d].count)
          if (after[d].count == 0 || after[d].distance(before[d]) > range / 10)
            d + s.day(0),
    };
  }

  /// The first [n] days once sorted by [of], the highest first.
  Set<int> first(int n, double Function(_Whole day) of) {
    final whole = List.generate(right.length, (_) => _Whole());
    for (var k = 0; k < s.x.length; k++) {
      whole[this.of[k]].values.add(s.x[k]);
    }
    final marks = [for (final d in whole) d.values.isEmpty ? -1.0 : of(d)];
    final order = [for (var d = 0; d < marks.length; d++) d]
      ..sort((a, b) {
        final by = marks[b].compareTo(marks[a]);
        return by != 0 ? by : a - b;
      });
    return {for (final d in order.take(n)) d + s.day(0)};
  }

  void count(List<bool> kept, void Function(Tally) add) {
    if (!(range > 0)) return;
    final got = List.generate(right.length, (_) => _Day());
    for (var k = 0; k < kept.length; k++) {
      if (kept[k]) got[of[k]].add(s.x[k]);
    }
    for (final (d, truth) in right.indexed) {
      if (!full(truth)) continue;
      final lost = got[d].count < truth.count / 2;
      final off = !lost && got[d].distance(truth) > range / 10;
      if (hit[d]) {
        add(Tally.badDays);
        if (off) add(Tally.badWrong);
        if (lost) add(Tally.badLost);
      } else if (good[d] >= 0.8 * all[d]) {
        add(Tally.goodDays);
        if (off) add(Tally.goodChanged);
        if (lost) add(Tally.goodLost);
      }
    }
  }
}

/// Every value of a day, as the sensor gave them.
final class _Whole {
  final values = <double>[];

  /// The largest change from one value to the next.
  double get step {
    var most = 0.0;
    for (var i = 1; i < values.length; i++) {
      most = math.max(most, (values[i] - values[i - 1]).abs());
    }
    return most;
  }

  /// How far the highest and the lowest value stand from the fourth ones.
  double get ends {
    final v = [...values]..sort();
    final n = v.length;
    if (n < 4) return v.last - v.first;
    return math.max(v[n - 1] - v[n - 4], v[3] - v[0]);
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
