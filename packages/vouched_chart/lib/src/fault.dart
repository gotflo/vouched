import 'package:vouched/vouched.dart';

/// Something wrong in the signal, over one sample or many.
final class Fault {
  /// Describes a fault. The chart makes them; you only read them.
  const Fault({
    required this.reason,
    required this.from,
    required this.to,
    this.count = 0,
    this.value,
    this.leftOut = true,
    DateTime? at,
  }) : at = at ?? from;

  /// What is wrong. Null for a gap, where there is no sample to blame.
  final Reason? reason;

  /// When it starts. For a gap, the last value heard before it.
  final DateTime from;

  /// When it ends. For a gap, the first value heard after it.
  final DateTime to;

  /// Where it stands on the axis: [from], unless the time itself is wrong. It
  /// is then the time of the last usable value before it.
  final DateTime at;

  /// How many samples it holds, 0 for a gap.
  final int count;

  /// What the sensor said on the first one.
  final double? value;

  /// Whether it stays out of the mean. A doubtful value stays in, unless its
  /// time is repeated or you asked for `LeaveOut.marked`.
  final bool leftOut;

  /// Whether the sensor was silent.
  bool get isGap => reason == null;

  /// How long it lasts.
  Duration get length => to.difference(from);

  @override
  bool operator ==(Object other) =>
      other is Fault &&
      other.reason == reason &&
      other.from.isAtSameMomentAs(from) &&
      other.at.isAtSameMomentAs(at);

  @override
  int get hashCode => Object.hash(
    reason,
    from.microsecondsSinceEpoch,
    at.microsecondsSinceEpoch,
  );

  @override
  String toString() =>
      'Fault(${reason?.label ?? 'gap'}, $from, $count samples)';
}
