import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

const second = Duration(seconds: 1);
const minute = Duration(minutes: 1);
final start = DateTime.utc(2026, 3, 1, 8);

List<Sample> every(Duration step, List<double?> values) => [
  for (var i = 0; i < values.length; i++) (start.add(step * i), values[i]),
];

List<double?> steady(int n, double v, [Map<int, double> other = const {}]) => [
  for (var i = 0; i < n; i++) other[i] ?? v,
];

/// A cellar: it moves by day, and stays at 12.3 for three hours each night.
List<Sample> cellar(int days) => every(minute, [
  for (var d = 0; d < days; d++)
    for (var m = 0; m < 1440; m++)
      if (m >= 120 && m < 300)
        12.3
      else
        (123 +
                    6 * sin((m + 1140) % 1440 / 1260 * 2 * pi) +
                    (m * 7 % 3 - 1) * 0.3)
                .round() /
            10,
]);

void main() {
  group('a signal that hardly moves', () {
    test('still shows a code and a spike', () {
      for (final base in [20.0, 0.0, 20.5]) {
        final code = Audit.of(every(second, steady(100, base, {50: -999})));
        expect(code[50].reasons, [Reason.placeholder], reason: '$base');
        final jump = Audit.of(every(second, steady(100, base, {50: 500})));
        expect(jump[50].reasons, [Reason.spike], reason: '$base');
        final both = Audit.of(
          every(second, steady(100, base, {50: 500, 70: -999})),
        );
        expect(both[50].reasons, [Reason.spike]);
        expect(both[70].reasons, [Reason.placeholder]);
      }
    });

    test('with two levels, neither is a spike and the rest is', () {
      final v = [for (var i = 0; i < 400; i++) i ~/ 50 % 2 == 0 ? 19.0 : 25.0];
      v[120] = 40;
      v[210] = 25;
      final a = Audit.of(every(second, v));
      expect(a.counts, {Reason.spike: 1});
      expect(a[120].reasons, [Reason.spike]);
    });

    test('rare pulses of an on and off signal are the signal', () {
      final v = steady(1000, 0, {for (var i = 60; i < 1000; i += 200) i: 1});
      expect(Audit.of(every(second, v)).counts, isEmpty);
    });
  });

  group('a steady value is not a stuck one', () {
    test('a cellar at night keeps its mean', () {
      for (final days in [1, 2, 5]) {
        final a = Audit.of(cellar(days));
        expect(a.counts[Reason.stuck], isNull, reason: '$days days');
        final night = a.summary(
          from: start.add(minute * 120),
          to: start.add(minute * 300),
        );
        expect(night.mean.value, closeTo(12.3, 1e-9));
        expect(night.coverage, 1);
      }
    });

    test('a level that comes back is asked about, not refused', () {
      final v = [
        for (var i = 0; i < 2880; i++)
          if (i % 1440 case final m when m >= 60 && m < 240)
            12.3
          else
            (123 + 15 * sin(i % 1440 / 720 * pi) + (i * 7 % 3 - 1) * 0.6)
                    .round() /
                10,
      ];
      final a = Audit.of(every(minute, v));
      expect(a.counts[Reason.stuck], isNull);
      expect(a.rules.questions.single.about, 'steady');

      // The same signal, frozen once at another value.
      for (var i = 2000; i < 2300; i++) {
        v[i] = v[2000];
      }
      for (var i = 1440; i < 2000; i++) {
        v[i] += 0.1;
      }
      final b = Audit.of(every(minute, v));
      expect(b.counts[Reason.stuck], greaterThanOrEqualTo(300));
    });

    test('dry days are where the rain rests', () {
      final r = Random(3);
      final v = [
        for (var i = 0; i < 288 * 12; i++)
          i > 288 * 4 && i < 288 * 8 || i ~/ 40 % 3 != 0
              ? 0.0
              : r.nextInt(12) * 0.2,
      ];
      final a = Audit.of(every(const Duration(minutes: 5), v));
      expect(a.rules.restsAt, 0);
      expect(a.counts[Reason.stuck], isNull);
    });

    test('a noisy signal that freezes twice is still caught', () {
      final s = vibration(6000).stuck(1000, 300).stuck(4000, 300);
      final a = Audit.of(s.samples);
      expect(a.counts[Reason.stuck], greaterThanOrEqualTo(600));
    });

    test('whole numbers that freeze once are caught', () {
      final r = Random(5);
      final v = [for (var i = 0; i < 2000; i++) 60.0 + r.nextInt(5)];
      v.fillRange(100, 160, 62);
      final a = Audit.of(every(second, v));
      expect(a.counts[Reason.stuck], inInclusiveRange(60, 63));
    });

    test('a stuck run is marked from its first value', () {
      final s = heartRate(3000).stuck(1000, 200);
      final a = Audit.of(s.samples);
      expect(a[1000].reasons, contains(Reason.stuck));
      expect(a[1199].reasons, contains(Reason.stuck));
      expect(a[1201].reasons, isNot(contains(Reason.stuck)));
    });
  });

  group('codes that may be real', () {
    test('999 ppm is asked about, left out, and never lost', () {
      final r = Random(1);
      final v = <double?>[for (var i = 0; i < 500; i++) 400.0 + r.nextInt(50)];
      v[200] = 999;
      final a = Audit.of(every(minute, v));
      expect((a[200].value, a[200].raw), (null, 999));
      expect(a[200].reasons, [Reason.maybePlaceholder]);
      final kept = Audit.of(every(minute, v), leaveOut: LeaveOut.nothing);
      expect(kept[200].value, 999);
      expect(kept.summary().max.value, 999);
      expect(a.rules.questions.single.about, 'code');
      final told = Audit.of(every(minute, v), placeholders: {999});
      expect(told[200].value, isNull);
      expect(told.rules.questions, isEmpty);
    });
  });

  group('samples that share their second', () {
    final a = Audit.of([
      for (var i = 0; i < 6000; i++)
        (start.add(second * (i ~/ 100)), 5.0 + i % 7),
    ]);

    test('fill every window', () {
      for (final size in [second, second * 10, minute]) {
        for (final w in a.windows(size)) {
          expect(w.coverage, closeTo(1, 1e-9), reason: '$size');
          expect(w.mean.value, isNotNull);
        }
      }
      expect(a.summary().coverage, closeTo(1, 1e-9));
      final part = a.summary(
        from: start.add(second * 10),
        to: start.add(second * 20),
      );
      expect(part.coverage, closeTo(1, 1e-9));
    });
  });

  test('a time repeated by mistake takes nothing from its twin', () {
    final s = every(second, [for (var i = 0; i < 60; i++) 5.0 + i % 3])
      ..insert(30, (start.add(second * 29), 9.0));
    final a = Audit.of(s);
    expect(a[30].reasons, [Reason.timeRepeated]);
    expect(a.summary().coverage, closeTo(1, 1e-9));
  });

  test('a clock that was not set does not make millions of windows', () {
    final s = [
      for (var i = 0; i < 40; i++)
        (DateTime.utc(1970).add(second * i), 5.0 + i % 3),
      ...every(second, [for (var i = 0; i < 600; i++) 5.0 + i % 3]),
    ];
    final a = Audit.of(s);
    expect(a.windows(minute), hasLength(11));
    expect(a.rules.questions.single.about, 'clock');
  });

  test('windows smaller than the rhythm are all there', () {
    final a = Audit.of(
      every(minute, [for (var i = 0; i < 60; i++) 5.0 + i % 3]),
    );
    final w = a.windows(const Duration(seconds: 20)).toList();
    expect(w.length, greaterThanOrEqualTo(59 * 3 + 1));
    expect(w.every((x) => x.mean.value != null), isTrue);
  });

  test('two mixed sensors and an hour lost are questions', () {
    final mixed = [
      for (var i = 0; i < 400; i++) (i.isEven ? 20.0 : 1000.0) + i % 5,
    ];
    expect(
      Audit.of(every(second, mixed)).rules.questions.single.about,
      'two_sensors',
    );
    final spring = [
      for (var i = 0; i < 300; i++)
        (start.add(minute * (i < 120 ? i : i + 60)), 5.0 + i % 3),
    ];
    expect(Audit.of(spring).rules.questions.single.about, 'summer_time');
  });

  test('samples in disorder and a wind vane are questions', () {
    final r = Random(4);
    final mixed = every(second, [for (var i = 0; i < 100; i++) 5.0 + i % 3])
      ..shuffle(r);
    final asked = Audit.of(mixed).rules.questions.map((q) => q.about);
    expect(asked, contains('order'));
    // Around north, 358 and 2 take turns.
    final vane = [
      for (var i = 0; i < 3000; i++) (360 + 8 * (r.nextDouble() - 0.5)) % 360,
    ];
    expect(
      Audit.of(every(second, vane)).rules.questions.single.about,
      'direction',
    );
  });

  test('the first and the last date there is do not overflow', () {
    DateTime at(int us) => DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);
    const edge = 8640000000000000000, s = 1000000;
    final a = Audit.of([
      for (var i = 0; i < 100; i++) (at(i * s - edge), 5.0 + i % 3),
      for (var i = 0; i < 100; i++) (at(edge - (100 - i) * s), 5.0 + i % 3),
    ]);
    final gap = a.episodes.single;
    expect(gap.isGap, isTrue);
    expect(gap.length, greaterThan(const Duration(days: 100000000)));
    expect(a.summary().coverage, inExclusiveRange(0, 1e-9));
    expect(a.report(), contains('under 0.1% of the time'));
    expect(a.report(), isNot(contains('-')));
    expect(a.windows(minute), hasLength(4));
    expect(a.windows(minute).last.to, at(edge));
  });

  test('the report never boasts of a check that sees little', () {
    final v = [for (var i = 0; i < 600; i++) 10 * sin(i * pi / 3 + 0.3)];
    final a = Audit.of(every(second, v));
    expect(a.report(), contains('smaller jumps stay unseen'));
    expect(
      Audit.of(every(second, steady(60, 20, {9: 21}))).report(),
      isNot(contains('within 0 deviations')),
    );
  });

  group('a summary', () {
    Reading at(int s, double v, [String? source]) =>
        Reading(time: start.add(second * s), value: v, source: source);

    test('does not depend on the order of its readings', () {
      final all = [
        for (var i = 0; i < 50; i++) at(2 * i, i * 1.0, 'a'),
        for (var i = 0; i < 50; i++) at(2 * i + 1, 40, 'b'),
      ];
      final to = start.add(second * 100);
      final s = Summary.of(all, from: start, to: to);
      expect(s.sources, {'a': closeTo(0.5, 1e-9), 'b': closeTo(0.5, 1e-9)});
      final t = Summary.of([...all]..shuffle(Random(2)), from: start, to: to);
      expect(t.mean.value, closeTo(s.mean.value!, 1e-9));
    });

    test('refuses what makes no sense, and survives huge values', () {
      final v = [for (var i = 0; i < 100; i++) 1e300 * (i % 7)];
      expect(Audit.of(every(second, v)).report(), isNot(contains('Infinity')));
      final to = start.add(second * 4);
      for (final f in [
        () => Summary.of(
          [at(0, 1)],
          from: start,
          to: to,
          minCoverage: double.nan,
        ),
        () => Summary.of([at(0, 1)], from: start, to: to, cadence: -second),
        () => Audit.of(const [], min: 5, max: 1),
        () => Audit.of(const [], min: double.nan),
        () => Gate(min: 5, max: 1),
      ]) {
        expect(f, throwsA(isA<ArgumentError>()));
      }
      final huge = Summary.of(
        [for (var i = 0; i < 4; i++) at(i, 1.6e308 + i * 1e306)],
        from: start,
        to: to,
      );
      expect(huge.mean.value!.isFinite, isTrue);
    });
  });

  test('an absence is never good', () {
    expect(Reading(time: start, value: null).quality, Quality.refused);
    expect(Reading(time: start, value: 1).quality, Quality.good);
  });

  group('rules', () {
    final learned = Audit.of(heartRate(600).samples).rules;

    test('can be completed, kept and read back', () {
      final more = learned.copyWith(min: 20, max: 250);
      expect(more.spike, same(learned.spike));
      expect(more.settings.first.because, 'from 20 to 250');
      expect(more.settings, hasLength(learned.settings.length));
      final back = Rules.fromJson(
        jsonDecode(jsonEncode(more.toJson())) as Map<String, Object?>,
      );
      expect(jsonEncode(back.toJson()), jsonEncode(more.toJson()));
      expect(() => Rules.fromJson({'min': 'low'}), throwsFormatException);
      for (final broken in <Map<String, Object?>>[
        {
          'spike': {'limit': 3},
        },
        {
          'settings': [
            {'name': 'gap', 'decided': 'guessed', 'because': 'x'},
          ],
        },
        {
          'questions': [<String, Object?>{}],
        },
      ]) {
        expect(() => Rules.fromJson(broken), throwsFormatException);
      }
    });

    test('read from an empty map, have learned nothing', () {
      expect(Rules.fromJson({}).learned, isFalse);
      expect(Rules.fromJson({'min': 0, 'max': 50}).learned, isTrue);
      expect(Rules.fromJson({'learned': false, 'min': 0}).learned, isFalse);
    });

    test('written by hand, say so', () {
      final a = Audit.of(
        every(second, [for (var i = 0; i < 40; i++) i * 1.0]),
        rules: const Rules(min: 0, max: 50, gap: Duration(seconds: 3)),
      );
      expect(a.report(), contains('range (declared): from 0 to 50'));
      expect(a.report(), contains('spike (off): not given'));
    });
  });

  group('a gate', () {
    test('learns a new rhythm at once', () {
      final gate = Gate();
      var t = start, silences = 0;
      for (var i = 0; i < 8000; i++) {
        t = t.add(i < 5000 ? second : second * 10);
        for (final r in gate.add(t, 50.0 + i % 7)) {
          if (r.silence != null) silences++;
        }
      }
      expect(gate.rules.cadence, const Duration(seconds: 10));
      expect(silences, lessThan(70));
      for (var i = 0; i < 100; i++) {
        gate.add(t = t.add(second), 50.0 + i % 7);
      }
      expect(gate.rules.cadence, second);
    });

    test('gives its last readings to the stream it follows', () async {
      final gate = Gate.withRules(Audit.of(heartRate(200).samples).rules);
      final source = StreamController<Sample>();
      final out = <Reading>[];
      final done = source.stream
          .transform(gate)
          .listen(out.add)
          .asFuture<void>();
      final s = heartRate(50);
      s.samples.forEach(source.add);
      await Future<void>.delayed(Duration.zero);
      expect(out, hasLength(47));
      expect(gate.tick(s.at(60)), isEmpty);
      expect(out, hasLength(50));
      expect(() => gate.bind(const Stream.empty()), throwsStateError);
      await source.close();
      await done;
      expect(out, hasLength(50));
      expect(await gate.bind(const Stream.empty()).toList(), isEmpty);
    });

    test('hands them over by itself after a while, if asked', () async {
      final gate = Gate.withRules(
        Audit.of(heartRate(200).samples).rules,
        flushAfter: const Duration(milliseconds: 30),
      );
      final source = StreamController<Sample>();
      final out = <Reading>[];
      final heard = source.stream.transform(gate).listen(out.add);
      heartRate(50).samples.forEach(source.add);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(out, hasLength(50));
      await heard.cancel();
      expect(source.hasListener, isFalse);
      await source.close();
    });
  });

  group('rules that make no sense are refused', () {
    const rules = Rules(stuckAfter: 5);
    test('when they are changed', () {
      expect(() => rules.copyWith(min: 50, max: 20), throwsArgumentError);
      expect(() => rules.copyWith(stuckAfter: 0), throwsArgumentError);
      expect(() => rules.copyWith(gap: Duration.zero), throwsArgumentError);
      expect(rules.copyWith(min: 1, max: 2).max, 2);
    });

    test('when they are read', () {
      for (final json in <Map<String, Object?>>[
        {'min': 50, 'max': 20},
        {'stuck_after': -5},
        {'stuckAfter': 5},
        {
          'spike': {'limit': 3, 'floor': 1, 'slop': true},
        },
      ]) {
        expect(() => Rules.fromJson(json), throwsFormatException);
      }
    });
  });

  test('three equal faults on a steady signal do not blind the check', () {
    // 85 is what a DS18B20 thermometer says when it starts.
    for (final jump in [64.0, 5.0, -5.0]) {
      final audit = Audit.of([
        for (var i = 0; i < 300; i++)
          (
            DateTime.utc(2026).add(Duration(minutes: i)),
            21 + ({50, 120, 200}.contains(i) ? jump : 0),
          ),
      ]);
      expect(audit.counts, {Reason.spike: 3}, reason: '$jump');
      expect(audit[50].isGood, isFalse);
    }
  });

  test('a live gate does not forget how long a value can last', () {
    // An hour that hardly moves, then hours that never stop, then calm again.
    final chance = Random(3);
    final gate = Gate();
    final longest = <int>[];
    var stuck = 0;
    for (var i = 0; i < 12000; i++) {
      final calm = i % 6000 < 1500;
      final v = calm ? (i ~/ 25) % 3 : chance.nextInt(9);
      for (final r in gate.add(
        DateTime.utc(2026).add(Duration(seconds: i)),
        20.0 + v,
      )) {
        if (r.reasons.contains(Reason.stuck)) stuck++;
      }
      if (gate.rules.stuckAfter case final n?) longest.add(n);
    }
    for (var k = 1; k < longest.length; k++) {
      expect(longest[k], greaterThanOrEqualTo(longest[k - 1]));
    }
    expect(stuck, 0);
  });

  test('a code shows within the reach of a wide signal', () {
    // From 0 to 200, and -200 for 90 samples out of 500.
    final chance = Random(1);
    final values = [
      for (var i = 0; i < 9000; i++)
        i % 500 < 90
            ? -200.0
            : (100 + 60 * sin(i / 300) + 25 * (chance.nextDouble() * 4 - 2))
                  .roundToDouble(),
    ];
    final audit = Audit.of(every(minute, values));
    expect(audit.rules.doubtful, {-200});
    expect(audit.rules.questions.map((q) => '$q').join(), contains('-200'));
    expect(audit.summary().mean.value, closeTo(100, 5));
  });

  test('a code can fill most of the signal, a rest is not one', () {
    // Nine values in ten are the same, the others go from 0 to 100.
    Rules learned(double most) {
      final chance = Random(4);
      return Audit.of(
        every(minute, [
          for (var i = 0; i < 6000; i++)
            i % 600 < 540
                ? most
                : (50 + 50 * sin(i / 40) * chance.nextDouble()).roundToDouble(),
        ]),
      ).rules;
    }

    expect(learned(-200).doubtful, {-200});
    expect(learned(400).doubtful, isEmpty);
    expect(learned(400).restsAt, 400);
  });

  test('a real end of the scale is not a code', () {
    // A humidity that climbs to 100 and stays there, step by step.
    final audit = Audit.of(
      every(minute, [
        for (var i = 0; i < 6000; i++)
          min(100, (80 + 40 * sin(i / 200)).roundToDouble()),
      ]),
    );
    expect(audit.rules.doubtful, isEmpty);
  });

  test('a clock that was not set does not stretch the series', () {
    final audit = Audit.of([
      for (var i = 0; i < 4; i++)
        (DateTime.utc(2000).add(minute * i), 20.0 + i),
      ...every(minute, [
        for (var i = 0; i < 4 * 1440; i++)
          20 + 5 * sin(i / 229) + (i == 2000 ? 30 : 0) + i % 7 / 50,
      ]),
      (DateTime.utc(2038), 21.0),
    ]);
    final report = audit.report();
    expect(report, contains('over 4 days'));
    expect(report, isNot(contains('gap:')));
    expect(report, contains('5 samples are dated far from all the others'));
    expect(audit.summary().coverage, greaterThan(0.99));
    expect(audit.toReview().first.from, DateTime.utc(2026, 3, 2));
  });

  test('good is not said of what was not looked at', () {
    // Pairs of wrong values so frequent that they pass for the signal.
    final chance = Random(3);
    final audit = Audit.of(
      every(second, [
        for (var i = 0; i < 5000; i++)
          20 + chance.nextDouble() + (i % 50 < 2 ? 15 + 9 * (i % 7) : 0),
      ]),
    );
    expect(audit.rules.spike, isNull);
    expect(
      audit.report().split('\n').first,
      endsWith('good, without looking for spikes'),
    );
  });

  test('two early freezes at the same value leave a question for good', () {
    final chance = Random(8);
    final gate = Gate();
    for (final (t, v) in every(minute, [
      for (var i = 0; i < 20000; i++)
        i < 4000 && i % 2000 >= 1000 && i % 2000 < 1400
            ? 55
            : (55 + 8 * sin(i / 230) + 4 * chance.nextDouble()).roundToDouble(),
    ])) {
      gate.add(t, v);
    }
    expect(gate.rules.stuckAfter, 1200);
    expect(gate.rules.questions.map((q) => q.about), contains('steady'));
  });

  test('rules that make no sense are refused', () {
    const spike = {'limit': 4, 'floor': 0.1};
    for (final (key, wrong) in [
      ('limit', 0),
      ('limit', -1),
      ('floor', -1),
      ('before', -5),
      ('before', 0),
      ('longest', 0),
    ]) {
      expect(
        () => Rules.fromJson({
          'spike': {...spike, key: wrong},
        }),
        throwsFormatException,
        reason: '$key $wrong',
      );
    }
    for (final key in ['cadence_s', 'gap_s']) {
      expect(() => Rules.fromJson({key: 0}), throwsFormatException);
      expect(() => Rules.fromJson({key: -5}), throwsFormatException);
    }
    // Written before runs were known: each value is judged alone, as then.
    expect(Rules.fromJson(const {'spike': spike}).spike!.longest, 1);
  });

  test('huge values still give a report that can be written', () {
    final audit = Audit.of(
      every(second, [
        for (var i = 0; i < 200; i++) (i.isEven ? 1 : -1) * 1e308,
      ]),
    );
    expect(() => jsonEncode(audit.toJson()), returnsNormally);
    expect(() => audit.toReview(least: double.nan), throwsRangeError);
  });

  test('the largest value of a short series does not set its own limit', () {
    final chance = Random(2);
    final audit = Audit.of(
      every(minute, [
        for (var i = 0; i < 60; i++) i == 30 ? 90 : 20 + chance.nextDouble(),
      ]),
    );
    expect(audit.rules.spike!.limit, lessThan(5));
  });

  test('a signal that steps between whole numbers is not full of spikes', () {
    // A flow of 32 or 33, resampled: a few values fall in between.
    final chance = Random(5);
    final values = <double>[
      for (var i = 0; i < 1200; i++)
        32.0 +
            chance.nextInt(2) +
            (chance.nextInt(3) == 0 ? chance.nextInt(40) / 1000 : 0) +
            (i == 600 ? 9 : 0),
    ];
    final audit = Audit.of(every(second, values));
    expect(audit.counts[Reason.spike], 1);
    expect(audit[600].isGood, isFalse);
  });

  test('a probe at the end of its scale that drops is still doubted', () {
    // It climbs slowly to 6, its largest value, then drops now and then to
    // values that never come back.
    final chance = Random(7);
    final faults = <int>{};
    final audit = Audit.of(
      every(minute * 5, [
        for (var i = 0; i < 2000; i++)
          if (i < 1100)
            4.35 + (i ~/ 10) * 0.015
          else if (i % 6 == 3 && faults.add(i))
            5.5 - chance.nextDouble()
          else
            6.0,
      ]),
    );
    final seen = faults.where((i) => !audit[i].isGood).length;
    expect(seen, greaterThan(0.9 * faults.length));
  });

  test('a probe that rests and keeps falling raises a question', () {
    List<double> falls(double rest, double to) => [
      for (var i = 0; i < 6000; i++) i % 50 == 3 ? to + i % 7 / 10 : rest,
    ];
    final audit = Audit.of(every(minute, falls(57, 0)));
    expect(audit.rules.questions.map((q) => q.about), ['rests']);
    // Rain rests at 0, and a shower is no fault.
    final rain = Audit.of(every(minute, falls(0, 3)));
    expect(rain.rules.questions.map((q) => q.about), isNot(contains('rests')));
    final fixed = Audit.of(
      every(minute, falls(57, 0)),
      rules: audit.rules.copyWith(min: 10),
    );
    expect(fixed.count(Quality.refused), 120);
  });

  test('a loose wire does not set the floor it is judged against', () {
    // 57 or 58, and one time in ten something from 0 to 3.
    final chance = Random(5);
    var high = false;
    final said = [
      for (var i = 0; i < 20000; i++)
        if (i % 10 == 5)
          chance.nextInt(4).toDouble()
        else if ((high = chance.nextInt(40) == 0 ? !high : high))
          58.0
        else
          57.0,
    ];
    // So many that they are asked about before anything is left out.
    final audit = Audit.of(every(second, said));
    expect(audit.counts[Reason.spike], closeTo(2000, 20));
    expect(audit.rules.questions.map((q) => q.about), ['many_spikes']);
    expect(audit.summary().mean.value, lessThan(53));
    final answered = Audit.of(every(second, said), leaveOut: LeaveOut.marked);
    expect(answered.summary().mean.value, closeTo(57.5, 0.2));
  });

  test('a whole number one step away is not taken for a code', () {
    final chance = Random(7);
    final audit = Audit.of(
      every(second, [
        for (var i = 0; i < 20000; i++)
          if (chance.nextDouble() < 0.35)
            33.0
          else
            chance.nextInt(100) == 0 ? 32.02 : 32.0,
      ]),
    );
    expect(audit.rules.doubtful, isEmpty);
    expect(audit.summary().max.value, 33);
  });

  test('huge values leave no infinity in the JSON', () {
    final chance = Random(5);
    for (var k = 0; k < 400; k++) {
      var t = DateTime.utc(2026);
      final audit = Audit.of([
        for (var i = 0; i < 30 + k % 60; i++)
          (
            t = t.add(Duration(minutes: chance.nextInt(40) == 0 ? 600 : 1)),
            switch (chance.nextInt(25)) {
              0 => chance.nextBool() ? 1e308 : -1e308,
              1 => null,
              _ => chance.nextInt(4) * 0.1,
            },
          ),
      ]);
      expect(() => jsonEncode(audit.toJson()), returnsNormally);
    }
  });

  test('huge values of both signs still have a mean', () {
    final audit = Audit.of([
      for (var i = 0; i < 60; i++)
        (DateTime.utc(2026).add(minute * i), i.isEven ? 1.7e308 : -1.7e308),
    ], leaveOut: LeaveOut.nothing);
    expect(audit.summary().mean.value!.abs(), lessThan(1e307));
    expect(() => jsonEncode(audit.toJson()), returnsNormally);
  });

  test('a mean moved by one doubtful value says so', () {
    // The second of two wrong values in a row is only doubtful.
    final v = <double?>[
      for (var i = 0; i < 400; i++)
        (2000 + 20 * sin(i / 60) + i * 7 % 5).round() / 100,
    ];
    final a = Audit.of(every(minute, [...v]..setRange(200, 202, [500, 900])));
    expect(a[201].quality, Quality.suspect);
    final mean = a.summary().mean;
    expect(mean.value, greaterThan(22));
    expect(mean.quality, Quality.suspect);
    expect(mean.reasons, [Reason.spike]);
    // A doubtful value close to the others changes nothing.
    final b = Audit.of(every(minute, [...v]..setRange(200, 202, [22.5, 24.5])));
    expect(b.readings.any((r) => r.quality == Quality.suspect), isTrue);
    expect(b.summary().mean.quality, Quality.good);
  });

  test('one very large wrong value does not hide the others', () {
    // What a device writes for "nothing" when it has no better code: the ends
    // of a 32-bit integer or of a 32-bit float.
    for (final wrong in [
      1e9,
      2147483647.0,
      -2147483648.0,
      4294967295.0,
      3.4e38,
    ]) {
      final v = <double?>[
        for (var i = 0; i < 400; i++)
          (2000 + 20 * sin(i / 60) + i * 7 % 5).round() / 100,
      ];
      v[100] = wrong;
      v[300] = v[300]! + 15;
      final a = Audit.of(every(minute, v));
      expect(a[100].reasons, [Reason.spike], reason: '$wrong');
      expect(a[300].reasons, [Reason.spike], reason: '$wrong');
      expect(a.summary().mean.value, closeTo(20, 1), reason: '$wrong');
    }
  });

  test('limits given with rules are added to them', () {
    final samples = [
      for (var i = 0; i < 100; i++)
        (DateTime.utc(2026, 1, 1, 0, i), i == 50 ? 60.0 : 20 + i % 5 * 0.1),
    ];
    final rules = Rules(min: 0, placeholders: {-999});
    expect(Audit.of(samples, rules: rules)[50].quality, Quality.good);

    final audit = Audit.of(samples, rules: rules, max: 50, placeholders: {20});
    expect(audit[50].reasons, {Reason.outOfRange});
    expect(audit[0].reasons, {Reason.placeholder});
    expect(audit.rules.min, 0);
    expect(audit.rules.placeholders, {-999, 20});
  });
}
