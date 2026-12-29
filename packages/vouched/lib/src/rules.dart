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

  /// What it is about: `constant`, `steady`, `zero`, `code`, `rests`, `peaks`,
  /// `many_spikes`, `short_events`, `events`, `summer_time`, `clock`, `order`,
  /// `two_sensors` or `direction`. This name never changes, so that a program
  /// can write its own sentence.
  final String about;

  /// The question, in plain English.
  final String text;

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {'about': about, 'text': text};

  @override
  String toString() => text;
}

/// What is left out of the results, among the values marked. The others stay in,
/// marked, for a person to look at.
enum LeaveOut {
  /// Nothing more than what cannot be used, such as a known code for "nothing".
  nothing,

  /// What is surely wrong: a spike far beyond the limit that comes back at once
  /// and is rare, or a value that looks like a code. A stuck value stays in,
  /// since a calm signal can look the same.
  sure,

  /// Everything that is marked.
  marked,
}

/// How many times beyond its limit a spike stands when it is surely one. On two
/// networks of real sensors, the results got better with anything from 5 to 15.
const sureSpike = 5;

/// And how many times farther than the farthest of its neighbours.
const sureReach = 3;

/// A value that lies between this part of the way and the rest of it, next to a
/// spike, says that the signal went there and came back: nothing is sure.
const halfway = 0.2;

