import 'rules.dart';

/// What came out of the sensor: when, and how much. Null when it said nothing.
typedef Sample = (DateTime time, double? value);

/// How far a reading can be trusted.
enum Quality {
  /// Every active check passed.
  good(1),

  /// Nobody vouches for it yet: there was too little data to learn from.
  unchecked(2),

  /// Something looks wrong, but not enough to be sure. The value is kept, and
  /// counts in the results, except when it only repeats a time.
  suspect(3),

  /// There is no usable value, or it is surely wrong. It is left out of the
  /// results.
  refused(4);

  const Quality(this.qartod);

  /// The matching flag of the QARTOD manuals, used in oceanography.
  final int qartod;
}

/// Why a reading is suspect, refused or unchecked.
enum Reason {
  /// The sensor gave nothing, or a value that is not a number.
  missing('no value', Quality.refused),

  /// The value is infinite.
  notFinite('infinite value', Quality.refused),

  /// The value is a code that means "nothing", such as -999.
  placeholder('placeholder code', Quality.refused),

  /// The value could be such a code, or could be real, as 999 often is.
  maybePlaceholder('may mean "nothing"', Quality.suspect),

  /// The value is outside the declared range.
  outOfRange('out of range', Quality.refused),

  /// The reading is dated before the one that precedes it.
  timeBackwards('time goes backwards', Quality.refused),

  /// The reading has the same time as the one that precedes it.
  timeRepeated('time repeated', Quality.suspect),

  /// The value jumps away from its neighbours, then comes back.
  spike('spike', Quality.suspect),

  /// The same value has been repeated for longer than this signal ever does.
  stuck('stuck value', Quality.suspect),

  /// The rules are still being learned.
  learning('still learning', Quality.unchecked),

  /// Too little of the window was really measured.
  lowCoverage('too little measured', Quality.refused);

  const Reason(this.label, this.quality);

  /// A few plain words, for a report or a screen.
  final String label;

  /// The quality this reason leads to, unless [Rules.leaveOut] refuses the
  /// value: a sure [spike] and a [maybePlaceholder] with the usual choice, a
  /// [stuck] value and any [spike] with [LeaveOut.marked].
  final Quality quality;
}

/// A value that says where it comes from, whether it can be trusted, and why
/// it is missing when it is missing.
final class Reading {
  /// Creates a reading. Most of the time a gate, an audit or a summary does it.
  ///
  /// Without a [quality], a value is good and an absence is refused.
  const Reading({
    required this.time,
    required this.value,
    this.raw,
    Quality? quality,
    this.reasons = const [],
    this.source,
    this.silence,
    this.method,
    this.coverage,
  }) : quality = quality ?? (value == null ? Quality.refused : Quality.good);

  /// When it was measured. For a summary, the end of the window. A gate and an
  /// audit always give it in UTC.
  final DateTime time;

  /// The value, or null when it is refused. Never zero by default.
  final double? value;

  /// What the sensor said, even when it is refused.
  final double? raw;

  /// How far it can be trusted.
  final Quality quality;

  /// Why it is not good. Empty when it is.
  final List<Reason> reasons;

  /// The sensor it comes from, if you named it.
  final String? source;

  /// How long the sensor was silent just before, when that is unusual.
  final Duration? silence;

  /// The key of the method that produced it, for a calculated value.
  final String? method;

  /// For a calculated value, the share of the window really measured, 0 to 1.
  final double? coverage;

  /// Whether every active check passed.
  bool get isGood => quality == Quality.good;

  /// The flag used by QARTOD, where 9 means missing.
  int get qartod => reasons.contains(Reason.missing) ? 9 : quality.qartod;

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'time': time.toIso8601String(),
    'value': value,
    if (raw != value && (raw?.isFinite ?? false)) 'raw': raw,
    'quality': quality.name,
    if (reasons.isNotEmpty) 'reasons': [for (final r in reasons) r.name],
    'source': ?source,
    if (silence != null) 'silence_s': silence!.inMicroseconds / 1e6,
    'method': ?method,
    'coverage': ?coverage,
  };

  @override
  String toString() {
    final why = reasons.isEmpty
        ? ''
        : ' (${reasons.map((r) => r.label).join(', ')})';
    final from = source == null ? '' : ' from $source';
    return '${value ?? 'nothing'}$from: ${quality.name}$why';
  }
}
