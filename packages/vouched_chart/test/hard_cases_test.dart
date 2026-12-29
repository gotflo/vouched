import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vouched_chart/src/chart.dart' show liveSeries, partOf;
import 'package:vouched_chart/src/painter.dart';
import 'package:vouched_chart/src/series.dart';
import 'package:vouched_chart/vouched_chart.dart';

import 'signals.dart';

DateTime s(num i) => start.add(Duration(microseconds: (i * 1e6).round()));
double wave(int i) => 70 + 5 * math.sin(i / 7) + (i % 3) * 0.3;

Widget page(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

final drawing = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is PlanPainter,
);
PlanPainter painter(WidgetTester t) =>
    t.widget<CustomPaint>(drawing).painter! as PlanPainter;

Audit audit(
  int n,
  double Function(int i) value, {
  DateTime Function(int)? at,
}) => Audit.of([for (var i = 0; i < n; i++) ((at ?? s)(i), value(i))]);

LiveGate heard(int n, {Gate? gate, int keep = 20000, Duration? silentAfter}) {
  final g = LiveGate(gate: gate, keep: keep, silentAfter: silentAfter);
  for (var i = 0; i < n; i++) {
    g.add(s(i), wave(i));
  }
  // With a timer, the test lets go of it before its end.
  if (silentAfter == null) addTearDown(g.dispose);
  return g;
}

