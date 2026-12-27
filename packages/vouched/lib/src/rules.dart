import 'words.dart';

/// Who decided a setting.
enum Decided {
  /// You gave it.
  declared,

  /// It was learned from the data.
  learned,

  /// The check is off, for the reason given.
  off,
}

/// One setting, with the reason for it.
final class Setting {
  /// Creates a setting.
  const Setting(this.name, this.decided, this.because, {this.method});

  /// What it is about, such as `gap` or `spike`. This name never changes, so
  /// that a program can write its own sentence.
  final String name;

  /// Who decided it.
  final Decided decided;

  /// Why, in one plain English sentence.
  final String because;

  /// The key of the method used, if any.
  final String? method;

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'name': name,
    'decided': decided.name,
    'because': because,
    'method': ?method,
  };

  @override
  String toString() => '$name (${decided.name}): $because';
}

/// Something the data cannot settle, for a person to answer.
final class Question {
  /// Creates a question.
  const Question(this.about, this.text);

  /// What it is about: `constant`, `steady`, `zero`, `code`, `summer_time`,
  /// `clock`, `order`, `two_sensors` or `direction`. This name never changes,
  /// so that a program can write its own sentence.
  final String about;

  /// The question, in plain English.
  final String text;

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {'about': about, 'text': text};

  @override
  String toString() => text;
}

/// How spikes are looked for.
final class SpikeRule {
  /// Creates a rule. [limit] counts robust standard deviations, and [floor] is
  /// the smallest deviation allowed, in the unit of the signal.
  const SpikeRule({
    required this.limit,
    required this.floor,
    this.before = 3,
    this.after = 3,
    this.slope = false,
  }) : assert(limit > 0 && floor >= 0),
       assert(before >= 0 && after >= 0 && before + after >= 4);

  /// How many robust standard deviations make a spike.
  final double limit;

  /// The smallest standard deviation used, in the unit of the signal.
  final double floor;

  /// How many neighbours are looked at before the value.
  final int before;

  /// How many are awaited after it. This is the delay of a live verdict.
  final int after;

  /// Whether the slope drawn by the neighbours is taken out before the value
  /// is compared with them. It needs three neighbours on each side.
  final bool slope;
}

/// What a signal is checked against. Learned from data, or written by hand.
final class Rules {
  /// Writes the rules by hand. A check left null is off.
  const Rules({
    this.cadence,
    this.gap,
    this.min,
    this.max,
    this.placeholders = const {},
    this.doubtful = const {},
    this.spike,
    this.stuckAfter,
    this.restsAt,
    this.sharedTimes = false,
    this.learned = true,
    List<Setting>? settings,
    this.questions = const [],
  }) : _settings = settings;

  /// Reads back what [toJson] wrote, so that a program can keep what it has
  /// learned. Throws a [FormatException] if [json] is something else.
  ///
  /// A map written by hand may leave `learned` out: it is then true as soon
  /// as the map holds one rule, and false for an empty map.
  factory Rules.fromJson(Map<String, Object?> json) {
    T? get<T>(Map<String, Object?> from, String key) => switch (from[key]) {
      null => null,
      final T v => v,
      final v => throw FormatException('"$key" cannot be $v.'),
    };
    double? number(String key) => get<num>(json, key)?.toDouble();
    Duration? time(String key) => switch (get<num>(json, key)) {
      null => null,
      final v => Duration(microseconds: (v * 1e6).round()),
    };
    Set<double> codes(String key) => {
      for (final v in get<List<Object?>>(json, key) ?? const [])
        v is num ? v.toDouble() : throw FormatException('"$key" holds $v.'),
    };
    List<Map<String, Object?>> maps(String key) => [
      for (final v in get<List<Object?>>(json, key) ?? const [])
        v is Map<String, Object?>
            ? v
            : throw FormatException('"$key" holds $v.'),
    ];
    final spike = get<Map<String, Object?>>(json, 'spike');
    return Rules(
      cadence: time('cadence_s'),
      gap: time('gap_s'),
      min: number('min'),
      max: number('max'),
      placeholders: codes('placeholders'),
      doubtful: codes('doubtful'),
      spike: spike == null
          ? null
          : SpikeRule(
              limit: get<num>(spike, 'limit')!.toDouble(),
              floor: get<num>(spike, 'floor')!.toDouble(),
              before: get<int>(spike, 'before') ?? 3,
              after: get<int>(spike, 'after') ?? 3,
              slope: get<bool>(spike, 'slope') ?? false,
            ),
      stuckAfter: get<int>(json, 'stuck_after'),
      restsAt: number('rests_at'),
      sharedTimes: get<bool>(json, 'shared_times') ?? false,
      learned: get<bool>(json, 'learned') ?? json.keys.any(_checks.contains),
      settings: [
        for (final s in maps('settings'))
          Setting(
            get<String>(s, 'name')!,
            Decided.values.byName(get<String>(s, 'decided')!),
            get<String>(s, 'because')!,
            method: get<String>(s, 'method'),
          ),
      ],
      questions: [
        for (final q in maps('questions'))
          Question(get<String>(q, 'about')!, get<String>(q, 'text')!),
      ],
    );
  }

  static const _checks = {
    'cadence_s', 'gap_s', 'min', 'max', 'placeholders', 'doubtful', 'spike', //
    'stuck_after',
  };

  /// The usual time between two samples.
  final Duration? cadence;

  /// Beyond this silence, the signal is said to have a gap.
  final Duration? gap;

