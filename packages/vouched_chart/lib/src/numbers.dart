import 'dart:math' as math;

/// The power of ten just under [v].
int magnitude(double v) => (math.log(v.abs()) / math.ln10 + 1e-9).floor();

/// Round marks between [low] and [high]: steps of 1, 2 or 5 times a power of
/// ten. About [most] of them, and three at least when [fits] says that a
/// smaller step leaves enough room.
({List<double> at, int decimals}) roundMarks(
  double low,
  double high,
  int most, {
  bool Function(int count)? fits,
}) {
  final span = high - low;
  if (!(span > 0) || !span.isFinite) return (at: const [], decimals: 0);
  final tens = magnitude(span / most);
  final steps = [
    for (var p = tens - 1; p <= tens + 1; p++)
      for (final m in [1, 2, 5]) (m, p),
  ];
  double size((int, int) s) => s.$1 * math.pow(10.0, s.$2).toDouble();
  int count((int, int) s) =>
      (high / size(s) + 1e-9).floor() - (low / size(s) - 1e-9).ceil() + 1;
  var i = steps.indexWhere((s) => span / size(s) <= most);
  if (i < 0) i = steps.length - 1;
  if (i > 0 &&
      count(steps[i]) < 3 &&
      (fits?.call(count(steps[i - 1])) ?? true)) {
    i--;
  }
  final step = steps[i];
  final decimals = math.max(0, -step.$2);
  final first = (low / size(step) - 1e-9).ceil();
  return (
    at: [
      for (var k = 0; k < count(step); k++)
        // Through the text, so that 3 times 0.1 is 0.3.
        double.parse(
          ((first + k) * size(step)).toStringAsFixed(math.min(20, decimals)),
        ),
    ],
    decimals: math.min(20, decimals),
  );
}

/// How many decimals say all there is to say: those of the sensor, and no more
/// than the spread of the values deserves.
int usefulDecimals(Iterable<double> some, double spread) {
  var needed = 0;
  for (final v in some) {
    if (v == 0 || !v.isFinite) continue;
    // A current of some nanoamperes needs more than six.
    final most = math.max(6, 2 - magnitude(v));
    while (needed < most) {
      final big = v * math.pow(10.0, needed);
      if ((big - big.roundToDouble()).abs() <= 1e-6 * big.abs()) break;
      needed++;
    }
  }
  if (!(spread > 0)) return needed;
  if (!spread.isFinite) return 0;
  return math.min(needed, math.max(0, 2 - magnitude(spread)));
}

/// A share from 0 to 1, in percent. Near the ends it takes one decimal, so that
/// 100 always means all, and 0 always means none.
(double, int) honestPercent(double share) {
  if (!(share > 0)) return (0, 0);
  if (share >= 1) return (100, 0);
  final v = share * 100;
  if (v >= 1 && v < 99) return (v.roundToDouble(), 0);
  return (math.min(99.9, math.max(0.1, v)), 1);
}

/// Writes [v] with [decimals] digits, the thousands apart. The very large and
/// the very small take a power of ten.
String grouped(
  double v,
  int decimals, {
  required String point,
  required String apart,
}) {
  if (!v.isFinite) return '';
  if (v.abs() >= 1e15) {
    return v.toStringAsExponential(2).replaceFirst('.', point);
  }
  if (decimals > 6 && v.abs() < 1e-3) {
    if (v == 0) return '0';
    final digits = (decimals + magnitude(v)).clamp(0, 3);
    return v.toStringAsExponential(digits).replaceFirst('.', point);
  }
  final text = v.abs().toStringAsFixed(math.min(20, decimals));
  final dot = text.indexOf('.');
  final whole = dot < 0 ? text : text.substring(0, dot);
  final b = StringBuffer();
  if (v < 0 && double.parse(text) != 0) b.write('-');
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0 && whole.length > 4) {
      b.write(apart);
    }
    b.write(whole[i]);
  }
  if (dot >= 0) b.write('$point${text.substring(dot + 1)}');
  return b.toString();
}
