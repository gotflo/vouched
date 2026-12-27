import 'dart:math';

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

List<Sample> _calm(Map<int, double> said, {int length = 2000}) {
  final chance = Random(11);
  return [
    for (var i = 0; i < length; i++)
      (
        DateTime.utc(2026).add(Duration(minutes: i)),
        said[i] ?? 20 + sin(i / 90) + chance.nextInt(5) / 10,
      ),
  ];
}

void main() {
  test('what is surely wrong leaves the results, a doubt stays in them', () {
    final audit = Audit.of(_calm({700: 90, 1300: 23.5}));
    expect(audit.counts, {Reason.spike: 2});
    expect(audit[700].quality, Quality.refused);
    expect((audit[700].value, audit[700].raw), (null, 90));
    expect(audit[1300].quality, Quality.suspect);
    expect(audit[1300].value, 23.5);
    expect(audit.summary().max.value, 23.5);
  });

  test('one setting decides what leaves the results', () {
    final samples = _calm({700: 90, 1300: 23.5});
    double top(LeaveOut what) =>
        Audit.of(samples, leaveOut: what).summary().max.value!;
    expect(top(LeaveOut.nothing), 90);
    expect(top(LeaveOut.sure), 23.5);
    expect(top(LeaveOut.marked), lessThan(22));
  });

  test('whatever leaves the results, the marks are the same', () {
    final samples = _calm({700: 90, 1300: 23.5, 1500: 999});
    final counts = [
      for (final what in LeaveOut.values)
        Audit.of(samples, leaveOut: what).counts,
    ];
    expect(counts[1], counts[0]);
    expect(counts[2], counts[0]);
  });

  test('a level that changes is not taken for a sure fault', () {
    // Up for good at 1000: the first values are far from one side only.
    final audit = Audit.of([
      for (final (i, (t, v)) in _calm({}).indexed)
        (t, v! + (i < 1000 ? 0 : 60)),
    ]);
    expect(audit.count(Quality.refused), 0);
  });

  test('a flood that goes down little by little is not left out', () {
    // The conductivity of a river: up at once, then back in one hour.
    final flood = _calm({700: 120, 701: 75, 702: 42, 703: 28});
    final audit = Audit.of(flood);
    expect(audit[700].reasons, [Reason.spike]);
    expect(audit[700].quality, Quality.suspect);
    expect(audit.summary().max.value, 120);
    // The same height, back at once: the sensor.
    expect(Audit.of(_calm({700: 120}))[700].quality, Quality.refused);
    // Out of the water for two readings.
    final dry = Audit.of(_calm({700: 0.09, 701: 0.09}));
    expect(dry[700].quality, Quality.refused);
    expect(dry[701].quality, Quality.refused);
  });

  test('events that come back are kept, and asked about', () {
    // A heart rate every 5 minutes for a week, with four short efforts a day.
    final chance = Random(5);
    final efforts = {
      for (var day = 0; day < 7; day++)
        for (var k = 0; k < 4; k++)
          day * 288 + 100 + k * 40 + chance.nextInt(20),
    };
    final audit = Audit.of([
      for (var i = 0; i < 7 * 288; i++)
        (
          DateTime.utc(2026).add(Duration(minutes: 5 * i)),
          62 + chance.nextInt(5) / 5 + (efforts.contains(i) ? 45 : 0),
        ),
    ]);
    expect(audit.count(Quality.refused), 0);
    expect(audit.rules.questions.map((q) => q.about), ['events']);
    expect(audit.rules.questions.single.text, startsWith('28 times'));
    expect(audit.summary().max.value, greaterThan(105));
  });

  test('a stuck value is marked, and stays in the results', () {
    // The index of a water meter while everyone is away for two weeks.
    final chance = Random(8);
    var index = 1000.0;
    final audit = Audit.of([
      for (var i = 0; i < 6000; i++)
        (
          DateTime.utc(2026).add(Duration(minutes: 10 * i)),
          index += i > 3000 && i < 5016 ? 0 : chance.nextInt(3).toDouble(),
        ),
    ]);
    expect(audit.count(Quality.refused), 0);
    expect(audit[4000].quality, Quality.suspect);
    expect(audit[4000].value, isNotNull);
  });

  test('the unit of a signal at rest changes nothing', () {
    final chance = Random(3);
    final on = {for (var k = 0; k < 40; k++) 50 + k * 70 + chance.nextInt(30)};
    int out(double unit) => Audit.of([
      for (var i = 0; i < 3000; i++)
        (
          DateTime.utc(2026).add(Duration(minutes: i)),
          on.contains(i) ? (6 + chance.nextInt(3)) * unit : 0,
        ),
    ]).count(Quality.refused);
    expect(out(1), 0);
    expect(out(230), 0);
  });

  test('a silence hides neither a new level nor a fault', () {
    List<Sample> around(Map<int, double> said, double Function(int) level) => [
      for (final (i, (t, v)) in _calm(said).indexed)
        if (i < 1000 || i >= 1200) (t, said.containsKey(i) ? v : v! + level(i)),
    ];
    // One reading in the middle of a silence, already at the new level.
    final moved = [
      ...around({}, (i) => i < 1000 ? 0 : 300),
      (DateTime.utc(2026).add(const Duration(minutes: 1100)), 320.0),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    expect(Audit.of(moved).count(Quality.refused), 0);
    // The first reading after the silence, wrong.
    final woken = Audit.of(around({1200: 85}, (_) => 0));
    expect(woken[1000].raw, 85);
    expect(woken[1000].quality, Quality.refused);
  });

  test('a result says when it rests on a doubt', () {
    final audit = Audit.of(_calm({1300: 23.5}));
    final s = audit.summary();
    expect((s.max.value, s.max.quality), (23.5, Quality.suspect));
    expect(s.max.reasons, [Reason.spike]);
    expect(s.min.quality, Quality.good);
    // One reading out of 2,000 does not cast a doubt on the mean.
    expect(s.mean.quality, Quality.good);
    final frozen = Audit.of(heartRate(4000).stuck(1000, 1000).samples);
    expect(frozen.summary().mean.quality, Quality.suspect);
    expect(frozen.summary().mean.reasons, contains(Reason.stuck));
  });

  test('rules older than this setting keep what may be the signal', () {
    Map<String, Object?> old(String about) => {
      'cadence_s': 60,
      'spike': {'limit': 4, 'floor': 0.2},
      'questions': [
        {'about': about, 'text': 'Is it?'},
      ],
    };
    expect(Rules.fromJson(old('many_spikes')).spike!.sure, isFalse);
    expect(Rules.fromJson(old('clock')).spike!.sure, isTrue);
  });

  test('a spike is judged with any number of neighbours', () {
    for (final (before, after) in [(3, 4), (3, 8), (2, 3), (1, 3), (4, 0)]) {
      for (final longest in [1, 3]) {
        final audit = Audit.of(
          _calm({700: 90}),
          rules: Rules(
            cadence: const Duration(minutes: 1),
            spike: SpikeRule(
              limit: 4,
              floor: 0.2,
              before: before,
              after: after,
              longest: longest,
              slope: before < 3,
            ),
          ),
        );
        expect(audit[700].reasons, [Reason.spike], reason: '$before, $after');
        expect(audit.report(), isNotEmpty);
      }
    }
  });

  test('the setting is kept with the rules', () {
    for (final what in LeaveOut.values) {
      final rules = Audit.of(_calm({}), leaveOut: what).rules;
      expect(Rules.fromJson(rules.toJson()).leaveOut, what);
    }
  });

  test('live, what is sure is left out as in an audit', () {
    final samples = _calm({700: 90, 1300: 23.5});
    final audit = Audit.of(samples);
    final gate = Gate.withRules(audit.rules);
    final live = [
      for (final (t, v) in samples) ...gate.add(t, v),
      ...gate.close(),
    ];
    expect(live[700].quality, Quality.refused);
    expect(live[1300].quality, Quality.suspect);
  });
}
