import 'dart:math' as math;
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vouched/src/stats.dart';

void main() {
  test('a rank found without sorting is the one a sort gives', () {
    final r = math.Random(3);
    for (var round = 0; round < 2000; round++) {
      final n = 2 + r.nextInt(60);
      final levels = 1 + r.nextInt(40);
      final v = Float64List.fromList([
        for (var i = 0; i < n; i++)
          switch (round % 4) {
            0 => r.nextDouble(),
            1 => r.nextInt(levels).toDouble(),
            2 => i.toDouble(),
            _ => i.isEven ? double.infinity : -i.toDouble(),
          },
      ]);
      final sorted = v.toList()..sort();
      for (final q in [0.0, 0.5, 0.99, 1.0]) {
        final spared = q == 0.99 ? 1 : 0;
        final right = quantile(sorted.sublist(0, n - spared), q);
        final got = quantileOf(Float64List.fromList(v), q, spared: spared);
        expect(got, right.isNaN ? isNaN : right, reason: '$q of $v');
      }
    }
  });
}
