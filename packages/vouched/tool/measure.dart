import 'dart:io';
import 'dart:math' as math;

import 'package:vouched/vouched.dart';

import 'signals.dart';

/// What is found, and what is flagged by mistake, on simulated signals where
/// the place of each fault is known. Two usual rules are given beside it: more
/// than 3 standard deviations from the mean of the series, and the Hampel
/// filter with its usual settings, 3 neighbours on each side and a limit of 3.
void main() {
  const n = 6000, seeds = 10;
  stdout.writeln(
    '| Simulated signal | Jump | vouched | Hampel, usual settings | '
    '3 standard deviations |\n'
    '|---|---:|---:|---:|---:|',
  );
  for (final make in signals) {
    for (final size in [8, 20]) {
      var put = 0, healthy = 0;
      final found = [0, 0, 0], wrong = [0, 0, 0];
      for (var seed = 1; seed <= seeds; seed++) {
        final r = math.Random(seed);
        final clean = make(n, seed);
        final places = {for (var i = 0; i < 30; i++) 20 + r.nextInt(n - 40)};
        final v = [...clean.values];
        final noise = _localNoise(v);
        for (final i in places) {
          v[i] = v[i]! + (r.nextBool() ? size : -size) * noise;
        }
        final a = Audit.of(Signal('', clean.step, v).samples);
        final mean = v.fold(0.0, (s, x) => s + x!) / n;
        final sd = math.sqrt(
          v.fold(0.0, (s, x) => s + math.pow(x! - mean, 2)) / n,
        );
        for (var i = 0; i < n; i++) {
          final rules = [
            a[i].reasons.contains(Reason.spike),
            _hampel(v, i),
            (v[i]! - mean).abs() > 3 * sd,
          ];
          final bad = places.contains(i);
          bad ? put++ : healthy++;
          for (var k = 0; k < 3; k++) {
            if (rules[k]) (bad ? found : wrong)[k]++;
          }
        }
      }
      String share(int k, int of, int digits) =>
          '${(100 * k / of).toStringAsFixed(digits)}%';
      final cells = [
        for (var k = 0; k < 3; k++)
          '${share(found[k], put, 0)}, ${share(wrong[k], healthy, 2)}',
      ];
      stdout.writeln('| ${make(2).name} | $size | ${cells.join(' | ')} |');
    }
  }
}

bool _hampel(List<double?> v, int i) {
  final near = [
    for (var k = math.max(0, i - 3); k <= math.min(v.length - 1, i + 3); k++)
      v[k]!,
  ];
  double middle(List<double> x) => (x..sort())[x.length ~/ 2];
  final m = middle([...near]);
  final mad = middle([for (final x in near) (x - m).abs()]);
  return (v[i]! - m).abs() > 3 * 1.4826 * mad;
}

/// The usual distance between a value and the mean of its two neighbours,
/// zeros left out, so that it exists for a signal at rest.
double _localNoise(List<double?> v) {
  final d = [
    for (var i = 1; i < v.length - 1; i++)
      (v[i]! - (v[i - 1]! + v[i + 1]!) / 2).abs(),
  ].where((x) => x > 0).toList()..sort();
  return d[d.length ~/ 2];
}
