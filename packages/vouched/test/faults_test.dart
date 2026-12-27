import 'dart:math';

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

const second = Duration(seconds: 1);
final start = Signal.start;

void main() {
  group('a stuck sensor', () {
    test('is found when the signal normally moves', () {
      for (final make in [heartRate, vibration, power, temperature]) {
        final s = make(6000).stuck(3000, 400);
        final a = Audit.of(s.samples);
        final e = a.episodes.where((e) => e.reason == Reason.stuck);
        expect(e, hasLength(1), reason: s.name);
        expect(e.single.count, greaterThanOrEqualTo(400), reason: s.name);
        expect(e.single.to, s.at(3399), reason: s.name);
      }
    });

    test('is not invented when the signal rests for long', () {
      final v = [
        for (var i = 0; i < 5000; i++) (i ~/ 200) % 2 == 0 ? 21.0 : 21.5,
      ];
      final a = Audit.of(Signal('', second, v).samples);
      expect(a.counts, isEmpty);
    });

    test('a value that never changes is a question, not a verdict', () {
      final a = Audit.of(Signal('', second, List.filled(500, 4.0)).samples);
      expect(a.counts, isEmpty);
      expect(a.rules.questions.single.text, contains('always 4'));
    });
  });

  group('codes that mean nothing', () {
    test('a code that no list knows is doubted and asked about', () {
      final outages = {
        for (final (from, to) in [(200, 203), (500, 540), (900, 901)])
          for (var i = from; i < to; i++) i,
      };
      final s = temperature(1500);
      final audit = Audit.of([
        for (final (i, (t, v)) in s.samples.indexed)
          (t, outages.contains(i) ? -200 : v),
      ]);
      for (final i in outages) {
        expect(audit[i].reasons, contains(Reason.maybePlaceholder));
      }
      expect(audit.summary().min.value, greaterThan(0));
      expect(
        audit.rules.questions.map((q) => q.text).join(),
        contains('-200 appears ${outages.length} times'),
      );
    });

    test('a device that says 0 when it is off is asked about, not doubted', () {
      final audit = Audit.of([
        for (var i = 0; i < 600; i++)
          (
            DateTime.utc(2026).add(Duration(minutes: i)),
            i % 60 < 20 ? 0 : 1500 + (i * 7) % 11 / 2,
          ),
      ]);
      expect(audit.counts, isNot(contains(Reason.maybePlaceholder)));
      expect(audit.rules.questions.map((q) => q.about), contains('zero'));
    });

    test('are recognised when they stand far from the rest', () {
      final v = <double?>[...temperature(2000).values];
      for (var i = 50; i < 2000; i += 100) {
        v[i] = -999;
      }
      v[77] = -127;
      final a = Audit.of(Signal('', second, v).samples);
      expect(a.rules.placeholders, {-999.0, -127.0});
      expect(a[50].value, isNull);
      expect(a[50].raw, -999);
      expect(a[50].reasons, [Reason.placeholder]);
      expect(a.summary().min.value, greaterThan(15));
      expect(a.counts[Reason.spike] ?? 0, lessThan(4));
    });

    test('are left alone when the signal goes there', () {
      final v = <double?>[for (var i = 0; i < 3000; i++) (i % 2000) * 1.0];
      final a = Audit.of(Signal('', second, v).samples);
      expect(a.rules.placeholders, isEmpty);
    });

    test('a lonely zero is asked about, never refused', () {
      final v = <double?>[...heartRate(2000).values];
      v[500] = v[501] = v[502] = 0;
      final s = Signal('', second, v);
      final a = Audit.of(s.samples);
      expect(a[500].value, 0);
      expect(a.rules.questions.single.about, 'zero');
      expect('${a.rules.questions.single}', startsWith('0 appears 3 times'));
      final b = Audit.of(s.samples, placeholders: {0});
      expect(b[500].value, isNull);
      expect(b.rules.questions, isEmpty);
    });
  });

  group('time', () {
    test('a silence is a gap once it is longer than usual', () {
      final s = [
        for (var i = 0; i < 300; i++)
          if (i < 100 || i > 160) (start.add(second * i), 50.0 + i % 5),
      ];
      final a = Audit.of(s);
      final gap = a.episodes.single;
      expect(gap.reason, isNull);
      expect(gap.length, const Duration(seconds: 62));
      expect(a.summary().coverage, closeTo(239 / 300, 1e-9));
    });

    test('an irregular signal keeps its own idea of a gap', () {
      final r = Random(4);
      var t = start;
      final s = [
        for (var i = 0; i < 1000; i++)
          () {
            // Between one second and one minute, with no fixed rhythm.
            t = t.add(second * pow(60, r.nextDouble()).round());
            return (t, 10.0 + r.nextInt(5));
          }(),
      ];
      final a = Audit.of(s);
      expect(a.rules.gap!.inSeconds, greaterThan(100));
      expect(a.episodes.where((e) => e.reason == null), isEmpty);
    });

    test('a value from the past is refused, a clock set back is accepted', () {
      final s = [
        for (var i = 0; i < 100; i++) (start.add(second * i), 5.0 + i % 3),
        (start.add(second * 40), 6.0),
        for (var i = 100; i < 200; i++) (start.add(second * i), 5.0 + i % 3),
        // The device restarts an hour earlier.
        for (var i = 0; i < 100; i++)
          (start.add(second * (i - 3600)), 5.0 + i % 3),
      ];
      final a = Audit.of(s);
      expect(a[100].reasons, [Reason.timeBackwards]);
      expect(a.counts[Reason.timeBackwards], 6);
      expect(a[a.length - 1].isGood, isTrue);
    });

    test('a repeated time is suspect, unless times are only rounded', () {
      final one = [
        for (var i = 0; i < 100; i++) (start.add(second * i), 5.0 + i % 3),
      ]..insert(50, (start.add(second * 49), 9.0));
      expect(Audit.of(one)[50].reasons, [Reason.timeRepeated]);

      // Ten samples a second, dated to the second.
      final fast = [
        for (var i = 0; i < 1000; i++)
          (start.add(second * (i ~/ 10)), 5.0 + i % 3),
      ];
      final a = Audit.of(fast);
      expect(a.rules.sharedTimes, isTrue);
      expect(a.rules.cadence, const Duration(milliseconds: 100));
      expect(a.counts, isEmpty);
      expect(a.summary().coverage, greaterThan(0.99));
      expect(a.summary().mean.value, closeTo(6, 0.01));
    });

    test('the newest first is put back in order', () {
      final s = heartRate(500).samples;
      final a = Audit.of(s.reversed), b = Audit.of(s);
      expect(a.reversed, isTrue);
      expect(a.qartod, b.qartod);
      expect(a[0].time, s.first.$1);
    });

    test('the end of summer time is a question', () {
      final s = [
        for (var i = 0; i < 300; i++)
          (start.add(Duration(minutes: i < 120 ? i : i - 60)), 5.0 + i % 3),
      ];
      expect(Audit.of(s).rules.questions.single.about, 'summer_time');
    });
  });

  test('the declared range refuses, and the raw value stays', () {
    final v = <double?>[...heartRate(500).values];
    v[40] = 270;
    final a = Audit.of(
      Signal('', second, v).samples,
      min: 20,
      max: 250,
      source: 'strap',
    );
    expect(a[40].value, isNull);
    expect(a[40].raw, 270);
    expect(a[40].reasons, [Reason.outOfRange]);
    expect('${a[40]}', 'nothing from strap: refused (out of range)');
  });

  test('nothing, infinity and too few samples', () {
    final v = <double?>[1, null, double.infinity, double.nan, 2];
    final a = Audit.of(Signal('', second, v).samples);
    expect(a.rules.learned, isFalse);
    expect(
      [for (final r in a.readings) r.quality.name],
      ['unchecked', 'refused', 'refused', 'refused', 'unchecked'],
    );
    expect(a.qartod, [2, 9, 4, 9, 2]);
    expect(Audit.of(const []).report(), 'No sample.');
    expect(Audit.of(const []).toJson()['samples'], 0);
  });
}
