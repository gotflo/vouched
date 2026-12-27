import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

List<int> flagged(Audit a, Reason r) => [
  for (var i = 0; i < a.length; i++)
    if (a[i].reasons.contains(r)) i,
];

void main() {
  test('healthy signals raise few false alarms, with nothing to set', () {
    for (final make in signals) {
      for (var seed = 1; seed <= 5; seed++) {
        final s = make(6000, seed);
        final a = Audit.of(s.samples);
        expect(
          1 - a.count(Quality.good) / a.length,
          lessThan(0.01),
          reason: '${s.name}, seed $seed',
        );
        // The top of a heartbeat, once in thousands of samples.
        expect(a.count(Quality.refused), lessThan(6), reason: s.name);
        expect(flagged(a, Reason.stuck), isEmpty, reason: s.name);
      }
    }
  });

  test('an isolated jump is found, and only the jump', () {
    const heights = {
      heartRate: 60.0,
      temperature: 5.0,
      vibration: 8.0,
      power: 900.0,
    };
    for (final MapEntry(key: make, value: height) in heights.entries) {
      final healthy = make(6000);
      final before = flagged(Audit.of(healthy.samples), Reason.spike).toSet();
      final places = [for (var i = 100; i < 5900; i += 290) i];
      final a = Audit.of(healthy.withSpikes(places, height).samples);
      final found = flagged(a, Reason.spike).toSet();
      // Beside the start of a kettle, a jump hides behind the step.
      expect(
        places.where(found.contains).length,
        greaterThanOrEqualTo(
          make == power ? places.length * 0.8 : places.length,
        ),
        reason: healthy.name,
      );
      expect(
        found.difference({...places, ...before}).length,
        lessThan(4),
        reason: healthy.name,
      );
    }
  });

  test('the neighbours of a spike stay good', () {
    // The series of the spike test of ioos_qc, repeated so that there is
    // enough to learn from. That test refuses the two healthy neighbours too,
    // because it compares each value with the mean of the ones beside it.
    final rules = const Rules(spike: SpikeRule(limit: 3, floor: 5));
    final a = Audit.of(
      Signal('', const Duration(seconds: 1), [
        10, 12, 999.99, 13, 15, 40, 9, 9, //
      ]).samples,
      rules: rules,
    );
    expect(flagged(a, Reason.spike), [2, 5]);
  });

  test('a step is a change, not a spike', () {
    final v = <double?>[
      for (var i = 0; i < 200; i++) (i < 100 ? 20 : 45) + (i % 3) * 0.1,
    ];
    final a = Audit.of(Signal('', const Duration(seconds: 1), v).samples);
    expect(flagged(a, Reason.spike), isEmpty);
  });

  test('sharp peaks that come back all the time are the signal', () {
    final v = <double?>[
      for (var i = 0; i < 2000; i++)
        switch (i % 40) {
          0 || 1 => 900 + (i % 7),
          _ => (i % 5) * 1.0,
        },
    ];
    final a = Audit.of(Signal('', const Duration(seconds: 1), v).samples);
    expect(a.rules.spike, isNull);
    final why = a.rules.settings.firstWhere((s) => s.name == 'spike');
    expect(why.decided, Decided.off);
    expect(why.because, contains('taken for the signal'));
  });

  test('a signal at rest most of the time may jump', () {
    final v = <double?>[
      for (var i = 0; i < 2000; i++) i % 25 == 0 ? 80.0 + i % 3 : 0,
    ];
    final a = Audit.of(Signal('', const Duration(minutes: 1), v).samples);
    expect(a.rules.spike, isNull);
    expect(a.count(Quality.suspect), 0);
  });

  test('a spike on the first or the last sample is seen', () {
    final v = <double?>[for (var i = 0; i < 60; i++) 20 + (i % 4) * 0.5];
    v[0] = 500;
    v[59] = -500;
    final a = Audit.of(Signal('', const Duration(seconds: 1), v).samples);
    expect(flagged(a, Reason.spike), [0, 59]);
  });

  test('neighbours are never looked for on the other side of a gap', () {
    final start = DateTime.utc(2026);
    final samples = [
      for (var i = 0; i < 100; i++)
        (start.add(Duration(seconds: i)), 20 + (i % 4) * 0.5),
      // Two values, an hour later, at another level.
      (start.add(const Duration(hours: 1)), 60.0),
      (start.add(const Duration(hours: 1, seconds: 1)), 60.5),
    ];
    final a = Audit.of(samples);
    expect(flagged(a, Reason.spike), isEmpty);
    expect(a[100].silence, const Duration(seconds: 3501));
  });
}
