import 'dart:io';

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

void main() {
  // The figures of the README, on the recording of the example.
  final rows = [
    for (final line in File('example/heart_rate.csv').readAsLinesSync().skip(1))
      [for (final cell in line.split(',')) double.parse(cell)],
  ];
  final samples = <Sample>[
    for (final [seconds, armband, _] in rows)
      (
        DateTime.utc(
          2026,
        ).add(Duration(milliseconds: (seconds * 1000).round())),
        armband,
      ),
  ];

  test('an armband that sends 0 no longer pulls the mean down', () {
    final audit = Audit.of(samples, min: 20, max: 250);
    expect(audit.counts, {Reason.outOfRange: 120});

    final plain = samples.map((s) => s.$2!).reduce((a, b) => a + b);
    expect(plain / samples.length, closeTo(54.9, 0.05));
    expect(audit.summary().mean.value, closeTo(63.8, 0.05));

    final strap = [
      for (final (i, row) in rows.indexed)
        if (audit[i].value != null) row[2],
    ];
    expect(strap.reduce((a, b) => a + b) / strap.length, closeTo(64.8, 0.05));
  });

  test('with nothing set, it asks what the 0 means', () {
    final questions = Audit.of(samples).rules.questions;
    expect(questions.map((q) => q.about), contains('zero'));
  });

  test('live, each 0 is left out as it comes', () {
    final gate = Gate(min: 20, max: 250);
    final out = [
      for (final (time, value) in samples) ...gate.add(time, value),
      ...gate.close(),
    ];
    expect(out.where((r) => r.raw == 0 && r.value != null), isEmpty);
    expect(out.where((r) => r.raw == 0), hasLength(120));
  });
}
