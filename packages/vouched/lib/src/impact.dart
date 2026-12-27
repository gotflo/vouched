import 'reading.dart';
import 'summary.dart';
import 'words.dart';

/// What the checks change to a result: the same window summed up twice, with
/// every number the sensor gave, then with the values that can be used.
final class Impact {
  /// Compares a window [before] and [after] the checks.
  const Impact(this.before, this.after);

  /// The window with every number the sensor gave.
  final Summary before;

  /// The window without the values that failed a check.
  final Summary after;

  List<(String, Reading, Reading)> get _results => [
    ('mean', before.mean, after.mean),
    ('highest', before.max, after.max),
    ('lowest', before.min, after.min),
  ];

  /// Each result that changes, in plain words. Empty when none does.
  List<String> get changes => [
    for (final (name, a, b) in _results)
      if (a.value case final was? when b.value == null)
        '$name: none, instead of ${number(was)}'
      else if ((a.value, b.value) case (
        final was?,
        final now?,
      ) when number(was) != number(now))
        '$name: ${number(now)} instead of ${number(was)}',
  ];

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    for (final (name, a, b) in _results)
      name: {'before': _finite(a.value), 'after': _finite(b.value)},
  };

  // JSON has no word for a mean too large to be written.
  static double? _finite(double? v) => v != null && v.isFinite ? v : null;

  @override
  String toString() => changes.isEmpty
      ? 'The checks change no result in a visible way'
      : changes.join('\n');
}
