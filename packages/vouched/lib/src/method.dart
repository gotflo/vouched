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
        'A silence is a gap beyond 2.5 usual intervals, or beyond the usual '
        'interval plus 6 robust standard deviations if that is longer.',
    choice:
        'Both figures were chosen here. If more than 5% of intervals exceed the '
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
        'before, with more room for each missing sample: after a long silence, '
        'nearly any value passes. The deviation is never taken smaller than the usual step from one sample '
        'to the next, or the usual noise. A value within 3 samples of a spike '
        'is judged again without it. On a signal that slopes, the slope '
        'drawn by the neighbours is taken out first, when that shows a spike a '
        'quarter smaller at least. When more than one sample in 20 would be '
        'marked, and half of them are values the signal takes often, the '
        'median change becomes the smallest deviation, unless it is wider '
        'than what the other values cover.',
  ),
  Method(
    'spike.sure',
    meaning:
        'A spike is surely wrong, and left out, when it stands 5 times beyond '
        'its limit from the values before and after it, 3 times farther than '
        'the farthest of them, and comes back at once: no neighbour lies '
        'between a fifth and four fifths of the way.',
    choice:
        'The figures are mine, tried on real sensors. Nothing is sure in a '
        'signal that rests at one value, or whose short peaks keep coming '
        'back, or with more than one value in 20 marked as a spike. Nor in one '
        'that goes that far 3 times or more on the same side, and more than '
        'once in 2,000 samples: these may be events.',
  ),
  Method(
    'spike.run',
    meaning:
        'Two or three wrong values in a row spread their window, and hide one '
        'another. They are spikes together when the whole run leaves the '
        'range between what comes before and what comes after.',
    source:
        'Davies and Gather, 1993, J Am Stat Assoc, 88(423), on outliers that '
        'mask one another. Fried, 2004, J Nonparametr Stat, 16, 313-328, '
        'takes them out of a signal with trends in another way.',
    choice:
        'The rule was made here. The run has to stand 4 times further than a value '
        'alone, because real peaks also last two or three samples. It is not '
        'used on a signal at rest, such as rain, nor when five runs or more '
        'have the same size: a pump that starts is not a fault.',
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
        'One in a million was chosen here, and so was the floor: 5 samples, and 3 '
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
        'The list of codes and the distance were chosen here. Codes that a sensor '
        'may really measure, such as 999, are only said to be likely, and can '
        'be kept with LeaveOut.nothing. So is the lowest or the highest value, when it is a whole number that '
        'comes back 3 times at least, and stands as far, or alone: the space '
        'around it is 5 times wider than any other, and it comes after any '
        'value, not only after those near it. One that fills more than half of '
        'the signal is where it rests, unless it alone is below 0.',
  ),
  Method(
    'sight.spike',
    meaning:
        'The size of a spike of one value that the spike check sees at 9 '
        'places out of 10 in this series, worked out from the neighbours at '
        'about 2000 places.',
    source:
        'Currie, 1968, Anal Chem, 40(3), 586-593, on the limit of detection '
        'of a measurement. Baarda, 1968, Publ Geod, 2(5), on the smallest '
        'error that a test can find in a network of measurements.',
    choice:
        'Bringing it to each series of a sensor is new here. It is worked out '
        'from the rule, not from trials, and holds for a spike that falls '
        'anywhere: real faults prefer the restless moments and the edges of '
        'silences, and are seen less often.',
  ),
  Method(
    'review.effect',
    meaning:
        'The parts of the series to look at come in the order of what the '
        'doubted values change to their mean, highest or lowest value.',
    source:
        'Selective editing in official statistics ranks records in the same '
        'spirit: Di Zio and Guarnera, 2013, J Off Stat, 29.',
    choice:
        'A part is listed when a result moves by more than a tenth of what '
        'the signal usually covers in such a part.',
  ),
  Method(
    'excursion.jumps',
    meaning:
        'The signal jumps to a level far from its usual one, and does not '
        'stay. The values are kept, and listed for a person.',
    source:
        'Schmidt and others, 2023, Environ Model Softw, 169, 105809: the '
        'functions flagOffset and flagPlateau of SaQC look for the same.',
    choice:
        'Large is more than twice what the signal usually covers in a day, an '
        'hour or a minute, and more than 20 times its noise. The usual level '
        'is the median of the 30 days, hours or minutes on each side. A stay '
        'at the very start or end of the series is listed when it lasts at most '
        'a tenth of it.',
  ),
  Method(
    'mean.time_weighted',
    meaning:
        'Each value counts for the time until the next one. A value before '
        'a gap counts for one usual interval, never for the gap.',
    choice:
        'Refused values are left out, and their time counts as not measured. '
        'The mean is suspect when suspect values hold more than a twentieth '
        'of the time measured, or move it by more than a fifth of the '
        'standard deviation of the others.',
  ),
  Method(
    'extreme.minimum',
    meaning: 'The smallest value of the window.',
    choice: 'Refused values are left out. It is suspect when its value is.',
  ),
  Method(
    'extreme.maximum',
    meaning: 'The largest value of the window.',
    choice: 'Refused values are left out. It is suspect when its value is.',
  ),
]);