void main() {
  testWidgets('hundreds of words under the pointer', (t) async {
    await t.pumpWidget(
      page(VouchedChart(audit(3000, (i) => wave(i) + i / 100))),
    );
    final box = t.getRect(drawing);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: box.center);
    for (var x = box.left + 40; x < box.right - 8; x += 1) {
      await mouse.moveTo(Offset(x, box.center.dy));
      await t.pump();
      if (t.takeException() case final e?) fail('$x: $e');
    }
  });

  testWidgets('thousands of images, live', (t) async {
    final g = heard(300);
    const window = Duration(seconds: 120);
    await t.pumpWidget(page(VouchedChart.live(g, window: window)));
    for (var i = 300; i < 5300; i++) {
      g.add(s(i), wave(i));
      await t.pump();
      if (t.takeException() case final e?) fail('image $i: $e');
    }
    await t.pumpWidget(const SizedBox());
  });

  group('a clock set back by an hour', () {
    testWidgets('afterwards', (t) async {
      final a = Audit.of([
        for (var i = 0; i < 300; i++) (s(i), wave(i)),
        for (var i = 0; i < 100; i++) (s(i - 3600), wave(i)),
      ]);
      for (final widget in [
        VouchedChart(a),
        VouchedRibbon(a),
        VouchedChart(a, from: s(-3700), to: s(400)),
      ]) {
        await t.pumpWidget(page(widget));
        expect(t.takeException(), isNull);
      }
      final series = partOf(a, null, null).series;
      expect(series.stretches, hasLength(2));
      expect(series.start, lessThan(s(-3590).microsecondsSinceEpoch));
      expect(series.end, s(299).microsecondsSinceEpoch);
      // The line does not cross from one to the other.
      expect(series.cut.where((c) => c), hasLength(1));
      // Under the pointer, the right sample.
      final i = series.nearest(s(-3550).microsecondsSinceEpoch.toDouble())!;
      expect(series.us[i], s(-3550).microsecondsSinceEpoch);
    });

    testWidgets('live', (t) async {
      final g = heard(300);
      const window = Duration(minutes: 2);
      await t.pumpWidget(page(VouchedChart.live(g, window: window)));
      for (var i = 0; i < 300; i++) {
        g.add(s(i - 3600), wave(i));
        await t.pump();
        expect(t.takeException(), isNull);
      }
      final x = liveSeries(g, window);
      expect(x.us.where((u) => u >= x.start && u <= x.end).length, 121);
      expect(x.end, s(299 - 3600).microsecondsSinceEpoch);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('one time that makes no sense has its mark', (t) async {
    final a = audit(300, wave, at: (i) => i == 150 ? s(-86400) : s(i));
    await t.pumpWidget(page(VouchedChart(a)));
    final place = painter(t).plan.places.single;
    expect(place.fault.reason, Reason.timeBackwards);
    expect(place.fault.from.isAtSameMomentAs(s(-86400)), isTrue);
    expect(place.fault.at.isAtSameMomentAs(s(149)), isTrue);
    await t.tapAt(t.getTopLeft(drawing) + Offset(place.left, place.y!));
    await t.pumpAndSettle();
    expect(find.textContaining('Time goes back, '), findsOneWidget);
  });

  testWidgets('one of them does not move the live window', (t) async {
    final g = heard(300);
    final before = liveSeries(g, null);
    g.add(s(-86400), 70);
    expect(liveSeries(g, null).end, before.end);
    g
      ..add(s(301), 70)
      ..close();
    expect(liveSeries(g, null).end, s(301).microsecondsSinceEpoch);
  });

  testWidgets('a sensor silent for longer than the window', (t) async {
    final g = heard(200, silentAfter: const Duration(seconds: 1));
    const window = Duration(seconds: 5);
    await t.pumpWidget(
      page(
        Column(
          children: [
            VouchedChart.live(g, window: window),
            VouchedRibbon.live(g, window: window),
          ],
        ),
      ),
    );
    // The clock of a test only moves the timers, not the stopwatch.
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 6500));
    });
    await t.pump(const Duration(seconds: 2));
    expect(find.textContaining('Silent for '), findsNWidgets(2));
    expect(find.text('No sample to show'), findsNothing);
    final plan = painter(t).plan;
    expect(plan.places.single.fault.isGap, isTrue);
    expect(plan.places.single.right, closeTo(plan.plot.right, 0.1));
    expect(plan.places.single.left, closeTo(plan.plot.left, 0.1));
    await t.pumpWidget(const SizedBox());
    g.dispose();
  });

  test('a code or a gap is known before the verdict', () {
    final g = heard(300, gate: Gate(placeholders: {-999}, max: 200))
      ..add(s(300), -999)
      ..add(s(301), 500);
    var x = liveSeries(g, null);
    expect(x.kind.sublist(x.kind.length - 2), everyElement(Kind.hidden));
    g.add(s(400), 70);
    x = liveSeries(g, null);
    expect(x.cut.last, isTrue);
    expect(x.kind.last, Kind.pending);
    final waiting = x.faults.singleWhere((f) => f.isGap);
    g.close();
    // The same one, once the verdict has come.
    expect(liveSeries(g, null).faults.where((f) => f.isGap).single, waiting);
  });

  testWidgets('a stuck value past the scale does not lie on its edge', (
    t,
  ) async {
    final a = audit(600, (i) => i >= 300 && i < 420 ? 0 : wave(i));
    await t.pumpWidget(page(VouchedChart(a, unit: 'bpm')));
    final plan = painter(t).plan;
    final stuck = plan.places.singleWhere(
      (p) => p.fault.reason == Reason.stuck,
    );
    expect(stuck.beyond, -1);
    expect(
      plan.written.map((w) => w.words.plainText),
      contains(startsWith('0.0\u00a0bpm, ')),
    );
  });

  testWidgets('the panel follows a gap that grows', (t) async {
    final g = heard(100, silentAfter: const Duration(milliseconds: 100));
    await t.pumpWidget(page(VouchedChart.live(g)));
    Future<String> later() async {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1200)),
      );
      await t.pump(const Duration(seconds: 1));
      return t
          .widgetList<Text>(find.textContaining('No usable value for '))
          .map((w) => w.data!)
          .join();
    }

    await later();
    final place = painter(t).plan.places.single;
    await t.tapAt(
      t.getTopLeft(drawing) + Offset((place.left + place.right) / 2, 100),
    );
    final panel = find.textContaining('No usable value for ');
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(t.getSemantics(panel), containsSemantics(isLiveRegion: true));
    final before = await later(), after = await later();
    expect(before, isNotEmpty);
    expect(after, isNot(before));
    // A screen reader reads it once, not each time it grows.
    await t.pump(const Duration(seconds: 5));
    expect(t.getSemantics(panel), containsSemantics(isLiveRegion: false));
    await t.pumpWidget(const SizedBox());
    g.dispose();
  });

  testWidgets('a tap is read aloud, even with samples at each image', (
    t,
  ) async {
    final g = LiveGate();
    addTearDown(g.dispose);
    var i = 0;
    void hear(int n) {
      for (final end = i + n; i < end; i++) {
        g.add(s(i), i < 150 ? wave(i) : 71.5);
      }
    }

    hear(210);
    await t.pumpWidget(page(VouchedChart.live(g)));
    final place = painter(t).plan.places.single;
    await t.tapAt(
      t.getTopLeft(drawing) + Offset((place.left + place.right) / 2, 100),
    );
    // On the first image, the panel is still fully transparent.
    hear(2);
    await t.pump();
    final said = <String>{};
    for (var image = 0; image < 20; image++) {
      hear(2);
      await t.pump(const Duration(milliseconds: 16));
      final panel = t.getSemantics(find.textContaining('The value stays at '));
      expect(panel, containsSemantics(isLiveRegion: true));
      said.add(panel.label);
    }
    // In the same words, or it would be read again.
    expect(said, hasLength(1));
  });

  testWidgets('a current of some nanoamperes', (t) async {
    await t.pumpWidget(
      page(VouchedChart(audit(300, (i) => wave(i) * 1e-9), unit: 'A')),
    );
    expect(find.textContaining(RegExp(r'^7\.\d+e-8.A$')), findsOneWidget);
    final axis = painter(t).plan.written.map((w) => w.words.plainText);
    expect(axis.where((w) => w.endsWith('e-8')).toSet().length, greaterThan(2));
  });

  testWidgets('without a fault, there is one mean', (t) async {
    // One value a second, then one every two seconds.
    final a = audit(
      600,
      (i) => (i < 300 ? 20 : 30) + (i % 5) * 0.1,
      at: (i) => s(i < 300 ? i : 2 * i - 300),
    );
    await t.pumpWidget(page(VouchedChart(a, title: 'Pump')));
    expect(partOf(a, null, null).series.faults, isEmpty);
    expect(find.textContaining('raw'), findsNothing);
    expect(t.getSemantics(drawing).label, 'Pump, No fault found');
  });

  test('the raw mean differs by the faults, and by nothing else', () {
    final a = audit(600, (i) => i == 300 ? 900 : wave(i));
    final shown = partOf(a, null, null);
    final every = [for (var i = 0; i < 600; i++) i == 300 ? 900 : wave(i)];
    expect(
      shown.raw,
      closeTo(every.reduce((x, y) => x + y) / every.length, 1e-9),
    );
  });

  testWidgets('a part where there is nothing', (t) async {
    for (final (from, to) in [
      (s(1000), null),
      (null, s(-1000)),
      (s(1000), s(2000)),
      (s(200), s(100)),
      (s(299), s(299)),
      (s(299), null),
    ]) {
      final a = audit(300, wave);
      await t.pumpWidget(
        page(
          Column(
            children: [
              VouchedChart(a, from: from, to: to),
              VouchedRibbon(a, from: from, to: to),
            ],
          ),
        ),
      );
      expect(t.takeException(), isNull, reason: '$from $to');
    }
  });

  testWidgets('the arrows reach every fault, even twins', (t) async {
    final a = Audit.of([
      for (var i = 0; i < 150; i++) (s(i), wave(i)),
      (s(100), 1),
      (s(150), wave(150)),
      (s(100), 1),
      for (var i = 151; i < 300; i++) (s(i), i == 200 ? 500 : wave(i)),
    ]);
    final said = <Fault?>[];
    await t.pumpWidget(page(VouchedChart(a, onSelected: said.add)));
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    for (var i = 0; i < 6; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
    }
    expect(said, partOf(a, null, null).series.faults);
    expect(said.length, 3);
  });

  testWidgets('another series tells that the choice is lost', (t) async {
    final said = <Fault?>[];
    Widget chart(double peak) => page(
      VouchedChart(
        audit(300, (i) => i == 150 ? peak : wave(i)),
        onSelected: said.add,
      ),
    );
    await t.pumpWidget(chart(200));
    final place = painter(t).plan.places.single;
    await t.tapAt(t.getTopLeft(drawing) + Offset(place.left, place.y!));
    await t.pump();
    // The same fault, in a series read again: nothing is lost.
    await t.pumpWidget(chart(201));
    await t.pumpAndSettle();
    expect(find.textContaining('201'), findsWidgets);
    expect(said, hasLength(1));
    await t.pumpWidget(chart(wave(150)));
    await t.pumpAndSettle();
    expect(said, hasLength(2));
    expect(said.last, isNull);
  });

  test(
    'an error of the sensor reaches you, and does not stop the rest',
    () async {
      final g = LiveGate();
      final source = StreamController<Sample>();
      final errors = <Object>[];
      g.follow(source.stream, onError: (e, _) => errors.add(e));
      source
        ..add((s(0), 1))
        ..addError('cut')
        ..add((s(1), 2));
      await Future<void>.delayed(Duration.zero);
      expect(errors, ['cut']);
      expect(g.readings.length + g.pending.length, 2);
      g.dispose();
    },
  );

  test('a memory shorter than the window leaves no void', () {
    final x = liveSeries(heard(1000, keep: 200), const Duration(minutes: 10));
    expect(x.end, s(999).microsecondsSinceEpoch);
    expect((x.end - x.start) / 1e6, closeTo(200, 5));
    // At the very beginning, the room to come stays empty.
    final y = liveSeries(heard(100, keep: 200), const Duration(minutes: 10));
    expect((y.end - y.start) / 1e6, 600);
  });

  testWidgets('a ribbon without a sample does not say that all is well', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(page(VouchedRibbon(Audit.of(const []))));
    expect(find.bySemanticsLabel('No sample to show'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('No fault')), findsNothing);
    handle.dispose();
  });

  testWidgets('a ribbon in a row that sets no width', (t) async {
    await t.pumpWidget(page(Row(children: [VouchedRibbon(audit(100, wave))])));
    expect(t.takeException(), isNull);
  });

  testWidgets('any word can be yours, and any direction', (t) async {
    await t.pumpWidget(
      page(VouchedChart(audit(300, wave), labels: const _MyWords())),
    );
    expect(find.text('Average'), findsOneWidget);
    expect(find.text('No fault found'), findsOneWidget);
    expect(painter(t).plan.written.map((w) => w.words.textDirection).toSet(), {
      TextDirection.rtl,
    });
  });

  testWidgets('too few samples: it does not say that all is well', (t) async {
    final a = audit(10, (i) => i == 6 ? -999 : 21 + (i % 3) * 0.1);
    await t.pumpWidget(
      page(Column(children: [VouchedChart(a), VouchedRibbon(a)])),
    );
    expect(find.text('Mean, not checked'), findsOneWidget);
    expect(find.text('Too few samples to judge'), findsNWidgets(2));
    expect(find.textContaining('No fault'), findsNothing);
    expect(find.textContaining('good values'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('No fault')), findsNothing);
  });

  testWidgets('a probe that sends codes for hours', (t) async {
    final a = audit(432, (i) => i >= 200 && i < 240 ? -999 : wave(i));
    await t.pumpWidget(page(VouchedChart(a)));
    final series = partOf(a, null, null).series;
    final gap = series.faults.singleWhere((f) => f.isGap);
    final codes = series.faults.singleWhere((f) => !f.isGap);
    expect((codes.reason, codes.count), (Reason.placeholder, 40));
    expect(series.silence, gap.length);
    // Two faults at the same moment: one name, and it is the right one.
    final names = painter(t).plan.written.map((w) => w.words.plainText);
    expect(names, contains('Placeholder code'));
    expect(names, isNot(contains('Gap')));
  });

  test('the raw mean is there only when a number was left out', () {
    double? raw(double? Function(int i) value) => partOf(
      Audit.of([for (var i = 0; i < 300; i++) (s(i), value(i))]),
      null,
      null,
    ).raw;
    expect(raw(wave), isNull);
    expect(raw((i) => i >= 100 && i < 140 ? 70 : wave(i)), isNull);
    expect(raw((i) => i == 150 ? null : wave(i)), isNull);
    expect(raw((i) => i == 150 ? -999 : wave(i)), isNotNull);
    // A time that goes back is in neither mean.
    final back = audit(300, wave, at: (i) => s(i == 150 ? 20 : i));
    final shown = partOf(back, null, null);
    expect(shown.series.faults.single.reason, Reason.timeBackwards);
    expect(shown.raw, isNull);
  });

  testWidgets('a mark is hollow when its value still counts', (t) async {
    // How many shapes are filled with the color of the background.
    Future<int> hollow(LeaveOut leaveOut) async {
      final a = Audit.of([
        for (var i = 0; i < 300; i++) (s(i), i == 150 ? 500 : wave(i)),
      ], leaveOut: leaveOut);
      await t.pumpWidget(page(VouchedChart(a)));
      final behind = painter(t).plan.look.behind;
      var n = 0;
      expect(
        drawing,
        paints..everything((call, args) {
          if (call == #drawPath) {
            final p = args[1] as Paint;
            if (p.style == PaintingStyle.fill &&
                p.color.toARGB32() == behind.toARGB32()) {
              n++;
            }
          }
          return true;
        }),
      );
      return n;
    }

    expect(await hollow(LeaveOut.sure), 0);
    expect(await hollow(LeaveOut.nothing), 1);
  });

  testWidgets('a name stays against its mark', (t) async {
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final scale in [1.0, 2.0]) {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      for (final i in [0, 150, 299]) {
        for (final v in [null, double.infinity, 500.0, -500.0]) {
          final a = Audit.of([
            for (var k = 0; k < 300; k++) (s(k), k == i ? v : wave(k)),
          ]);
          await t.pumpWidget(page(VouchedChart(a, unit: 'V')));
          final plan = painter(t).plan, mark = plan.places.single;
          final name = [
            for (final w in plan.written)
              if (w.halo != null) w.at & w.words.size,
          ].reduce((a, b) => a.expandToInclude(b));
          final dx = math.max(name.left - mark.left, mark.left - name.right);
          final dy = math.max(name.top - mark.y!, mark.y! - name.bottom);
          // In its row or in its column, at the usual distance.
          final why = '$v at $i, text x$scale';
          expect(math.min(dx, dy), lessThan(0.01), reason: why);
          expect(math.max(dx, dy), lessThan(17), reason: why);
        }
      }
    }
  });
}

class _MyWords extends VouchedEnglish {
  const _MyWords();

  @override
  String get mean => 'Average';

  @override
  TextDirection get direction => TextDirection.rtl;
}
