import 'dart:typed_data';

/// Turns a median absolute deviation into a standard deviation, for normal
/// noise.
const madToSd = 1.4826;

/// The longest time counted, in microseconds: about 292,000 years. It is
/// written this way to be exact on the Web too.
const longest = 0x7FFFFFFFFFFFFC00;

/// The first and the last date a [DateTime] can hold.
const earliest = -8640000000000000000, latest = 8640000000000000000;

/// The time from [from] to [to], in microseconds. The two ends of what a
/// [DateTime] can hold are further apart than an integer can count: the answer
/// then stops at [longest], instead of turning negative.
int apart(int from, int to) {
  final d = to - from;
  if (to >= from) return d >= 0 && d < longest ? d : longest;
  return d < 0 && d > -longest ? d : -longest;
}

/// The value at share [q] of [sorted], between the two nearest ranks.
double quantile(List<num> sorted, double q) {
  final x = q * (sorted.length - 1);
  final i = x.floor();
  if (i + 1 >= sorted.length) return sorted.last.toDouble();
  return sorted[i] + (sorted[i + 1] - sorted[i]) * (x - i);
}

/// The median of [sorted].
double median(List<num> sorted) => quantile(sorted, 0.5);

/// The median absolute deviation around [centre], not scaled.
double mad(List<num> values, double centre) =>
    median([for (final v in values) (v - centre).abs()]..sort());

/// The median and deviation of a few values, with no allocation.
final class SmallWindow {
  /// Room for at most [size] values.
  SmallWindow(int size) : _a = Float64List(size), _b = Float64List(size);

  final Float64List _a, _b;
  int _n = 0;

  /// The result of the last [compute].
  double middle = 0, deviation = 0;

  /// Forgets the values.
  void clear() => _n = 0;

  /// How many values it holds.
  int get length => _n;

  /// Adds a value, keeping them sorted.
  void add(double v) {
    _insert(_a, _n, v);
    _n++;
  }

  /// Works out [middle] and [deviation].
  void compute() {
    middle = _half(_a);
    for (var i = 0; i < _n; i++) {
      _insert(_b, i, (_a[i] - middle).abs());
    }
    deviation = _half(_b);
  }

  double _half(Float64List x) =>
      _n.isOdd ? x[_n >> 1] : (x[(_n >> 1) - 1] + x[_n >> 1]) / 2;

  static void _insert(Float64List x, int n, double v) {
    var i = n;
    while (i > 0 && x[i - 1] > v) {
      x[i] = x[i - 1];
      i--;
    }
    x[i] = v;
  }
}
