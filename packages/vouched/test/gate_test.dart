import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

const second = Duration(seconds: 1);

void main() {
  test('learns by itself, then judges', () {
    final s = heartRate(600).withSpikes([20, 300], 70);
    final learned = <Rules>[];
    final gate = Gate(source: 'strap', onLearned: learned.add);
    final out = [
      for (final (t, v) in s.samples) ...gate.add(t, v),
      ...gate.close(),
    ];
    expect(out[20].quality, Quality.unchecked);
    expect(out[20].reasons, [Reason.learning]);
    expect(out[300].reasons, [Reason.spike]);
    expect(out[300].source, 'strap');
    expect(out.skip(70).where((r) => r.isGood).length, greaterThan(520));
    expect(learned.length, inInclusiveRange(3, 6));
    expect(gate.rules, same(learned.last));
  });

  test('a verdict comes three samples later, or when the sensor stops', () {
    final s = heartRate(200);
    final gate = Gate.withRules(Audit.of(s.samples).rules);
    for (var i = 0; i < 100; i++) {
      final ready = gate.add(s.at(i), s.values[i]);
      expect(ready.length, i < 3 ? 0 : 1);
      if (i >= 3) expect(ready.single.time, s.at(i - 3));
    }
    expect(gate.tick(s.at(101)), isEmpty);
    expect(gate.isSilent(s.at(101)), isFalse);
    expect(gate.isSilent(s.at(105)), isTrue);
    expect(gate.tick(s.at(105)), hasLength(3));
    expect(gate.tick(s.at(106)), isEmpty);
  });

  test('missing values do not hold the line for ever', () {
    final s = heartRate(200);
    final gate = Gate.withRules(Audit.of(s.samples).rules);
    for (var i = 0; i < 50; i++) {
      gate.add(s.at(i), s.values[i]);
    }
    final ready = [for (var i = 50; i < 55; i++) ...gate.add(s.at(i), null)];
    expect(ready, hasLength(8));
  });

  test('follows a signal that changes for good', () {
    // The noise becomes ten times larger, as when a machine starts.
    final calm = vibration(3000), loud = vibration(9000, 8);
    final v = [...calm.values, for (final x in loud.values) x! * 10];
    final gate = Gate();
    final s = Signal('', const Duration(milliseconds: 10), v);
    final out = [for (final (t, x) in s.samples) ...gate.add(t, x)];
    final late = out.skip(9000);
    expect(late.where((r) => !r.isGood).length / late.length, lessThan(0.01));
  });

  test('works on a stream', () async {
    final s = temperature(300);
    final out = await Stream.fromIterable(
      s.samples,
    ).transform(Gate(min: -40, max: 60)).toList();
    expect(out, hasLength(300));
    expect(out.last.isGood, isTrue);
  });

  test('it learns from the last 4096 samples, not from all of them', () {
    final chance = math.Random(2);
    final samples = [
      for (var i = 0; i < 20000; i++)
        (
          DateTime.utc(2026).add(Duration(seconds: i)),
          // The noise grows on the way.
          chance.nextDouble() * (i < 10000 ? 1 : 10),
        ),
    ];
    var heard = 0, last = 0;
    final gate = Gate(onLearned: (_) => last = heard);
    for (final (t, v) in samples) {
      heard++;
      gate.add(t, v);
    }
    final recent = Audit.of(samples.sublist(last - 4096, last)).rules;
    expect(gate.rules.toJson()['spike'], recent.toJson()['spike']);
  });

  test('refuses a warm-up too short to learn anything', () {
    expect(() => Gate(warmUp: 10), throwsRangeError);
  });
}
