import 'dart:convert';
import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

/// The share of jumps of [size] that [rules] find whole in [signal], one at a
/// time, each [long] samples long.
double _found(Signal signal, Rules rules, double size, [int long = 1]) {
  final chance = math.Random(9);
  var seen = 0;
  const tries = 300;
  for (var k = 0; k < tries; k++) {
    final i = 50 + chance.nextInt(signal.values.length - 100);
    final gate = Gate.withRules(rules);
    final up = chance.nextBool() ? size : -size;
    var found = 0;
    for (var j = i - 30; j < i + 20; j++) {
      final inside = j >= i && j < i + long;
      final v = signal.values[j]! + (inside ? up : 0);
      for (final r in gate.add(signal.at(j), v)) {
        final at = r.time.difference(signal.at(i));
        if (at >= Duration.zero && at < signal.step * long && !r.isGood) {
          found++;
        }
      }
    }
    if (found == long) seen++;
  }
  return seen / tries;
}

void main() {
  group('a spike of the size it gives is seen 9 times out of 10', () {
    for (final make in signals) {
      test(make(2).name, () {
        final signal = make(6000, 3);
        final audit = Audit.of(signal.samples);
        final size = audit.sight.spike!;
        expect(_found(signal, audit.rules, size), greaterThan(0.85));
        expect(_found(signal, audit.rules, size / 4), lessThan(0.5));
        if (audit.sight.run case final run?) {
          expect(_found(signal, audit.rules, run, 2), greaterThan(0.85));
        }
      });
    }
  });

  test('it also says how long a freeze and a silence must last', () {
    final audit = Audit.of(temperature(3000).samples);
    final sight = audit.sight;
    expect(sight.stuck, audit.rules.stuckAfter! + 1);
    expect(sight.gap, audit.rules.gap);
    expect(sight.toString(), contains('never a slow drift'));
    expect(audit.report(), contains('What it can see here'));
    expect(jsonDecode(jsonEncode(audit.toJson())), contains('sight'));
  });

  test('with no spike check, it says that no spike is seen', () {
    final audit = Audit.of(
      temperature(300).samples,
      rules: const Rules(stuckAfter: 4),
    );
    expect(audit.sight.spike, isNull);
    expect('${audit.sight}', contains('no spike'));
    expect('${audit.sight}', contains('stuck for 5 samples'));
  });

  test('nothing to look at is not an error', () {
    expect(Audit.of(const []).sight.spike, isNull);
    expect(Audit.of(const []).toReview(), isEmpty);
  });

  test('the places tried do not all fall at the same time of the day', () {
    // Read every hour, calm around midnight, restless the rest of the day. With
    // 48,000 values, one place in 24 used to be tried: always at midnight.
    final chance = math.Random(6);
    double jump(int n) => Audit.of([
      for (var i = 0; i < n; i++)
        (
          DateTime.utc(2020).add(Duration(hours: i)),
          (chance.nextDouble() - 0.5) * (i % 24 < 4 || i % 24 > 20 ? 1 : 20),
        ),
    ]).sight.spike!;
    expect(jump(48000), closeTo(jump(47000), 5));
  });
}
