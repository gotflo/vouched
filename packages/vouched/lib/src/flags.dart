import 'reading.dart';

/// A verdict is kept as a set of flags, one per reason. How they are numbered
/// never leaves the package.
extension Flag on Reason {
  /// This reason's place in the set.
  int get bit => 1 << index;
}

/// Set beside the reasons when the value is left out of the results, although
/// its reasons alone would only doubt it.
const int leftOut = 1 << 15;

/// The reasons held in [mask].
List<Reason> reasonsOf(int mask) => mask == 0
    ? const []
    : [
        for (final r in Reason.values)
          if (mask & r.bit != 0) r,
      ];

/// The worst quality held in [mask].
Quality worstOf(int mask) {
  if (mask & (refusing | leftOut) != 0) return Quality.refused;
  if (mask & doubting != 0) return Quality.suspect;
  return mask == 0 ? Quality.good : Quality.unchecked;
}

/// All the reasons that leave no usable value.
final int refusing = _all(Quality.refused);

/// All the reasons that keep the value but doubt it.
final int doubting = _all(Quality.suspect);

int _all(Quality q) =>
    Reason.values.where((r) => r.quality == q).fold(0, (m, r) => m | r.bit);
