import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

final _start = DateTime.utc(2026, 3, 1);
DateTime _at(int i) => _start.add(Duration(minutes: i));

/// A calm signal with some noise, and [wrong] values put in their place.
List<Sample> _calm(Map<int, double> wrong) {
  final chance = math.Random(5);
  return [
    for (var i = 0; i < 600; i++)
      (
        _at(i),
        wrong[i] ?? 20 + math.sin(i / 50) + (chance.nextDouble() - 0.5) / 5,
      ),
  ];
}

/// Pure noise, with [long] wrong values in a row every 100 samples, [size] times
/// the noise away. With [near], two more stand just before, one value apart.
List<Sample> _noisy(double size, {int long = 2, bool near = false}) {
  final chance = math.Random(7);
  double noise() =>
      math.sqrt(-2 * math.log(1 - chance.nextDouble())) *
      math.cos(2 * math.pi * chance.nextDouble());
  bool isWrong(int k) =>
      k >= 50 && k < 50 + long || near && (k == 47 || k == 48);
  return [
    for (var i = 0; i < 20000; i++)
      (_at(i), noise() + (isWrong(i % 100) ? size : 0)),
  ];
}

Set<int> _spikes(Iterable<Reading> readings) => {
  for (final r in readings)
    if (r.reasons.contains(Reason.spike)) r.time.difference(_start).inMinutes,
};

List<Reading> _live(Rules rules, List<Sample> samples) {
  final gate = Gate.withRules(rules);
  return [for (final (t, v) in samples) ...gate.add(t, v), ...gate.close()];
}

void main() {
  for (final n in [1, 2, 3]) {
    test('$n wrong values in a row are all found, and nothing else', () {
      final wrong = {for (var k = 0; k < n; k++) 300 + k: 31.0 + k / 10};
      final samples = _calm(wrong);
      final audit = Audit.of(samples);
      expect(_spikes(audit.readings), wrong.keys.toSet());
      expect(_spikes(_live(audit.rules, samples)), wrong.keys.toSet());
    });
  }

  test('a new level is not a run: the signal does not come back', () {
    final samples = _calm({
      for (var i = 300; i < 600; i++) i: 31.0 + i % 3 / 10,
    });
    expect(_spikes(Audit.of(samples).readings), isEmpty);
  });

  test('a good value between two spikes stays good', () {
    final audit = Audit.of(_calm({300: 35, 302: 35}));
    expect(_spikes(audit.readings), {300, 302});
  });

  group('in a noisy signal', () {
    final learned = Audit.of(_noisy(0)).rules;
    final SpikeRule(:limit, :floor) = learned.spike!;

    /// The share of runs marked from end to end.
    double whole(List<Sample> samples, int longest, {int long = 2}) {
      final found = _spikes(
        Audit.of(
          samples,
          rules: learned.copyWith(
            spike: SpikeRule(limit: limit, floor: floor, longest: longest),
          ),
        ).readings,
      );
      final runs = [for (var i = 50; i < samples.length; i += 100) i];
      bool isWhole(int i) =>
          found.containsAll([for (var k = 0; k < long; k++) i + k]);
      return runs.where(isWhole).length / runs.length;
    }

    test('two faults in a row hide less when they are judged together', () {
      final samples = _noisy(8);
      expect(whole(samples, 1), closeTo(0.42, 0.05));
      expect(whole(samples, 3), greaterThan(whole(samples, 1) + 0.08));
    });

    test('a run has to stand much further than a value alone', () {
      // Nearer, it may be a real peak. Further, it is a fault.
      final near = _noisy(12, long: 3), far = _noisy(20, long: 3);
      expect(whole(near, 3, long: 3), inInclusiveRange(0.3, 0.5));
      expect(whole(far, 3, long: 3), greaterThan(0.85));
    });

    test('two groups of faults close together do not hide each other', () {
      final samples = _noisy(16, long: 3, near: true);
      expect(whole(samples, 1, long: 3), 0);
      expect(whole(samples, 3, long: 3), greaterThan(0.4));
    });
  });

  test('faults of the same size, again and again, may be events', () {
    expect(Audit.of(_noisy(10)).rules.spike!.longest, 1);
    expect(Audit.of(_noisy(0)).rules.spike!.longest, 3);
  });

  test('short peaks are the way rain speaks, so no run is looked for', () {
    final audit = Audit.of(rain(6000, 2).samples);
    expect(audit.rules.restsAt, 0);
    expect(audit.rules.spike?.longest ?? 1, 1);
  });

  test('a sensor that jumps between two levels gets a question', () {
    final chance = math.Random(3);
    var level = 2.0;
    final audit = Audit.of([
      for (var i = 0; i < 3000; i++)
        (
          _at(i),
          (level += (chance.nextInt(3) - 1) / 1000) +
              (chance.nextInt(8) == 0 ? 0.5 : 0),
        ),
    ]);
    expect(audit.rules.questions.map((q) => q.about), contains('many_spikes'));
  });

  test('an event that keeps coming back is not a fault', () {
    // A pump at 2.5 kW, which starts at 7.5 for three minutes every four hours.
    final chance = math.Random(4);
    final audit = Audit.of([
      for (var i = 0; i < 1440; i++)
        (
          _at(i),
          (i % 240 >= 100 && i % 240 < 103 ? 7.5 : 2.5) +
              chance.nextDouble() / 10,
        ),
    ]);
    expect(audit.rules.spike!.longest, 1);
    expect(audit.rules.questions.map((q) => q.about), contains('short_events'));
    expect(audit.summary().max.value, greaterThan(7));
    // Read back, the rules say the same.
    expect(Rules.fromJson(audit.rules.toJson()).spike!.longest, 1);
  });
}
