import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

final _start = DateTime.utc(2026, 3, 1);
DateTime _at(int i) => _start.add(Duration(minutes: 5 * i));

/// The temperature of a soil every 5 minutes, silent from 300 to 400 except for
/// what [said] gives.
List<Sample> _soil(Map<int, double> said) {
  final chance = math.Random(4);
  return [
    for (var i = 0; i < 700; i++)
      if (i < 300 || i >= 400)
        (_at(i), 18 + math.sin(i / 60) + chance.nextInt(5) / 50)
      else if (said[i] case final v?)
        (_at(i), v),
  ];
}

List<DateTime> _spikes(Iterable<Reading> readings) => [
  for (final r in readings)
    if (r.reasons.contains(Reason.spike)) r.time,
];

void main() {
  test('a value alone between two silences is checked too', () {
    final samples = _soil({350: 124.8});
    final audit = Audit.of(samples);
    expect(_spikes(audit.readings), [_at(350)]);
    // Alone, it may be a new level: it is marked, and says so in the result.
    expect(audit.summary().max.value, 124.8);
    expect(audit.summary().max.quality, Quality.suspect);
    final strict = Audit.of(samples, leaveOut: LeaveOut.marked);
    expect(strict.summary().max.value, lessThan(20));

    final gate = Gate.withRules(audit.rules);
    final live = [
      for (final (t, v) in samples) ...gate.add(t, v),
      ...gate.close(),
    ];
    expect(_spikes(live), [_at(350)]);
  });

  test('so is a pair, and the good one stays', () {
    final audit = Audit.of(_soil({350: 103, 351: 18.4}));
    expect(_spikes(audit.readings), [_at(350)]);
  });

  test('a silence leaves room for the signal to move', () {
    // 50 steps of silence: the soil could have warmed by a few degrees.
    final audit = Audit.of(_soil({350: 20.5}));
    expect(_spikes(audit.readings), isEmpty);
  });

  test('a gate emptied on the way invents nothing', () {
    final rules = Audit.of(_soil({})).rules;
    final gate = Gate.withRules(rules);
    final live = [
      for (var i = 0; i < 40; i++) ...[
        ...gate.add(_at(i), i < 20 ? 18 : 24),
        ...gate.close(),
      ],
    ];
    expect(live, hasLength(40));
    expect(_spikes(live), isEmpty);
  });

  test('the very first value has nothing to be held against', () {
    final audit = Audit.of([(_at(-200), 60), ..._soil({})]);
    expect(_spikes(audit.readings), isEmpty);
  });

  test('a noise that comes and goes does not hide a plain fault', () {
    final chance = math.Random(8);
    double noise(int i) =>
        (chance.nextDouble() - 0.5) * (i % 300 < 90 ? 0.2 : 0.02);
    final audit = Audit.of([
      for (var i = 0; i < 3000; i++)
        (_at(i), 8 + math.sin(i / 200) + noise(i) + (i == 1600 ? 0.05 : 0)),
    ]);
    expect(audit.rules.spike!.limit, 5);
    expect(_spikes(audit.readings), contains(_at(1600)));

    final wide = audit.rules.spike!;
    final before = audit.rules.copyWith(
      spike: SpikeRule(limit: 10, floor: wide.floor, slope: wide.slope),
    );
    final loose = Audit.of([
      for (final r in audit.readings) (r.time, r.raw),
    ], rules: before);
    expect(_spikes(loose.readings), isNot(contains(_at(1600))));
  });
}
