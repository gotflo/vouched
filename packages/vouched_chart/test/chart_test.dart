import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vouched_chart/src/painter.dart';
import 'package:vouched_chart/vouched_chart.dart';

import 'signals.dart';

const fr = VouchedLabels.fr();

Widget page(
  Widget child, {
  double scale = 1,
  bool dark = false,
  bool still = false,
}) => MaterialApp(
  theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: still),
    child: app!,
  ),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void screen(WidgetTester t, double width, [double height = 1600]) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, height);
  addTearDown(t.view.reset);
}

final greenhouseAudit = Audit.of(greenhouse(), source: 'Greenhouse');

Finder get drawing => find.descendant(
  of: find.byType(VouchedChart),
  matching: find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is PlanPainter,
  ),
);

/// Where a sample of the greenhouse stands, on a screen of 1000 by 1600.
Offset at(WidgetTester t, int i, {double down = 0.5}) {
  final box = t.getRect(drawing);
  const left = 30, right = 6;
  return Offset(
    box.left + left + (box.width - left - right) * i / 431,
    box.top + box.height * down,
  );
}

void main() {
  group('fits', () {
    final longName = 'Thermometer of the second greenhouse, north side, ' * 4;
    final audits = {
      'greenhouse': greenhouseAudit,
      'long name': Audit.of(greenhouse(), source: longName),
      'no space': Audit.of(greenhouse(), source: 'x' * 300),
      'many faults': Audit.of(long(3000, faults: 40)),
      'clean': Audit.of(long(3000)),
    };
    for (final width in [240.0, 320.0, 375.0, 430.0, 768.0, 1024.0, 1440.0]) {
      testWidgets('$width wide', (t) async {
        screen(t, width, 4000);
        for (final MapEntry(key: name, value: audit) in audits.entries) {
          for (final labels in const [VouchedLabels.en(), fr]) {
            for (final scale in [1.0, 2.0, 3.2]) {
              await t.pumpWidget(
                page(
                  Column(
                    children: [
                      VouchedChart(
                        audit,
                        unit: 'µmol/m²/s',
                        labels: labels,
                        utc: true,
                      ),
                      VouchedRibbon(audit, unit: 'µmol/m²/s', labels: labels),
                    ],
                  ),
                  scale: scale,
                  dark: scale == 2,
                ),
              );
              expect(t.takeException(), isNull, reason: '$name $scale');
            }
          }
        }
      });
    }
  });

  group('survives', () {
    final t0 = start;
    DateTime s(int i) => t0.add(Duration(seconds: i));
    List<Sample> of(List<double?> v) => [
      for (final (i, x) in v.indexed) (s(i), x),
    ];
    final cases = <String, List<Sample>>{
      'nothing': [],
      'one sample': of([3]),
      'one absence': of([null]),
      'two samples': of([3, 4]),
      'all at once': [for (var i = 0; i < 50; i++) (t0, i.toDouble())],
      'only absences': of(List.filled(200, null)),
      'only NaN': of(List.filled(200, double.nan)),
      'only infinite': of([
        for (var i = 0; i < 200; i++)
          i.isEven ? double.infinity : double.negativeInfinity,
      ]),
      'constant': of(List.filled(500, 21)),
      'zero': of(List.filled(500, 0)),
      'only codes': of(List.filled(500, -999)),
      'huge': of([for (var i = 0; i < 500; i++) (i.isEven ? 1 : -1) * 1.7e308]),
      'tiny': of([for (var i = 0; i < 500; i++) (i % 7) * 1e-300]),
      'far from zero': of([for (var i = 0; i < 500; i++) 1e12 + i % 5]),
      'half infinite': of([
        for (var i = 0; i < 500; i++) i % 50 == 0 ? double.infinity : i % 9,
      ]),
      'backwards': [
        for (var i = 0; i < 500; i++)
          (s(i % 100 == 50 ? i - 30 : i), (i % 9).toDouble()),
      ],
      'repeated times': [
        for (var i = 0; i < 500; i++) (s(i ~/ 2 * 2), (i % 9).toDouble()),
      ],
      'centuries': [
        for (var i = 0; i < 300; i++)
          (DateTime.utc(1000 + 3 * i), (i % 9).toDouble()),
      ],
      'microseconds': [
        for (var i = 0; i < 300; i++)
          (t0.add(Duration(microseconds: i)), (i % 9).toDouble()),
      ],
      'a gap of years': [
        for (var i = 0; i < 300; i++)
          (
            i < 150 ? s(i) : DateTime.utc(2060).add(Duration(seconds: i)),
            (i % 9).toDouble(),
          ),
      ],
      'half absent': of([
        for (var i = 0; i < 600; i++) i % 100 < 50 ? null : (i % 9).toDouble(),
      ]),
    };
    for (final MapEntry(key: name, value: samples) in cases.entries) {
      testWidgets(name, (t) async {
        for (final width in [320.0, 1000.0]) {
          screen(t, width);
          for (final audit in [
            Audit.of(samples),
            Audit.of(samples, min: 1, max: 5),
          ]) {
            for (final trace in VouchedTrace.values) {
              await t.pumpWidget(
                page(
                  Column(
                    children: [
                      VouchedChart(
                        audit,
                        style: VouchedStyle(trace: trace),
                        labels: fr,
                      ),
                      VouchedRibbon(audit),
                    ],
                  ),
                ),
              );
              await t.pumpAndSettle();
              expect(t.takeException(), isNull);
            }
            if (samples.isEmpty) continue;
            // Under the pointer, everywhere, then from fault to fault.
            final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
            await mouse.addPointer(location: Offset.zero);
            final box = t.getRect(drawing);
            for (var x = 0.0; x <= box.width; x += box.width / 12) {
              await mouse.moveTo(box.topLeft + Offset(x, 60));
              await t.pump();
            }
            await mouse.removePointer();
            await t.sendKeyEvent(LogicalKeyboardKey.tab);
            for (var i = 0; i < 4; i++) {
              await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
              await t.pump();
            }
            expect(t.takeException(), isNull);
            await t.pumpWidget(const SizedBox());
          }
        }
      });
    }
  });

  testWidgets('a tap tells why, and a second one closes', (t) async {
    screen(t, 1000);
    final said = <Fault?>[];
    await t.pumpWidget(
      page(
        VouchedChart(
          greenhouseAudit,
          unit: '°C',
          utc: true,
          onSelected: said.add,
        ),
      ),
    );
    expect(find.text('Tap a fault to know why'), findsOneWidget);
    await t.tapAt(at(t, 250));
    await t.pumpAndSettle();
    expect(find.text('Stuck value, Tue May 5, 14:20'), findsOneWidget);
    expect(
      find.textContaining('These 36 samples still count in the mean.'),
      findsOneWidget,
    );
    expect(said.single!.reason, Reason.stuck);
    await t.tapAt(at(t, 250));
    await t.pumpAndSettle();
    expect(find.text('Tap a fault to know why'), findsOneWidget);
    expect(said, hasLength(2));
    expect(said.last, isNull);
  });

  testWidgets('the arrows go from fault to fault', (t) async {
    screen(t, 1000);
    final said = <Reason?>[];
    await t.pumpWidget(
      page(
        VouchedChart(greenhouseAudit, onSelected: (f) => said.add(f?.reason)),
      ),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    final faults = greenhouseAudit.episodes.map((e) => e.reason).toList();
    for (var i = 0; i < faults.length + 2; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
    }
    expect(said, faults);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(said.last, faults[faults.length - 2]);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(said.last, isNull);
  });

  testWidgets('the chart holds the same faults as the audit', (t) async {
    screen(t, 1000);
    for (final audit in [greenhouseAudit, Audit.of(long(4000, faults: 30))]) {
      final seen = <Fault>[];
      await t.pumpWidget(
        page(VouchedChart(audit, onSelected: (f) => seen.add(f!))),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      for (var i = 0; i < audit.episodes.length; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pump();
      }
      expect(
        [for (final f in seen) (f.reason, f.from, f.to, f.count)],
        [for (final e in audit.episodes) (e.reason, e.from, e.to, e.count)],
      );
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the numbers are those of the audit', (t) async {
    screen(t, 1000);
    await t.pumpWidget(page(VouchedChart(greenhouseAudit, unit: '°C')));
    final s = greenhouseAudit.summary();
    expect(
      find.text('${s.mean.value!.toStringAsFixed(1)}\u00a0°C'),
      findsOneWidget,
    );
    expect(
      find.text('${(s.coverage * 100).round()}% of the time really measured'),
      findsOneWidget,
    );
    final all = [for (final (_, v) in greenhouse()) v!];
    final raw = all.reduce((a, b) => a + b) / all.length;
    expect(find.text('raw: ${raw.toStringAsFixed(1)}\u00a0°C'), findsOneWidget);
  });

  testWidgets('a part has its own mean', (t) async {
    screen(t, 1000);
    final from = start.add(const Duration(hours: 1)),
        to = start.add(const Duration(hours: 7));
    await t.pumpWidget(page(VouchedChart(greenhouseAudit, from: from, to: to)));
    final s = greenhouseAudit.summary(from: from, to: to);
    expect(find.text(s.mean.value!.toStringAsFixed(1)), findsOneWidget);
    expect(find.text('No fault found'), findsOneWidget);
  });

  testWidgets('too little measured says so, instead of a mean', (t) async {
    screen(t, 1000);
    final audit = Audit.of([
      for (var i = 0; i < 300; i++)
        if (i < 60 || i > 280) (start.add(Duration(minutes: i)), i % 7),
    ]);
    expect(audit.summary().mean.value, isNull);
    await t.pumpWidget(page(VouchedChart(audit)));
    expect(find.text('Too little measured'), findsOneWidget);
  });

  testWidgets('each part can be hidden', (t) async {
    screen(t, 1000);
    for (final part in VouchedPart.values) {
      await t.pumpWidget(page(VouchedChart(greenhouseAudit, hide: {part})));
      expect(t.takeException(), isNull);
      expect(
        find.text('Mean, doubtful values included'),
        part == VouchedPart.mean ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Tap a fault to know why'),
        part == VouchedPart.details ? findsNothing : findsOneWidget,
      );
    }
    await t.pumpWidget(
      page(VouchedChart(greenhouseAudit, hide: VouchedPart.values.toSet())),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('another series starts afresh', (t) async {
    screen(t, 1000);
    await t.pumpWidget(page(VouchedChart(greenhouseAudit)));
    await t.tapAt(at(t, 250));
    await t.pumpAndSettle();
    await t.pumpWidget(page(VouchedChart(Audit.of(long(500), source: 'Pump'))));
    await t.pumpAndSettle();
    expect(find.text('Pump'), findsOneWidget);
    expect(find.text('No fault found'), findsOneWidget);
  });

  testWidgets('a chosen fault stays chosen in another language', (t) async {
    screen(t, 1000);
    final name = ValueNotifier(false);
    await t.pumpWidget(
      ValueListenableBuilder(
        valueListenable: name,
        builder: (context, other, _) => page(
          VouchedChart(
            greenhouseAudit,
            labels: other ? fr : const VouchedLabels.en(),
            title: other ? 'Serre' : null,
          ),
          dark: other,
        ),
      ),
    );
    await t.tapAt(at(t, 250));
    await t.pumpAndSettle();
    expect(find.textContaining('Stuck value, '), findsOneWidget);
    name.value = true;
    await t.pumpAndSettle();
    expect(find.textContaining('Valeur figée, '), findsOneWidget);
  });

  testWidgets('a chosen fault is still there when one scrolls back', (t) async {
    screen(t, 1000, 700);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: scroll,
            children: [
              VouchedChart(greenhouseAudit),
              for (var i = 0; i < 20; i++) const SizedBox(height: 300),
            ],
          ),
        ),
      ),
    );
    await t.tapAt(at(t, 250));
    await t.pumpAndSettle();
    scroll.jumpTo(4000);
    await t.pumpAndSettle();
    scroll.jumpTo(0);
    await t.pumpAndSettle();
    expect(find.textContaining('Stuck value, '), findsOneWidget);
  });

  testWidgets('it can stand in a row, or scroll sideways', (t) async {
    screen(t, 1000);
    await t.pumpWidget(
      page(
        Row(
          children: [
            Expanded(child: VouchedChart(greenhouseAudit)),
            Expanded(child: VouchedRibbon(greenhouseAudit)),
          ],
        ),
      ),
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(
      page(
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: VouchedChart(greenhouseAudit),
        ),
      ),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('a finger can still scroll the page over it', (t) async {
    screen(t, 400, 500);
    await t.pumpWidget(
      page(
        Column(
          children: [
            VouchedChart(greenhouseAudit),
            const SizedBox(height: 900),
          ],
        ),
      ),
    );
    final before = t.getTopLeft(drawing).dy;
    await t.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await t.pumpAndSettle();
    expect(t.getTopLeft(drawing).dy, lessThan(before - 100));
  });

  testWidgets('a screen reader hears the faults and goes through them', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    screen(t, 375);
    await t.pumpWidget(
      page(VouchedChart(greenhouseAudit, unit: '°C', utc: true)),
    );
    final node = t.getSemantics(drawing);
    expect(node.label, 'Greenhouse');
    expect(node.value, startsWith('Spike: '));
    expect(node.value, contains('Gap: 1'));
    // The reason is heard at once, and only once.
    final next = node.increasedValue;
    expect(next, matches(RegExp(r'^Spike, .*\. 34\.6.°C, .*mean\.$')));
    t.semantics.increase(find.semantics.byValue(RegExp('^Spike: ')));
    await t.pumpAndSettle();
    expect(t.getSemantics(drawing).value, next);
    expect(
      t.getSemantics(find.textContaining('Spike, ')),
      containsSemantics(isLiveRegion: false),
    );
    await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('with one fault, a screen reader goes to it and back', (t) async {
    final handle = t.ensureSemantics();
    screen(t, 1000);
    await t.pumpWidget(page(VouchedChart(Audit.of(long(300, faults: 1)))));
    expect(
      t.getSemantics(drawing),
      containsSemantics(isSlider: true, isImage: false, value: 'Spike: 1'),
    );
    t.semantics.increase(find.semantics.byValue('Spike: 1'));
    await t.pumpAndSettle();
    final reason = t.getSemantics(drawing).value;
    expect(reason, startsWith('Spike, '));
    t.semantics.decrease(find.semantics.byValue(reason));
    await t.pumpAndSettle();
    expect(t.getSemantics(drawing).value, 'Spike: 1');
    handle.dispose();
  });

  testWidgets('Escape gives up the fault, then closes the dialog', (t) async {
    screen(t, 1000);
    await t.pumpWidget(page(const Text('Page')));
    unawaited(
      showDialog<void>(
        context: t.element(find.text('Page')),
        builder: (_) => Dialog(child: VouchedChart(greenhouseAudit)),
      ),
    );
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(find.textContaining('Spike, '), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Tap a fault to know why'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(VouchedChart), findsNothing);
  });

  testWidgets('a screen reader never hears the fault that leaves', (t) async {
    final handle = t.ensureSemantics();
    screen(t, 375);
    await t.pumpWidget(
      page(VouchedChart(greenhouseAudit, unit: '°C', utc: true)),
    );
    final first = find.semantics.byLabel(RegExp('^1, '));
    final spoken = find.semantics.byLabel(RegExp('^Spike, '));
    t.semantics.tap(first);
    await t.pumpAndSettle();
    expect(spoken, findsOne);
    expect(
      t.getSemantics(find.textContaining('Spike, ')),
      containsSemantics(isLiveRegion: true),
    );
    // The same tap takes the choice back, while the panel still fades.
    t.semantics.tap(first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(spoken, findsNothing);
    await t.pumpAndSettle();
    expect(spoken, findsNothing);
    handle.dispose();
  });

  testWidgets('nothing moves when the phone asks for calm', (t) async {
    screen(t, 1000);
    await t.pumpWidget(page(VouchedChart(greenhouseAudit), still: true));
    await t.tapAt(at(t, 250));
    await t.pump();
    await t.pump();
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('the style of the theme reaches every chart', (t) async {
    screen(t, 1000);
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [VouchedStyle(fontSize: 19)]),
        home: Scaffold(body: VouchedChart(greenhouseAudit)),
      ),
    );
    final text = t.widget<Text>(find.text('Mean, doubtful values included'));
    expect(text.style!.fontSize, 19);
  });
}
