import 'dart:convert';
import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

import '../tool/signals.dart';

List<int> flagged(Iterable<Reading> readings) => [
  for (final (i, r) in readings.indexed)
    if (r.reasons.contains(Reason.spike)) i,
];

List<int> found(Audit a) => flagged([for (var i = 0; i < a.length; i++) a[i]]);

/// A tide read every five minutes: smooth, never flat, with little noise.
Signal tide(int n) {
  final r = math.Random(4);
  return Signal('tide', const Duration(minutes: 5), [
    for (var i = 0; i < n; i++)
      ((2 +
                      1.5 * math.sin(2 * math.pi * i / 150) +
                      0.004 * (r.nextDouble() + r.nextDouble() - 1)) *
                  1000)
              .roundToDouble() /
          1000,
  ]);
}

void main() {
  const places = [400, 1210, 2040, 2850];

  test('on a slope, a small jump shows once the slope is taken out', () {
    final healthy = tide(3000);
    expect(found(Audit.of(healthy.samples)), isEmpty);

    // Three centimetres, where the tide moves by up to six between readings.
    final a = Audit.of(healthy.withSpikes(places, 0.03).samples);
    expect(a.rules.spike!.slope, isTrue);
    expect(found(a), places);
    expect(
      '${a.rules.settings.firstWhere((s) => s.name == 'spike')}',
      contains('the line their neighbours draw'),
    );

    // Compared with its neighbours as they are, the same jump stays hidden.
    final s = a.rules.spike!;
    final flat = Audit.of(
      healthy.withSpikes(places, 0.03).samples,
      rules: Rules(
        spike: SpikeRule(limit: s.limit, floor: s.floor),
      ),
    );
    expect(found(flat), isEmpty);
  });

  test('a signal with no slope to speak of is judged as before', () {
    final a = Audit.of(heartRate(6000).samples);
    expect(a.rules.spike!.slope, isFalse);
    expect((a.rules.toJson()['spike']! as Map).containsKey('slope'), isFalse);
  });

  test('the choice is kept in the rules, and older rules still read', () {
    final a = Audit.of(tide(3000).samples);
    final json =
        jsonDecode(jsonEncode(a.rules.toJson())) as Map<String, Object?>;
    expect((json['spike']! as Map)['slope'], isTrue);
    expect(Rules.fromJson(json).spike!.slope, isTrue);

    (json['spike']! as Map).remove('slope');
    expect(Rules.fromJson(json).spike!.slope, isFalse);
  });

  test('live, a gate finds the same jumps', () {
    final s = tide(3000).withSpikes(places, 0.03);
    final gate = Gate();
    final readings = [
      for (var i = 0; i < s.values.length; i++)
        ...gate.add(s.at(i), s.values[i]),
      ...gate.close(),
    ];
    expect(readings, hasLength(3000));
    expect(flagged(readings), places);
  });
}
