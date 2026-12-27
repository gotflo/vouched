import 'dart:convert';
import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

final _start = DateTime.utc(2026, 3, 1);
DateTime _at(int i) => _start.add(Duration(minutes: 10 * i));

/// Ten days of a thermometer, with [wrong] values put in their place.
Audit _days(Map<int, double> wrong) {
  final chance = math.Random(5);
  return Audit.of([
    for (var i = 0; i < 1440; i++)
      (
        _at(i),
        wrong[i] ??
            15 + 5 * math.sin(i * 2 * math.pi / 144) + chance.nextDouble() / 5,
      ),
  ]);
}

void main() {
  test(
    'the days that a doubt changes come first, the most affected on top',
    () {
      // The third day by a little, the seventh by a lot.
      final audit = _days({2 * 144 + 36: 24, 6 * 144 + 36: 60});
      final list = audit.toReview();
      expect(list.map((r) => r.from.day), [7, 3]);
      expect(list.first.share, greaterThan(2));
      expect(list.first.impact.before.max.value, 60);
      expect(list.first.impact.after.max.value, lessThan(21));
      expect('${list.first}', startsWith('2026-03-07  '));
      expect(
        audit.report(),
        contains(
          'Look here first: what changes if the marked values are wrong\n'
          '  2026-03-07  ',
        ),
      );
    },
  );

  test('a doubt that changes no result is not worth a look', () {
    // A dip in the middle of the range: neither the highest nor the lowest.
    final audit = _days({5 * 144 + 36: 15});
    expect(audit.counts, {Reason.spike: 1});
    expect(audit.toReview(), isEmpty);
  });

  test('a code for "nothing" leaves no doubt', () {
    final audit = _days({300: -999, 301: -999});
    expect(audit.count(Quality.refused), 2);
    expect(audit.toReview(), isEmpty);
  });

  test('the length of the parts can be chosen', () {
    final audit = _days({300: 60});
    final list = audit.toReview(window: const Duration(hours: 6));
    expect(list.single.from, DateTime.utc(2026, 3, 3));
    expect(list.single.to, DateTime.utc(2026, 3, 3, 6));
    expect(() => audit.toReview(window: Duration.zero), throwsArgumentError);
    final json = jsonDecode(jsonEncode(audit.toJson())) as Map;
    expect(json['review'], hasLength(1));
  });

  test('a sensor frozen for hours is one thing to look at', () {
    final audit = _days({for (var i = 300; i < 420; i++) i: 17.0});
    expect(audit.counts[Reason.stuck], 120);
    final r = audit.toReview(window: const Duration(hours: 1)).first;
    expect(r.impact.after.mean.value, isNull);
    expect(r.to.difference(r.from), const Duration(hours: 20));
    expect(
      '$r',
      endsWith('no value left for 20 h; with all of them, the mean was 17'),
    );
  });

  test('short and slow series have a list too', () {
    final chance = math.Random(8);
    for (final step in const [
      Duration(milliseconds: 20),
      Duration(seconds: 1),
      Duration(minutes: 1),
      Duration(days: 1),
    ]) {
      final list = Audit.of([
        for (var i = 0; i < 200; i++)
          (_start.add(step * i), i == 77 ? 60.0 : 20.0 + chance.nextDouble()),
      ]).toReview();
      expect(list, hasLength(1), reason: '$step');
      expect('${list.first}', contains('instead of 60'), reason: '$step');
    }
  });

  test('a code that one answer settles does not fill the list', () {
    final audit = _days({for (var i = 40; i < 1400; i += 90) i: -200});
    expect(audit.counts[Reason.maybePlaceholder], 16);
    expect(audit.rules.questions.map((q) => q.about), contains('code'));
    expect(audit.toReview(), isEmpty);
  });

  test('days touched alike come in the order of time', () {
    // The same day twice, with the same fault.
    final day = [
      for (var i = 0; i < 144; i++) 15 + (i * 7 % 10) / 10 + (i % 3) / 7,
    ];
    final audit = Audit.of([
      for (var i = 0; i < 1440; i++)
        (
          _at(i),
          i % 144 == 36 && {2, 8}.contains(i ~/ 144) ? 60 : day[i % 144],
        ),
    ]);
    expect(audit.toReview().map((r) => r.from.day), [3, 9]);
  });

  test('a list too long to read sends you to the question first', () {
    // A sensor that gets dirty: far above the others, every day.
    final audit = _days({for (var d = 0; d < 10; d++) d * 144 + 40: 60.0 + d});
    expect(audit.rules.questions.map((q) => q.about), ['events']);
    expect(audit.count(Quality.refused), 0);
    expect(audit.report(), contains('answer the questions below first'));
    expect(audit.summary().max.value, 69);

    final answered = Audit.of([
      for (final r in audit.readings) (r.time, r.raw),
    ], rules: audit.rules.copyWith(leaveOut: LeaveOut.marked));
    expect(answered.summary().max.value, lessThan(21));
  });
}
