import 'dart:io';

import 'package:vouched/vouched.dart';

/// A real recording: 14 minutes with an optical armband, and a chest
/// strap worn at the same time to compare. Three times, the armband had no
/// reading and sent 0.
void main() {
  final file = File.fromUri(Platform.script.resolve('heart_rate.csv'));
  final start = DateTime.utc(2026);
  final armband = <Sample>[], strap = <double>[];
  for (final line in file.readAsLinesSync().skip(1)) {
    final [seconds, pulse, reference] = [
      for (final cell in line.split(',')) double.parse(cell),
    ];
    armband.add((
      start.add(Duration(milliseconds: (seconds * 1000).round())),
      pulse,
    ));
    strap.add(reference);
  }

  // Here 0 means no reading: say what a heart rate can be, and that is all.
  final audit = Audit.of(armband, source: 'armband', min: 20, max: 250);
  print(audit.report());

  // What the strap said during the seconds that count.
  final kept = [
    for (var i = 0; i < strap.length; i++)
      if (audit[i].value != null) strap[i],
  ];
  final mean = kept.reduce((a, b) => a + b) / kept.length;
  print('\nstrap, same seconds: ${mean.toStringAsFixed(1)}');
}
