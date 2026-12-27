import 'dart:math' as math;
import 'dart:typed_data';

/// Turns a median absolute deviation into a standard deviation, for normal
/// noise.
const madToSd = 1.4826;

/// A distance this close above a limit is the limit: 8.17 - 8.14 is stored as a
/// little more than 3 times 0.01.
const slack = 1 + 1e-6;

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
  return between(sorted[i].toDouble(), sorted[i + 1].toDouble(), x - i);
}

/// The value at [part] of the way from [a] to [b], even when they are so far
/// apart that their difference is not a number a computer can hold.
double between(double a, double b, double part) {
  final step = b - a;
  return step.isFinite ? a + step * part : a * (1 - part) + b * part;
}

/// The median of [sorted].
double median(List<num> sorted) => quantile(sorted, 0.5);

/// The same as [quantile] for values in no order, which it moves around. Finding
/// one rank is much faster than sorting them all. The [spared] largest ones are
/// left out.
double quantileOf(Float64List values, double q, {int spared = 0}) {
  final n = values.length - spared;
  final x = q * (n - 1);
  final i = x.floor();
  _place(values, i);
  final low = values[i];
  if (i + 1 >= n) return low;
  var next = double.infinity;
  for (var k = i + 1; k < values.length; k++) {
    if (values[k] < next) next = values[k];
  }
  return between(low, next, x - i);
}

/// Puts the value of rank [k] at its place, the smaller ones before it and the
/// larger ones after (Hoare, 1961).
void _place(Float64List v, int k) {
  var low = 0, high = v.length - 1;
  while (low < high) {
    final pivot = middleOf(v[low], v[(low + high) >> 1], v[high]);
    var i = low, j = high;
    while (i <= j) {
      while (v[i] < pivot) {
        i++;
      }
      while (v[j] > pivot) {
        j--;
      }
      if (i > j) break;
      final t = v[i];
      v[i++] = v[j];
      v[j--] = t;
    }
    if (k <= j) {
      high = j;
    } else if (k >= i) {
      low = i;
    } else {
      return;
    }
  }
}

/// The median absolute deviation around [centre], not scaled.
double mad(List<num> values, double centre) =>
    median([for (final v in values) (v - centre).abs()]..sort());

/// The middle one of three numbers.
double middleOf(double a, double b, double c) =>
    math.max(math.min(a, b), math.min(math.max(a, b), c));

/// Real peaks also last two or three samples: to be taken for a fault, a run has
/// to stand this many times further than a value alone.
const runTimes = 4;

/// The slope drawn around place [i] by the three values on each side. The value
/// itself is left out, so that it cannot bend it.
double slopeAt(List<double> x, int i) => middleOf(
  (x[i + 1] - x[i - 1]) / 2,
  (x[i + 2] - x[i - 2]) / 4,
  (x[i + 3] - x[i - 3]) / 6,
);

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
