/// A number short enough to read, without a useless decimal.
String number(double v) {
  final size = v.abs();
  if (size < 1e7 && (size >= 100 || v == v.roundToDouble())) {
    return '${v.round()}';
  }
  final t = v.toStringAsPrecision(3);
  if (t.contains('e') || !t.contains('.')) return t;
  return t.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// A value as the sensor gave it, with all its digits.
String exact(double v) {
  final t = '$v';
  return t.endsWith('.0') ? t.substring(0, t.length - 2) : t;
}

/// A duration in its most natural unit.
String span(Duration d) {
  final s = d.inMicroseconds / 1e6;
  if (s < 1) return '${number(s * 1000)} ms';
  if (s < 120) return '${number(s)} s';
  if (s < 7200) return '${number(s / 60)} min';
  if (s < 172800) return '${number(s / 3600)} h';
  return '${number(s / 86400)} days';
}

/// A share between 0 and 1, as a percentage that never rounds up to 100.
String percent(double share) {
  final p = share * 100;
  if (p > 0 && p < 0.1) return 'under 0.1%';
  final short = p.toStringAsFixed(1);
  if (p < 100 && short == '100.0') return 'over 99.9%';
  return '${short.replaceFirst('.0', '')}%';
}
