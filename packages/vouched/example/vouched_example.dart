import 'package:vouched/vouched.dart';

void main() {
  // A thermometer, one value a minute. The 37.2 is a glitch, -127 means that
  // the probe was unplugged, and nothing came for 20 minutes.
  final start = DateTime.utc(2026, 3, 1, 8);
  final samples = <Sample>[
    for (var i = 0; i < 120; i++)
      if (i < 60 || i >= 80)
        (
          start.add(Duration(minutes: i)),
          switch (i) {
            30 => 37.2,
            95 => -127,
            _ => 20.5 + (i % 4) * 0.1,
          },
        ),
  ];

  // Data you already have. Nothing to set: the checks are learned.
  final audit = Audit.of(samples, source: 'thermometer');
  print(audit.report());

  // A mean that says how much of the time it stands on.
  print('\n${audit.summary().mean}');

  // The same checks, live.
  final gate = Gate.withRules(audit.rules, source: 'thermometer');
  for (final (time, value) in samples) {
    for (final reading in gate.add(time, value)) {
      if (!reading.isGood) print('${reading.time}  $reading');
    }
  }
}
