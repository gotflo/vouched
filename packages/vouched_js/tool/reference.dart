import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vouched/vouched.dart';

import '../../vouched/tool/signals.dart';

/// Writes simulated signals with the verdicts of Dart, in build/reference/, for
/// the tests of the JavaScript package to find the same.
void main() {
  final out = Directory('build/reference')..createSync(recursive: true);
  for (final make in signals) {
    for (final seed in [11, 12]) {
      final signal = make(6000, seed);
      _write(
        out,
        '${signal.name}_$seed'.replaceAll(RegExp('[ ,]+'), '_'),
        signal,
        seed,
      );
    }
  }
}

void _write(Directory out, String name, Signal signal, int seed) {
  final random = math.Random(seed);
  final values = [for (final v in signal.values) v ?? double.nan];
  final us = [...signal.microseconds];
  final sorted = values.where((v) => v.isFinite).toList()..sort();
  final wide = sorted.last - sorted.first;
  // One of each fault: jumps, a frozen sensor, a code, infinity, two times
  // that are wrong, and two silences.
  for (var k = 0; k < 30; k++) {
    final i = random.nextInt(values.length);
    values[i] += (random.nextBool() ? 1 : -1) * wide * random.nextDouble();
  }
  values.fillRange(1500, 1560, values[1500]);
  values.fillRange(2500, 2540, -999);
  values[3000] = double.infinity;
  us[3500] = us[3499];
  us[3600] = us[3590];
  final keep = [
    for (var i = 0; i < values.length; i++)
      if (!(i >= 4000 && i < 4100 || i >= 5000 && i < 5007)) i,
  ];
  final ms = Float64List.fromList([for (final i in keep) us[i] / 1000]);
  final x = Float64List.fromList([for (final i in keep) values[i]]);

  final audit = Audit.columns([for (final m in ms) (m * 1000).round()], x);
  final gate = Gate();
  final live = [
    for (var i = 0; i < x.length; i++)
      ...gate.add(
        DateTime.fromMicrosecondsSinceEpoch(
          (ms[i] * 1000).round(),
          isUtc: true,
        ),
        x[i].isNaN ? null : x[i],
      ),
    ...gate.close(),
  ];
  File('${out.path}/$name.times').writeAsBytesSync(ms.buffer.asUint8List());
  File('${out.path}/$name.values').writeAsBytesSync(x.buffer.asUint8List());
  File('${out.path}/$name.json').writeAsStringSync(
    jsonEncode({
      'audit': audit.toJson(),
      'report': audit.report(),
      'offline': [for (final r in audit.readings) _verdict(r)],
      'live': [for (final r in live) _verdict(r)],
      'rules': gate.rules.toJson(),
    }),
  );
}

String _verdict(Reading r) =>
    '${r.quality.name} ${r.reasons.map((x) => x.name).join(' ')}'
    '${r.silence == null ? '' : ' after ${r.silence!.inMicroseconds / 1000}'}';
