import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

void main() {
  test('a clock set back does not break the summary nor the report', () {
    final z = DateTime.utc(2026, 1, 1, 12);
    double v(int i) => 20 + (i * 7 % 11) / 10;
    final a = Audit.of([
      for (var i = 0; i < 150; i++) (z.add(Duration(seconds: 1000 + i)), v(i)),
      for (var i = 0; i < 150; i++) (z.add(Duration(seconds: i)), v(i)),
    ]);
    final s = a.summary(minCoverage: 0);
    expect(s.from, z);
    expect(s.to, z.add(const Duration(seconds: 1150)));
    expect(s.coverage, closeTo(300 / 1150, 0.02));
    expect(s.mean.value, closeTo(20.5, 0.02));
    expect(a.report(), isNotEmpty);
    expect(a.toJson()['coverage'], s.coverage);
  });

  test('a clock set back loses no sample in the windows', () {
    final z = DateTime.utc(2026, 1, 1, 12);
    double v(int i) => 20 + (i * 7 % 11) / 10;
    final a = Audit.of([
      for (var i = 0; i < 150; i++) (z.add(Duration(seconds: 1000 + i)), v(i)),
      for (var i = 0; i < 150; i++) (z.add(Duration(seconds: i)), v(i)),
    ]);
    final w = a.windows(const Duration(minutes: 5)).toList();
    expect([for (final s in w) s.from.minute], [0, 15]);
    expect(w.fold(0, (n, s) => n + s.used), a.summary(minCoverage: 0).used);
  });
}
