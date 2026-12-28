import 'dart:math' as math;

import 'package:vouched_chart/vouched_chart.dart';

final start = DateTime.utc(2026, 5, 4);

/// Three days of a greenhouse, one value every 10 minutes: a spike, six hours
/// stuck, five hours of silence, and the code of an unplugged probe.
List<Sample> greenhouse() {
  final noise = math.Random(5);
  final degrees = [
    for (var i = 0; i < 432; i++)
      (219 -
                  40 * math.cos(i / 144 * 2 * math.pi) +
                  (noise.nextDouble() - 0.5) * 6)
              .round() /
          10,
  ];
  return [
    for (var i = 0; i < 432; i++)
      if (i < 300 || i >= 330)
        (
          start.add(Duration(minutes: 10 * i)),
          switch (i) {
            96 => 34.6,
            >= 230 && < 266 => 25.0,
            390 => -999.0,
            _ => degrees[i],
          },
        ),
  ];
}

/// A signal of [n] samples, with [faults] spikes spread over it.
List<Sample> long(
  int n, {
  int faults = 0,
  Duration step = const Duration(seconds: 1),
}) {
  final noise = math.Random(1);
  final every = faults == 0 ? n + 1 : n ~/ faults;
  return [
    for (var i = 0; i < n; i++)
      (
        start.add(step * i),
        faults > 0 && i % every == every ~/ 2
            ? 90.0
            : double.parse(
                (50 + 5 * math.sin(i / 300) + noise.nextDouble())
                    .toStringAsFixed(2),
              ),
      ),
  ];
}
