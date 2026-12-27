import 'dart:math' as math;

/// Simulated signals, each with the habits of a real kind of sensor. Every
/// fault is injected on purpose, so its place is known.
final class Signal {
  Signal(this.name, this.step, this.values);

  final String name;
  final Duration step;
  final List<double?> values;

  static final start = DateTime.utc(2026, 1, 1);

  DateTime at(int i) => start.add(step * i);

  List<(DateTime, double?)> get samples => [
    for (var i = 0; i < values.length; i++) (at(i), values[i]),
  ];

  List<int> get microseconds => [
    for (var i = 0; i < values.length; i++) at(i).microsecondsSinceEpoch,
  ];

  /// A copy with a jump at each place of [spikes].
  Signal withSpikes(Iterable<int> spikes, double height) {
    final v = [...values];
    for (final i in spikes) {
      v[i] = v[i]! + height;
    }
    return Signal(name, step, v);
  }

  /// A copy where the value freezes from [from], for [length] samples.
  Signal stuck(int from, int length) {
    final v = [...values];
    v.fillRange(from, from + length, v[from]);
    return Signal(name, step, v);
  }
}

double _gauss(math.Random r) =>
    math.sqrt(-2 * math.log(1 - r.nextDouble())) *
    math.cos(2 * math.pi * r.nextDouble());

double _round(double v, double step) => (v / step).roundToDouble() * step;

/// Heart rate in whole beats per minute, one per second: rest, effort, rest.
Signal heartRate(int n, [int seed = 1]) {
  final r = math.Random(seed);
  var level = 65.0;
  return Signal('heart rate, 1 per second', const Duration(seconds: 1), [
    for (var i = 0; i < n; i++)
      () {
        final t = i / n;
        final target = t < 0.3
            ? 65.0
            : t < 0.7
            ? 150.0
            : 85.0;
        level += (target - level) / 40 + _gauss(r) * 0.6;
        return (level + 2.5 * math.sin(i * 0.25 * 2 * math.pi)).roundToDouble();
      }(),
  ]);
}

/// Room temperature to the tenth of a degree, one per minute, slow and steady.
Signal temperature(int n, [int seed = 2]) {
  final r = math.Random(seed);
  return Signal('temperature, 1 per minute', const Duration(minutes: 1), [
    for (var i = 0; i < n; i++)
      _round(
        20 + 2.5 * math.sin(2 * math.pi * i / 1440) + _gauss(r) * 0.06,
        0.1,
      ),
  ]);
}

/// Vibration of a machine: pure noise, 100 per second.
Signal vibration(int n, [int seed = 3]) {
  final r = math.Random(seed);
  return Signal('vibration, 100 per second', const Duration(milliseconds: 10), [
    for (var i = 0; i < n; i++) _gauss(r) * 0.4,
  ]);
}

/// Electrocardiogram in microvolts, 130 per second. Its sharp peaks are the
/// signal itself.
Signal ecg(int n, [int seed = 4]) {
  final r = math.Random(seed);
  final v = List<double>.generate(n, (i) => _gauss(r) * 12);
  void wave(double centre, double width, double height) {
    for (
      var i = math.max(0, (centre - 4 * width).floor());
      i < math.min(n, centre + 4 * width);
      i++
    ) {
      final x = (i - centre) / width;
      v[i] += height * math.exp(-x * x / 2);
    }
  }

  for (var b = 60.0; b < n; b += 130 * (0.85 + _gauss(r) * 0.03)) {
    wave(b - 21, 3.2, 110);
    wave(b - 2.6, 1.1, -140);
    wave(b, 1.3, 1150);
    wave(b + 2.8, 1.2, -260);
    wave(b + 33, 6.5, 240);
  }
  return Signal(
    'electrocardiogram, 130 per second',
    const Duration(microseconds: 7692),
    [for (final x in v) x.roundToDouble()],
  );
}

/// Rain in a tipping bucket, every five minutes: nothing, most of the time.
Signal rain(int n, [int seed = 5]) {
  final r = math.Random(seed);
  var left = 0;
  return Signal('rain, every 5 minutes', const Duration(minutes: 5), [
    for (var i = 0; i < n; i++)
      () {
        if (left > 0) {
          left--;
          return _round(r.nextDouble() * 3, 0.2);
        }
        if (r.nextDouble() < 0.012) left = 3 + r.nextInt(9);
        return 0.0;
      }(),
  ]);
}

/// Electric power of a home, every ten seconds: steps up and down.
Signal power(int n, [int seed = 6]) {
  final r = math.Random(seed);
  final on = <int>[0, 0, 0];
  const watts = [1500.0, 90.0, 2200.0];
  return Signal('power, every 10 seconds', const Duration(seconds: 10), [
    for (var i = 0; i < n; i++)
      () {
        var p = 180 + _gauss(r) * 4;
        for (var k = 0; k < 3; k++) {
          if (on[k] > 0) {
            on[k]--;
            p += watts[k];
          } else if (r.nextDouble() < 0.004) {
            on[k] = 20 + r.nextInt(120);
          }
        }
        return _round(p, 1);
      }(),
  ]);
}

final signals = [heartRate, temperature, vibration, ecg, rain, power];
