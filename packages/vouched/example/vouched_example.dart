import 'package:vouched/vouched.dart';

void main() {
  // A thermometer, one value a minute. The 37.2 is a glitch, nothing came for
  // 20 minutes, and -127 is what this sensor writes with its probe unplugged.
  final start = DateTime.utc(2026, 3, 1, 8);
  final samples = <Sample>[
    for (var i = 0; i < 120; i++)
      if (i < 60 || i >= 80)
        (
          start.add(Duration(minutes: i)),
          switch (i) {
            30 => 37.2,
            95 => -127,
            _ => 18 + i / 25 + (i % 4) * 0.1,
          },
        ),
  ];

  // Data you already have. Nothing to set: the checks are learned.
  final audit = Audit.of(samples, source: 'thermometer');
  print(audit.report());

  // The mean, and how much of the time it stands on.
  final day = audit.summary();
  final measured = (100 * day.coverage).round();
  print('\nmean ${day.mean.value?.toStringAsFixed(1)}, $measured% measured');

  // The same checks, live.
  final gate = Gate.withRules(audit.rules, source: 'thermometer');
  final live = [
    for (final (time, value) in samples) ...gate.add(time, value),
    // The last ones still wait for their neighbours.
    ...gate.close(),
  ];
  for (final reading in live) {
    if (!reading.isGood) print('${reading.time}  $reading');
  }
}