  /// Below this, a value is refused. Only you can know it.
  final double? min;

  /// Above this, a value is refused. Only you can know it.
  final double? max;

  /// Values that mean "nothing".
  final Set<double> placeholders;

  /// Values that may mean "nothing", or be real: they are kept, as suspect.
  final Set<double> doubtful;

  /// How spikes are looked for.
  final SpikeRule? spike;

  /// The longest run of identical values that is still normal.
  final int? stuckAfter;

  /// The value where the signal rests, such as 0 for rain. It can last as long
  /// as it likes.
  final double? restsAt;

  /// Whether several samples normally carry the same time, as when a fast
  /// signal is dated to the second.
  final bool sharedTimes;

  /// False while there is too little data: readings are then unchecked.
  final bool learned;

  final List<Setting>? _settings;

  /// Every setting with its reason.
  List<Setting> get settings =>
      _settings ??
      [
        rangeSetting(min, max),
        if (placeholders.isNotEmpty) _declared('placeholder'),
        for (final name in const ['cadence', 'gap', 'stuck', 'spike'])
          _declared(name),
      ];

  /// What the data cannot settle, for a person to answer.
  final List<Question> questions;

  /// The same rules with a few changes, for instance the limits of what is
  /// possible added to rules learned from data. What is not given stays.
  Rules copyWith({
    Duration? cadence,
    Duration? gap,
    double? min,
    double? max,
    Set<double>? placeholders,
    Set<double>? doubtful,
    SpikeRule? spike,
    int? stuckAfter,
  }) {
    final changed = {
      if (min != null || max != null) 'range',
      if (placeholders != null) 'placeholder',
      if (cadence != null) 'cadence',
      if (gap != null) 'gap',
      if (stuckAfter != null) 'stuck',
      if (spike != null) 'spike',
    };
    final plain = Rules(
      cadence: cadence ?? this.cadence,
      gap: gap ?? this.gap,
      min: min ?? this.min,
      max: max ?? this.max,
      placeholders: placeholders ?? this.placeholders,
      doubtful: doubtful ?? this.doubtful,
      spike: spike ?? this.spike,
      stuckAfter: stuckAfter ?? this.stuckAfter,
    );
    final kept = [
      for (final s in settings)
        if (!changed.contains(s.name)) s,
    ];
    return Rules(
      cadence: plain.cadence,
      gap: plain.gap,
      min: plain.min,
      max: plain.max,
      placeholders: plain.placeholders,
      doubtful: plain.doubtful,
      spike: plain.spike,
      stuckAfter: plain.stuckAfter,
      restsAt: restsAt,
      sharedTimes: sharedTimes,
      learned: learned,
      settings: [
        for (final s in plain.settings)
          if (changed.contains(s.name)) s,
        ...kept,
      ],
      questions: [
        for (final q in questions)
          if (q.about != 'code' || doubtful == null && placeholders == null) q,
      ],
    );
  }

  Setting _declared(String name) {
    final text = switch (name) {
      'placeholder' => '${placeholders.map(exact).join(', ')} means "nothing"',
      'cadence' when cadence != null => 'one sample every ${span(cadence!)}',
      'gap' when gap != null => 'a gap starts beyond ${span(gap!)}',
      'stuck' when stuckAfter != null =>
        'more than $stuckAfter equal values in a row are a stuck value',
      'spike' when spike != null =>
        'the limit is ${number(spike!.limit)} deviations, and never less than '
            '${number(spike!.limit * spike!.floor)} in the unit of the signal',
      _ => null,
    };
    return Setting(
      name,
      text == null ? Decided.off : Decided.declared,
      text ?? 'not given',
    );
  }

  /// A plain map, ready for `jsonEncode`. [Rules.fromJson] reads it back.
  Map<String, Object?> toJson() => {
    'learned': learned,
    if (cadence != null) 'cadence_s': cadence!.inMicroseconds / 1e6,
    if (gap != null) 'gap_s': gap!.inMicroseconds / 1e6,
    'min': ?min,
    'max': ?max,
    if (placeholders.isNotEmpty) 'placeholders': placeholders.toList(),
    if (doubtful.isNotEmpty) 'doubtful': doubtful.toList(),
    if (spike case final s?)
      'spike': {
        'limit': s.limit,
        'floor': s.floor,
        'before': s.before,
        'after': s.after,
        if (s.slope) 'slope': true,
      },
    'stuck_after': ?stuckAfter,
    'rests_at': ?restsAt,
    if (sharedTimes) 'shared_times': true,
    'settings': [for (final s in settings) s.toJson()],
    if (questions.isNotEmpty)
      'questions': [for (final q in questions) q.toJson()],
  };
}

/// What is said of the declared limits.
Setting rangeSetting(double? min, double? max) => min == null && max == null
    ? const Setting(
        'range',
        Decided.off,
        'not declared, and data alone cannot say what is physically possible',
      )
    : Setting('range', Decided.declared, switch ((min, max)) {
        (final a?, final b?) => 'from ${exact(a)} to ${exact(b)}',
        (final a?, _) => 'at least ${exact(a)}',
        (_, final b) => 'at most ${exact(b!)}',
      });

/// Stops at once when the limits make no sense.
void checkRange(double? min, double? max) {
  if (min != null && min.isNaN) throw ArgumentError.value(min, 'min');
  if (max != null && max.isNaN) throw ArgumentError.value(max, 'max');
  if (min != null && max != null && min > max) {
    throw ArgumentError('min ($min) is larger than max ($max).');
  }
}
