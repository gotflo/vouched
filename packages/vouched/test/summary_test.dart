import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

final start = DateTime.utc(2026);
DateTime at(num s) => start.add(Duration(milliseconds: (s * 1000).round()));

Reading good(num s, double v, [String? source]) =>
    Reading(time: at(s), value: v, raw: v, source: source);

void main() {
  test('each value counts for the time it covers', () {
    final s = Summary.of(
      [good(0, 10), good(1, 10), good(2, 40), good(4, 10)],
      from: at(0),
      to: at(5),
    );
    // 10 for 2 s, 40 for 2 s, 10 for the last second.
    expect(s.mean.value, closeTo((10 * 3 + 40 * 2) / 5, 1e-9));
    expect(s.coverage, 1);
    expect(s.mean.method, 'mean.time_weighted');
    expect((s.min.value, s.max.value), (10, 40));
  });

  test('a mean over a tenth of the window is refused, never zero', () {
    final s = Summary.of(
      [for (var i = 0; i < 6; i++) good(i, 70)],
      from: at(0),
      to: at(60),
    );
    expect(s.coverage, closeTo(0.1, 1e-9));
    expect(s.mean.value, isNull);
    expect(s.mean.quality, Quality.refused);
    expect(s.mean.reasons, [Reason.lowCoverage]);
    expect(
      Summary.of(
        [for (var i = 0; i < 6; i++) good(i, 70)],
        from: at(0),
        to: at(60),
        minCoverage: 0.1,
      ).mean.value,
      70,
    );
  });

  test(
    'a refused reading gives neither value nor time, a suspect one does',
    () {
      final s = Summary.of(
        [
          good(0, 10),
          Reading(
            time: at(1),
            value: 12,
            raw: 12,
            quality: Quality.suspect,
            reasons: const [Reason.spike],
          ),
          Reading(
            time: at(2),
            value: null,
            quality: Quality.refused,
            reasons: const [Reason.missing],
          ),
          good(3, 20),
        ],
        from: at(0),
        to: at(4),
      );
      expect(s.coverage, 0.75);
      expect(s.mean.value, 14);
      expect(s.max.value, 20);
      expect((s.used, s.seen), (3, 4));
    },
  );

  test('the share of each source follows the value', () {
    final s = Summary.of(
      [
        for (var i = 0; i < 9; i++) good(i, 70, 'strap'),
        good(9, 74, 'armband'),
      ],
      from: at(0),
      to: at(10),
    );
    expect(s.sources['strap'], closeTo(0.9, 1e-9));
    expect(s.sources['armband'], closeTo(0.1, 1e-9));
    expect(s.mean.source, isNull);
  });

  test('a value read just before the window covers its beginning', () {
    final s = Summary.of(
      [good(-1, 10), good(1, 20), good(3, 20)],
      from: at(0),
      to: at(4),
    );
    expect(s.coverage, 1);
    expect(s.mean.value, closeTo((10 + 20 * 3) / 4, 1e-9));
    expect((s.used, s.seen), (2, 2));
  });

  test('doubt is passed on', () {
    final s = Summary.of(
      [
        good(0, 10),
        Reading(
          time: at(1),
          value: 12,
          quality: Quality.unchecked,
          reasons: const [Reason.learning],
        ),
      ],
      from: at(0),
      to: at(2),
    );
    expect(s.mean.value, 11);
    expect(s.mean.quality, Quality.unchecked);
  });

  test('nothing at all, and impossible questions', () {
    final s = Summary.of(const [], from: at(0), to: at(1), minCoverage: 0);
    expect(s.mean.value, isNull);
    expect(
      () => Summary.of(const [], from: at(1), to: at(1)),
      throwsArgumentError,
    );
    expect(
      () => Summary.of(const [], from: at(0), to: at(1), minCoverage: 2),
      throwsRangeError,
    );
  });
}
