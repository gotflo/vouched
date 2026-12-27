import 'dart:convert';
import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

final _start = DateTime.utc(2026, 3, 1);
DateTime _at(int i) => _start.add(Duration(minutes: 10 * i));

/// Twenty days of the temperature of a stream. The sensor is out of the water
/// wherever [out] says so.
Audit _stream(bool Function(int i) out) {
  final chance = math.Random(5);
  return Audit.of([
    for (var i = 0; i < 20 * 144; i++)
      (
        _at(i),
        8 +
            2 * math.sin(i * 2 * math.pi / 144) +
            chance.nextDouble() / 5 +
            (out(i) ? 20 : 0),
      ),
  ]);
}

void main() {
  test('a long stay far away is kept, and listed for a person', () {
    final audit = _stream((i) => i >= 1000 && i < 1300);
    final e = audit.excursions.single;
    expect((e.from, e.to, e.count), (_at(1000), _at(1300), 300));
    expect(e.level, closeTo(28, 2.5));
    expect(e.usual, closeTo(8, 2.5));
    expect(audit[1100].isGood, isTrue);
    expect(audit.report(), contains('and kept: is it real?\n  $e'));
    final json = jsonDecode(jsonEncode(audit.toJson())) as Map;
    expect(json['excursions'], hasLength(1));
  });

  test('stays that follow one another are one', () {
    final audit = _stream(
      (i) => i >= 1000 && i < 1020 || i >= 1060 && i < 1090,
    );
    final e = audit.excursions.single;
    expect((e.from, e.to, e.count), (_at(1000), _at(1090), 50));
  });

  test('a new level is not one, nor a signal in good health', () {
    expect(_stream((i) => i >= 1500).excursions, isEmpty);
    expect(_stream((i) => false).excursions, isEmpty);
    expect(Audit.of(const []).excursions, isEmpty);
  });

  test(
    'the usual level is the one that lasts, not the one that comes first',
    () {
      // Ten minutes in the air, four days in the water, ten minutes in the air.
      final chance = math.Random(5);
      final audit = Audit.of([
        for (var i = 0; i < 5780; i++)
          (
            _start.add(Duration(minutes: i)),
            (i < 10 || i >= 5770 ? 25 : 8) + chance.nextDouble() / 10,
          ),
      ]);
      expect(audit.excursions, hasLength(2));
      for (final e in audit.excursions) {
        expect(e.count, 10);
        expect(e.level, closeTo(25, 0.2));
        expect(e.usual, closeTo(8, 0.2));
      }
      expect('${audit.excursions.first}', contains('usually about 8'));
    },
  );
}
