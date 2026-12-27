/// How a number is obtained, and what allows it.
final class Method {
  /// Declares a method. It needs a published [source], a stated [choice], or
  /// both. With neither, nobody can check the number, so this throws.
  Method(this.key, {required this.meaning, this.source, this.choice}) {
    if (key.trim().isEmpty || meaning.trim().isEmpty) {
      throw ArgumentError('A method needs a key and a meaning.');
    }
    if ((source ?? '').trim().isEmpty && (choice ?? '').trim().isEmpty) {
      throw ArgumentError.value(
        key,
        'key',
        'A method needs a published source or a stated choice',
      );
    }
  }

  /// The short name readings refer to, such as `spike.hampel`.
  final String key;

  /// What it does, in one or two sentences.
  final String meaning;

  /// The publication it comes from.
  final String? source;

  /// What is a decision of the author rather than a published rule.
  final String? choice;

  /// A plain map, ready for `jsonEncode`.
  Map<String, Object?> toJson() => {
    'key': key,
    'meaning': meaning,
    'source': ?source,
    'choice': ?choice,
  };
}

/// Every method of this package, so that a number can be traced back.
final List<Method> methods = List.unmodifiable([
  Method(
    'cadence.median',
    meaning: 'The usual time between two samples is the median interval.',
    choice: 'A median rather than a mean, so that gaps do not count.',
  ),
  Method(
    'gap.limit',
    meaning:
        'A silence is a gap beyond 2.5 usual intervals, or beyond 6 robust '
        'standard deviations of the interval if that is longer.',
    choice:
        'Both figures are ours. If more than 5% of intervals exceed the '
        'limit, or if they vary by more than 30%, the signal is irregular '
        'by nature and the limit becomes 3 times the 99th percentile.',
  ),
  Method(
    'spike.hampel',
    meaning:
        'A value is a spike when it lies too far from the median of its '
        'neighbours, counted in robust standard deviations (1.4826 times '
        'the median absolute deviation).',
    source:
        'Hampel, 1974, J Am Stat Assoc, 69(346). Pearson, 2002, IEEE Trans '
        'Control Syst Technol, 10(1), for its use on time series.',
    choice:
        'Three neighbours on each side. The limit is 1.5 times the 99th '
        'percentile of the usual distance, kept between 3 and 5. A value with '
        'too few neighbours between two silences is held against what came '
        'before, with room for the usual step at each missing sample. The '
        'deviation is never taken smaller than the usual step from one sample '
        'to the next, or the usual noise. On a signal that slopes, the slope '
        'drawn by the neighbours is taken out first, when that shows a jump a '
        'quarter smaller at least.',
  ),
  Method(
    'stuck.geometric',
    meaning:
        'If each sample repeats the previous one with a stable probability '
        'p, a run of n repeats has probability p to the power n. A longer '
        'run than one chance in a million is a stuck value.',
    source:
        'Schilling, 1990, Coll Math J, 21(3), 196-207, on the longest run '
        'of equal results.',
    choice:
        'One in a million is ours, and so is the floor: 5 samples, and 3 '
        'times the longest usual run. The longest 1% of runs are left out '
        'of the estimate, because one of them may be the fault. A run '
        'that comes back at the same value is taken for a calm moment, and '
        'so is a run that ends by a single step when the noise is smaller '
        'than the resolution. The limit then becomes '
        '3 times that run. The value where '
        'the signal rests at least half of the time is not judged.',
  ),
  Method(
    'placeholder.known',
    meaning:
        'A value is a placeholder when it is a code known to mean '
        '"nothing", lies more than 10 interquartile ranges away from the '
        'other values, and the signal does not usually go half as far.',
    choice:
        'The list of codes and the distance are ours. Codes that a sensor '
        'may really measure, such as 999, only make the value suspect.',
  ),
  Method(
    'mean.time_weighted',
    meaning:
        'Each value counts for the time until the next one. A value before '
        'a gap counts for one usual interval, never for the gap.',
    choice:
        'Suspect and refused values are left out, and their time counts as '
        'not measured.',
  ),
  Method(
    'extreme.minimum',
    meaning: 'The smallest value of the window.',
    choice: 'Suspect and refused values are left out.',
  ),
  Method(
    'extreme.maximum',
    meaning: 'The largest value of the window.',
    choice: 'Suspect and refused values are left out.',
  ),
]);