/// A signal that stands far away this many times on the same side, and more than
/// once in this many samples, is telling something: a door, a shower, an effort.
const fewestEvents = 3, eventsIn = 2000;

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
    this.longest = 3,
    this.sure = true,
  }) : assert(limit > 0 && floor >= 0),
       assert(longest >= 1),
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

  /// The longest run of wrong values looked for as a whole, never longer than
  /// [after]. With 1, each value is judged alone.
  final int longest;

  /// Whether a spike can be sure at all. False when they come so often that they
  /// may be the way this signal speaks, or when it rests at one value: they are
  /// then marked, and kept in the results until a person answers.
  final bool sure;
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
    this.leaveOut = LeaveOut.sure,
    this.learned = true,
    List<Setting>? settings,
    this.questions = const [],
  }) : _settings = settings;

  /// Reads back what [toJson] wrote, so that a program can keep what it has
  /// learned. Throws a [FormatException] if [json] is something else, or holds
  /// a name that is not known: a check misspelt would be off without a word.
  ///
  /// A map written by hand may leave `learned` out: it is then true as soon
  /// as the map holds one rule, and false for an empty map.
  factory Rules.fromJson(Map<String, Object?> json) {
    T? get<T>(Map<String, Object?> from, String key) => switch (from[key]) {
      null => null,
      final T v => v,
      final v => throw FormatException(
        '"$key" cannot be ${v is String ? 'the text "$v"' : v}.',
      ),
    };
    T need<T>(Map<String, Object?> from, String key) =>
        get<T>(from, key) ?? (throw FormatException('"$key" is missing.'));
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
    void only(Map<String, Object?> from, Set<String> known) {
      for (final key in from.keys) {
        if (!known.contains(key)) throw FormatException('"$key" is not known.');
      }
    }

    final spike = get<Map<String, Object?>>(json, 'spike');
    only(json, _names);
    if (spike != null) only(spike, _spikeNames);
    void atLeast(Map<String, Object?> from, String key, num least) {
      final v = get<num>(from, key);
      if (v != null && !(v.isFinite && v >= least)) {
        throw FormatException('"$key" cannot be $v.');
      }
    }

    atLeast(json, 'cadence_s', 1e-6);
    atLeast(json, 'gap_s', 1e-6);
    if (spike != null) {
      atLeast(spike, 'limit', 1e-6);
      atLeast(spike, 'floor', 0);
      for (final key in const ['before', 'after']) {
        atLeast(spike, key, 0);
      }
      atLeast(spike, 'longest', 1);
      if ((get<int>(spike, 'before') ?? 3) + (get<int>(spike, 'after') ?? 3) <
          4) {
        throw const FormatException('A spike needs four neighbours or more.');
      }
    }
    final out = get<String>(json, 'leave_out');
    if (out != null && !LeaveOut.values.asNameMap().containsKey(out)) {
      throw FormatException('"leave_out" cannot be $out.');
    }
    final min = number('min'), max = number('max');
    final stay = get<int>(json, 'stuck_after');
    if (min != null && max != null && min > max) {
      throw const FormatException('"min" is larger than "max".');
    }
    if (stay != null && stay < 1) {
      throw FormatException('"stuck_after" cannot be $stay.');
    }
    return Rules(
      cadence: time('cadence_s'),
      gap: time('gap_s'),
      min: min,
      max: max,
      placeholders: codes('placeholders'),
      doubtful: codes('doubtful'),
      spike: spike == null
          ? null
          : SpikeRule(
              limit: need<num>(spike, 'limit').toDouble(),
              floor: need<num>(spike, 'floor').toDouble(),
              before: get<int>(spike, 'before') ?? 3,
              after: get<int>(spike, 'after') ?? 3,
              slope: get<bool>(spike, 'slope') ?? false,
              longest: get<int>(spike, 'longest') ?? 1,
              // Rules older than this setting say it in their own way.
              sure:
                  get<bool>(spike, 'sure') ??
                  (json['rests_at'] == null &&
                      !maps('questions').any(
                        (q) => const {
                          'many_spikes',
                          'short_events',
                        }.contains(q['about']),
                      )),
            ),
      stuckAfter: stay,
      restsAt: number('rests_at'),
      sharedTimes: get<bool>(json, 'shared_times') ?? false,
      leaveOut: LeaveOut.values.asNameMap()[out] ?? LeaveOut.sure,
      learned: get<bool>(json, 'learned') ?? json.keys.any(_checks.contains),
      settings: [
        for (final s in maps('settings'))
          Setting(
            need<String>(s, 'name'),
            Decided.values.asNameMap()[need<String>(s, 'decided')] ??
                (throw FormatException('"decided" cannot be ${s['decided']}.')),
            need<String>(s, 'because'),
            method: get<String>(s, 'method'),
          ),
      ],
      questions: [
        for (final q in maps('questions'))
          Question(need<String>(q, 'about'), need<String>(q, 'text')),
      ],
    );
  }

  static const _checks = {
    'cadence_s', 'gap_s', 'min', 'max', 'placeholders', 'doubtful', 'spike', //
    'stuck_after',
  };
  static const _names = {
    ..._checks, 'learned', 'rests_at', 'shared_times', 'leave_out', //
    'settings', 'questions',
  };
  static const _spikeNames = {
    'limit', 'floor', 'before', 'after', 'slope', 'longest', 'sure', //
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

  /// Values that look like a code for "nothing", and could still be real. They
  /// are left out of the results, unless [leaveOut] says to keep them.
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

  /// What is left out of the results, among the values marked.
  final LeaveOut leaveOut;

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
  ///
  /// A set of codes replaces the one learned. To add a code, start from it:
  /// `placeholders: {...rules.placeholders, -200}`. To turn a check off, take its
  /// name out of [toJson], and read the rest with [Rules.fromJson].
  Rules copyWith({
    Duration? cadence,
    Duration? gap,
    double? min,
    double? max,
    Set<double>? placeholders,
    Set<double>? doubtful,
    SpikeRule? spike,
    int? stuckAfter,
    LeaveOut? leaveOut,
  }) {
    checkRange(min ?? this.min, max ?? this.max);
    if (stuckAfter != null && stuckAfter < 1) {
      throw ArgumentError.value(stuckAfter, 'stuckAfter', 'Must be 1 or more');
    }
    for (final d in [cadence, gap]) {
      if (d != null && d <= Duration.zero) {
        throw ArgumentError('A duration is not above zero.');
      }
    }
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
      leaveOut: leaveOut ?? this.leaveOut,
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
      'placeholder' =>
        'said to mean "nothing": ${placeholders.map(exact).join(', ')}',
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
        'longest': s.longest,
        if (!s.sure) 'sure': false,
      },
    'stuck_after': ?stuckAfter,
    'rests_at': ?restsAt,
    if (sharedTimes) 'shared_times': true,
    'leave_out': leaveOut.name,
    'settings': [for (final s in settings) s.toJson()],
    if (questions.isNotEmpty)
      'questions': [for (final q in questions) q.toJson()],
  };
}

/// The [now] rules, with the stay allowed by the ones used [before] when it is
/// longer. The question that came with it stays too: a sensor that froze twice
/// on its first day may freeze again as long as nobody answers.
Rules withLongerStay(Rules now, Rules before) {
  final long = before.stuckAfter, short = now.stuckAfter;
  if (long == null || short == null || long <= short) return now;
  return Rules(
    cadence: now.cadence,
    gap: now.gap,
    min: now.min,
    max: now.max,
    placeholders: now.placeholders,
    doubtful: now.doubtful,
    spike: now.spike,
    stuckAfter: long,
    restsAt: now.restsAt,
    sharedTimes: now.sharedTimes,
    leaveOut: now.leaveOut,
    learned: now.learned,
    settings: [
      for (final s in now.settings)
        if (s.name != 'stuck') s,
      ...before.settings.where((s) => s.name == 'stuck'),
    ],
    questions: [
      ...now.questions.where((q) => q.about != 'steady'),
      ...before.questions.where((q) => q.about == 'steady'),
    ],
  );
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
