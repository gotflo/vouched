import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vouched_chart/src/look.dart';
import 'package:vouched_chart/src/marks.dart';
import 'package:vouched_chart/src/numbers.dart';
import 'package:vouched_chart/vouched_chart.dart';

void main() {
  final chance = math.Random(7);

  test('marks of values are round, in order, and told apart', () {
    for (var n = 0; n < 20000; n++) {
      final low =
          (chance.nextDouble() - 0.5) * math.pow(10, chance.nextInt(12) - 4);
      final span =
          chance.nextDouble() * math.pow(10, chance.nextInt(12) - 5) + 1e-6;
      final marks = roundMarks(low, low + span, 3 + chance.nextInt(8));
      final said = {
        for (final v in marks.at) v.toStringAsFixed(marks.decimals),
      };
      // One plain check per case: there are hundreds of thousands of them.
      var right =
          marks.at.isNotEmpty &&
          marks.at.length <= 26 &&
          said.length == marks.at.length;
      for (final (i, v) in marks.at.indexed) {
        right &= v >= low - span * 1e-6 && v <= low + span * (1 + 1e-6);
        right &= i == 0 || v > marks.at[i - 1];
      }
      if (!right) fail('$low $span ${marks.at}');
    }
    expect(roundMarks(1, 1, 5).at, isEmpty);
    expect(roundMarks(double.nan, 1, 5).at, isEmpty);
  });

  test('marks of time are in order, inside, and never too many', () {
    for (var n = 0; n < 4000; n++) {
      final start = chance.nextInt(1 << 31) * 1000000;
      final span = (math.pow(10, 3 + chance.nextDouble() * 12)).toInt();
      final most = 1 + chance.nextInt(20);
      for (final utc in [true, false]) {
        final marks = timeMarks(start, start + span, most, utc: utc);
        var right = marks.at.length <= most + 2;
        var before = start - 1.0;
        for (final (_, at) in marks.at) {
          right &= at >= start && at <= start + span && at > before;
          before = at;
        }
        if (!right) fail('$start $span $most ${marks.at}');
      }
    }
  });

  test('the day the clocks change is as quick as any other', () {
    // Every half hour of a whole year, whatever the time zone of the machine.
    final slow = Stopwatch()..start();
    for (var i = 0; i < 366 * 48; i++) {
      final from = DateTime.utc(
        2026,
      ).add(Duration(minutes: 30 * i, seconds: 7));
      final a = from.microsecondsSinceEpoch;
      final marks = timeMarks(a, a + 200000, 12, utc: false);
      if (marks.at.length != 11) fail('$from ${marks.at.length}');
    }
    expect(slow.elapsed, lessThan(const Duration(seconds: 20)));
  });

  test('a day starts at midnight, and its name stands in the middle', () {
    final a = DateTime.utc(2026, 5, 4).microsecondsSinceEpoch;
    final marks = timeMarks(
      a,
      a + 3 * Duration.microsecondsPerDay,
      4,
      utc: true,
    );
    expect(marks.step, const Duration(days: 1));
    expect(marks.at.map((m) => m.$1.day), [4, 5, 6]);
    expect(marks.at.first.$2, a + Duration.microsecondsPerDay / 2);
  });

  test('numbers are written as each language does', () {
    const en = VouchedLabels.en(), fr = VouchedLabels.fr();
    expect(en.number(1234567.891, 1), '1,234,567.9');
    expect(fr.number(1234567.891, 1), '1\u00a0234\u00a0567,9');
    expect(en.number(-0.04, 1), '0.0');
    expect(en.number(-999, 0), '-999');
    expect(en.number(double.nan, 1), '');
    expect(fr.percent(0.997), '99,7\u00a0%');
    expect(en.percent(1), '100%');
    expect(en.percent(0.99999), '99.9%');
    expect(en.percent(0.0001), '0.1%');
    expect(en.percent(0), '0%');
    expect(en.percent(0.843), '84%');
    expect(fr.span(const Duration(hours: 5, minutes: 6)), '5,1\u00a0h');
    expect(en.span(const Duration(minutes: 10)), '10\u00a0min');
    expect(en.span(const Duration(milliseconds: 8)), '8\u00a0ms');
    expect(fr.clock(DateTime.utc(2026, 5, 4, 18)), '18\u00a0h');
    expect(fr.clock(DateTime.utc(2026, 5, 4, 18, 5)), '18\u00a0h\u00a005');
    expect(usefulDecimals([21.5, 22], 4), 1);
    expect(usefulDecimals([0.1 + 0.2], 1), 1);
    expect(usefulDecimals([1 / 3], 100), 0);
  });

  test('every fault has a short name and a plain explanation', () {
    final strange = RegExp(
      '[\u2013\u2014\u2026\u2019\u2190-\u21ff\u00d7\u2212\u2713\u00b7|]',
    );
    final at = DateTime.utc(2026, 5, 4);
    for (final labels in const [VouchedLabels.en(), VouchedLabels.fr()]) {
      for (final rules in [
        Rules(),
        Rules(min: -20, max: 50),
        Rules(min: 0),
        Rules(max: 9.5),
      ]) {
        for (final reason in <Reason?>[null, ...Reason.values]) {
          for (final count in [1, 2, 4000]) {
            final name = labels.fault(reason);
            expect(name.length, inInclusiveRange(3, 24));
            final text = labels.explain(
              Fault(
                reason: reason,
                from: at,
                to: at.add(const Duration(hours: 5)),
                count: count,
                value: 3,
                leftOut: count != 2,
              ),
              '3 V',
              rules,
            );
            if (reason == Reason.learning || reason == Reason.lowCoverage) {
              continue;
            }
            expect(text, endsWith('.'));
            expect(text.length, lessThan(150), reason: text);
            expect('$name $text', isNot(contains(strange)));
          }
        }
      }
    }
  });

  test('a fault says if it counts in the mean', () {
    String said(VouchedLabels labels, {required bool leftOut}) =>
        labels.explain(
          Fault(
            reason: Reason.spike,
            from: DateTime.utc(2026),
            to: DateTime.utc(2026),
            count: 1,
            leftOut: leftOut,
          ),
          '3 V',
          Rules(),
        );
    const en = VouchedLabels.en(), fr = VouchedLabels.fr();
    expect(
      said(en, leftOut: true),
      endsWith('This sample is left out of the mean.'),
    );
    expect(
      said(en, leftOut: false),
      endsWith('This sample still counts in the mean.'),
    );
    expect(
      said(fr, leftOut: true),
      endsWith('Cette mesure est écartée de la moyenne.'),
    );
    expect(
      said(fr, leftOut: false),
      endsWith('Cette mesure compte encore dans la moyenne.'),
    );
  });

  test('a name can be yours', () {
    const mine = VouchedLabels.fr(spike: 'Pic', gap: 'Silence');
    expect(mine.fault(Reason.spike), 'Pic');
    expect(mine.fault(null), 'Silence');
    expect(mine.fault(Reason.stuck), 'Valeur figée');
  });

  test('a style adds up, compares, and blends', () {
    const a = VouchedStyle(
      line: Color(0xFF112233),
      fontSize: 12,
      trace: VouchedTrace.dots,
    );
    const b = VouchedStyle(line: Color(0xFF445566), radius: 4, border: false);
    final both = a.merge(b);
    expect(both.line, b.line);
    expect(both.fontSize, 12);
    expect(both.radius, 4);
    expect(both.border, false);
    expect(a.merge(null), a);
    expect(a.copyWith(), a);
    expect(a.copyWith().hashCode, a.hashCode);
    expect(a == b, isFalse);
    expect(a.lerp(b, 0), isNot(b));
    expect(a.lerp(b, 1).line, b.line);
    expect(a.lerp(null, 0.5), a);
  });

  testWidgets('any color stays readable on any background', (t) async {
    late BuildContext context;
    await t.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    Color any() => Color(0xFF000000 | chance.nextInt(1 << 24));
    for (var n = 0; n < 1500; n++) {
      final style = VouchedStyle(
        background: any(),
        text: any(),
        line: any(),
        spike: any(), //
        stuck: any(),
        gap: any(),
        placeholder: any(),
      );
      final look = Look.of(context, style);
      expect(contrast(look.text, look.behind), greaterThanOrEqualTo(4.5));
      expect(contrast(look.soft, look.behind), greaterThanOrEqualTo(4.5));
      expect(contrast(look.line, look.behind), greaterThanOrEqualTo(3));
      for (final c in look.shapes.values) {
        expect(contrast(c, look.behind), greaterThanOrEqualTo(3));
      }
      for (final c in look.words.values) {
        expect(contrast(c, look.behind), greaterThanOrEqualTo(4.5));
      }
    }
    final pale = Look.of(
      context,
      const VouchedStyle(
        background: Color(0xFFFFFFFF),
        line: Color(0xFFFFFFEE),
        keepReadable: false,
      ),
    );
    expect(pale.line, const Color(0xFFFFFFEE));
  });
}
