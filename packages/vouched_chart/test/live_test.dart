import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vouched_chart/vouched_chart.dart';

import 'signals.dart';

Widget page(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  test('no sample is lost, and none is judged twice', () {
    final gate = LiveGate();
    final alone = Gate();
    final samples = greenhouse();
    final direct = <Reading>[];
    for (final (i, (time, value)) in samples.indexed) {
      gate.add(time, value);
      direct.addAll(alone.add(time, value));
      expect(gate.readings.length + gate.pending.length, i + 1);
      expect(gate.readings.length, direct.length);
      if (gate.pending.isNotEmpty) expect(gate.pending.last.$1, time);
    }
    gate.close();
    direct.addAll(alone.close());
    expect(gate.pending, isEmpty);
    expect(
      [for (final r in gate.readings) '$r'],
      [for (final r in direct) '$r'],
    );
    gate.dispose();
  });

  test('the memory has a limit', () {
    final gate = LiveGate(keep: 100);
    for (final (time, value) in long(5000)) {
      gate.add(time, value);
      expect(gate.readings.length, lessThanOrEqualTo(126));
    }
    expect(gate.readings.length, greaterThanOrEqualTo(100));
    expect(() => LiveGate(keep: 5), throwsRangeError);
    gate.dispose();
  });

  test('it follows a stream to its end, and lets go of it', () async {
    final gate = LiveGate();
    await gate.follow(Stream.fromIterable(long(200))).asFuture<void>();
    expect(gate.readings.length + gate.pending.length, 200);
    gate.dispose();

    var cancelled = false;
    final other = LiveGate();
    other.follow(
      StreamController<Sample>(onCancel: () => cancelled = true).stream,
    );
    other.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(cancelled, isTrue);
  });

  testWidgets('from the first sample to the thousandth', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(375, 900);
    addTearDown(t.view.reset);
    final gate = LiveGate(gate: Gate(source: 'Greenhouse'));
    await t.pumpWidget(
      page(
        Column(
          children: [
            VouchedChart.live(gate, unit: '°C'),
            VouchedRibbon.live(gate, unit: '°C'),
          ],
        ),
      ),
    );
    expect(find.text('No sample to show'), findsNWidgets(2));
    var learned = false;
    for (final (time, value) in [
      ...greenhouse(),
      ...greenhouse().map((s) => (s.$1.add(const Duration(days: 3)), s.$2)),
    ]) {
      gate.add(time, value);
      await t.pump();
      expect(t.takeException(), isNull);
      learned |= gate.gate.rules.learned;
      expect(
        find.text('Following the sensor live'),
        learned ? findsOneWidget : findsNothing,
      );
    }
    await t.pumpWidget(const SizedBox());
    gate.dispose();
  });

  testWidgets('a silence shows as a gap that grows, then ends', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1000, 900);
    addTearDown(t.view.reset);
    final gate = LiveGate(silentAfter: const Duration(seconds: 4));
    for (final (time, value) in long(100)) {
      gate.add(time, value);
    }
    final handle = t.ensureSemantics();
    await t.pumpWidget(page(VouchedChart.live(gate)));
    expect(find.semantics.byValue(RegExp('Gap')), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(gate.pending, isEmpty);
    expect(gate.quietUntil, isNotNull);
    expect(find.semantics.byValue(RegExp('Gap: 1')), findsOne);
    gate.add(start.add(const Duration(seconds: 130)), 50.2);
    gate.add(start.add(const Duration(seconds: 131)), 50.3);
    gate.close();
    await t.pump();
    expect(gate.quietUntil, isNull);
    expect(gate.readings.where((r) => r.silence != null), hasLength(1));
    expect(find.semantics.byValue(RegExp('Gap: 1')), findsOne);
    await t.pumpWidget(const SizedBox());
    gate.dispose();
    handle.dispose();
  });

  testWidgets('a chosen fault stays chosen while the chart moves on', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1000, 900);
    addTearDown(t.view.reset);
    final handle = t.ensureSemantics();
    final gate = LiveGate();
    final samples = greenhouse();
    for (final (time, value) in samples.take(262)) {
      gate.add(time, value);
    }
    Fault? chosen;
    await t.pumpWidget(
      page(VouchedChart.live(gate, utc: true, onSelected: (f) => chosen = f)),
    );
    // Any place inside the fault that lasts.
    for (var x = 500.0; x < 980 && chosen?.reason != Reason.stuck; x += 20) {
      await t.tapAt(Offset(x, 330));
      await t.pump();
    }
    expect(chosen?.reason, Reason.stuck);
    final title = 'Stuck value, ';
    Matcher read(bool aloud) => containsSemantics(isLiveRegion: aloud);
    await t.pumpAndSettle();
    expect(t.getSemantics(find.textContaining(title)), read(true));
    for (final (time, value) in samples.skip(262)) {
      gate.add(time, value);
      await t.pump();
      expect(find.textContaining(title), findsOneWidget);
    }
    // It grew, and a screen reader does not say it again at each sample.
    await t.pump(const Duration(seconds: 5));
    expect(t.getSemantics(find.textContaining(title)), read(false));
    handle.dispose();
    await t.pumpWidget(const SizedBox());
    gate.dispose();
  });

  testWidgets('the window can be yours', (t) async {
    final gate = LiveGate();
    for (final (time, value) in long(3000)) {
      gate.add(time, value);
    }
    for (final window in const [
      Duration(seconds: 5),
      Duration(minutes: 5),
      Duration(days: 30),
    ]) {
      await t.pumpWidget(page(VouchedChart.live(gate, window: window)));
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox());
    gate.dispose();
  });
}
