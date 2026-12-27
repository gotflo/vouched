import 'dart:convert';
import 'dart:math';

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

/// A series with every kind of trouble, thrown in at random.
List<Sample> messy(int seed) {
  final r = Random(seed);
  final clean = signals[seed % signals.length](400, seed);
  final out = <Sample>[];
  var time = clean.at(0);
  for (var i = 0; i < clean.values.length; i++) {
    time = time.add(clean.step);
    double? v = clean.values[i];
    switch (r.nextInt(60)) {
      case 0:
        v = null;
      case 1:
        v = -999;
      case 2:
        v = v! + 5000;
      case 3:
        v = double.infinity;
      case 4:
        time = time.add(clean.step * r.nextInt(40));
      case 5:
        out.add((time.subtract(clean.step * 5), v));
      case 6:
        out.add((time, v));
      case 7 when out.length > 20:
        for (var k = 0; k < 30; k++) {
          out.add((time, out.last.$2));
          time = time.add(clean.step);
        }
    }
    out.add((time, v));
  }
  return out;
}

String line(Reading r) => jsonEncode(r.toJson());

void main() {
  test('a live gate and an audit give the same verdicts', () {
    for (var seed = 0; seed < 200; seed++) {
      final samples = messy(seed);
      final audit = Audit.of(samples, min: -4000, max: 4000);
      final gate = Gate.withRules(audit.rules);
      final live = [
        for (final (t, v) in samples) ...gate.add(t, v),
        ...gate.close(),
      ];
      // Only an audit knows where a stuck value begins, and that it will last
      // long enough to be sure.
      bool begins(int i) =>
          audit[i].reasons.contains(Reason.stuck) &&
          (!live[i].reasons.contains(Reason.stuck) ||
              live[i].quality != audit[i].quality);
      for (var i = 0; i < live.length; i++) {
        if (!begins(i)) {
          expect(line(live[i]), line(audit[i]), reason: 'seed $seed, $i');
          continue;
        }
        var k = i;
        while (begins(k) || !live[k].reasons.contains(Reason.stuck)) {
          k++;
        }
        expect(live[k].raw, live[i].raw, reason: 'seed $seed, $i');
      }
    }
  });

  test('no sample is lost, added or moved', () {
    for (var seed = 0; seed < 200; seed++) {
      final samples = messy(seed);
      final gate = Gate(source: 'x');
      final live = [
        for (final (t, v) in samples) ...gate.add(t, v),
        ...gate.close(),
      ];
      expect(live, hasLength(samples.length));
      for (var i = 0; i < live.length; i++) {
        expect(live[i].time, samples[i].$1);
        expect(live[i].raw, samples[i].$2);
        // A value is either what the sensor said, or nothing.
        expect(live[i].value, anyOf(isNull, live[i].raw));
        expect(live[i].value == null, live[i].quality == Quality.refused);
        expect(live[i].isGood, live[i].reasons.isEmpty);
      }
    }
  });

  test('a verdict does not depend on the unit or the origin', () {
    for (final make in signals) {
      final s = make(3000);
      final base = Audit.of(s.samples).qartod;
      final whole = s.values.every((v) => v == v!.roundToDouble());
      // Powers of two change no digit, and neither does adding whole numbers.
      for (final (scale, shift) in [
        (4.0, 0.0),
        (0.5, 0.0),
        if (whole) (1.0, 4096.0),
      ]) {
        final moved = [for (final (t, v) in s.samples) (t, v! * scale + shift)];
        expect(Audit.of(moved).qartod, base, reason: '${s.name} $scale');
      }
    }
  });

  test('a summary never invents: no value under the minimum coverage', () {
    for (var seed = 0; seed < 100; seed++) {
      final audit = Audit.of(messy(seed));
      for (final least in [0.0, 0.5, 0.9]) {
        for (final w in audit.windows(
          audit.rules.cadence! * 50,
          minCoverage: least,
        )) {
          expect(w.coverage, inInclusiveRange(0, 1));
          if (w.coverage < least) {
            expect(w.mean.value, isNull);
            expect(w.max.value, isNull);
            expect(w.mean.reasons, [Reason.lowCoverage]);
          }
          if (w.mean.value case final m?) {
            expect(m, greaterThanOrEqualTo(w.min.value! - 1e-9));
            expect(m, lessThanOrEqualTo(w.max.value! + 1e-9));
          }
        }
      }
    }
  });

  test('every setting says why, and points to a declared method', () {
    final known = {for (final m in methods) m.key};
    for (var seed = 0; seed < 60; seed++) {
      final a = Audit.of(messy(seed));
      final names = {for (final s in a.rules.settings) s.name};
      expect(names, containsAll(['range', 'gap', 'stuck', 'spike']));
      for (final s in a.rules.settings) {
        expect(s.because, isNotEmpty);
        if (s.method case final m?) expect(known, contains(m));
      }
      final s = a.summary(minCoverage: 0);
      for (final r in [s.mean, s.min, s.max]) {
        expect(known, contains(r.method));
      }
      expect(() => jsonEncode(a.toJson()), returnsNormally);
      expect(() => jsonEncode(s.toJson()), returnsNormally);
      expect(a.report(), isNotEmpty);
      final again = Rules.fromJson(
        jsonDecode(jsonEncode(a.rules.toJson())) as Map<String, Object?>,
      );
      expect(jsonEncode(again.toJson()), jsonEncode(a.rules.toJson()));
    }
  });
}
