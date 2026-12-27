import 'dart:io';

import 'package:vouched/src/engine.dart';
import 'package:vouched/vouched.dart';

import 'signals.dart';

/// How long the work takes. To be run compiled, as an application is:
/// `dart compile exe tool/bench.dart -o bench && ./bench`.
void main() {
  const n = 1000000;
  for (final make in [heartRate, ecg, temperature]) {
    final s = make(n);
    final us = s.microseconds;
    final values = [for (final v in s.values) v!];
    final audit = _best(5, () => Audit.columns(us, values));
    final rules = Audit.columns(us, values).rules;
    final engine = _best(5, () {
      var kept = 0;
      final e = Engine(rules, (_, _, _, _) => kept++);
      for (var i = 0; i < n; i++) {
        e.add(us[i], values[i]);
      }
      e.close();
      if (kept != n) throw StateError('$kept');
    });
    final live = _best(3, () {
      final gate = Gate();
      var kept = 0;
      for (var i = 0; i < n; i++) {
        kept += gate.add(s.at(i), values[i]).length;
      }
      if (kept + gate.close().length != n) throw StateError('$kept');
    });
    stdout.writeln(
      '${s.name}: audit ${_rate(n, audit)}, checks alone '
      '${_rate(n, engine)}, live with learning ${_rate(n, live)}',
    );
  }
}

int _best(int times, void Function() work) {
  var best = 1 << 62;
  for (var i = 0; i < times; i++) {
    final w = Stopwatch()..start();
    work();
    if (w.elapsedMicroseconds < best) best = w.elapsedMicroseconds;
  }
  return best;
}

String _rate(int n, int us) =>
    '${(n / us).toStringAsFixed(1)} million samples/s';
