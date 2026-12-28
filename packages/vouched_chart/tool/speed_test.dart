// How long it takes, on this machine and in debug mode:
//   flutter test tool/speed_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vouched_chart/src/chart.dart';
import 'package:vouched_chart/vouched_chart.dart';

import '../test/signals.dart';

void main() {
  testWidgets('a million samples', (t) async {
    final w = Stopwatch()..start();
    final a = Audit.of(long(1000000, faults: 2000));
    debugPrint('check ${w.elapsedMilliseconds} ms');
    w.reset();
    partOf(a, null, null);
    debugPrint('columns ${w.elapsedMilliseconds} ms');
    w.reset();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: VouchedChart(a))),
      ),
    );
    debugPrint(
      'first drawing ${w.elapsedMilliseconds} ms, ${a.episodes.length} faults',
    );
    w.reset();
    await t.tapAt(const Offset(200, 200));
    await t.pumpAndSettle();
    debugPrint('a tap ${w.elapsedMilliseconds} ms');
  });
  testWidgets('live, 130 samples per second', (t) async {
    final gate = LiveGate();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VouchedChart.live(gate, window: const Duration(seconds: 10)),
          ),
        ),
      ),
    );
    final s = long(6000, faults: 5, step: const Duration(microseconds: 7692));
    var i = 0;
    for (; i < 3000; i++) {
      gate.add(s[i].$1, s[i].$2);
    }
    await t.pump();
    final w = Stopwatch()..start();
    for (var f = 0; f < 200; f++) {
      gate.add(s[i].$1, s[i++].$2);
      gate.add(s[i].$1, s[i++].$2);
      await t.pump();
    }
    debugPrint(
      'one live image ${(w.elapsedMicroseconds / 200 / 1000).toStringAsFixed(2)} ms',
    );
    await t.pumpWidget(const SizedBox());
    gate.dispose();
  });
}
