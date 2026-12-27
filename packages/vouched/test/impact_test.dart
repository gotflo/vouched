import 'dart:convert';

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

void main() {
  final z = DateTime.utc(2026, 1, 1);
  double v(int i) => 20 + (i * 7 % 11) / 10;
  Audit audit(Map<int, double> faults) => Audit.of([
    for (var i = 0; i < 1000; i++)
      (z.add(Duration(minutes: i)), faults[i] ?? v(i)),
  ]);

  test('says what a code and a jump would have done to the result', () {
    final a = audit({300: -999, 301: -999, 302: -999, 600: 45.2});
    final i = a.impact();
    expect((i.before.min.value, i.before.max.value), (-999, 45.2));
    expect((i.after.min.value, i.after.max.value), (20, 21));
    expect(i.changes, [
      'mean: 20.5 instead of 17.5',
      'highest: 21 instead of 45.2',
      'lowest: 20 instead of -999',
    ]);
    expect(a.report(), contains('Without what was left out\n  mean: 20.5'));
    expect(jsonDecode(jsonEncode(i.toJson()))['lowest'], {
      'before': -999,
      'after': 20,
    });
  });

  test('a clean series, or a clean part of one, changes nothing', () {
    expect(audit({}).impact().changes, isEmpty);
    expect(audit({}).report(), isNot(contains('Without what was found')));
    final a = audit({600: 45.2});
    expect(
      a.impact(from: z, to: z.add(const Duration(minutes: 500))).changes,
      isEmpty,
    );
  });
}
