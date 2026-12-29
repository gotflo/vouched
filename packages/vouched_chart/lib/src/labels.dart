import 'dart:ui' show TextDirection;

import 'package:vouched/vouched.dart';

import 'fault.dart';
import 'numbers.dart';

/// Every word of the chart, and the way it writes numbers and times.
///
/// English and French come ready, and the names of the faults can be yours:
///
/// ```dart
/// const VouchedLabels.fr(spike: 'Pic', placeholder: 'Débranché')
/// ```
///
/// To change any other word, extend [VouchedEnglish] or [VouchedFrench]. For
/// another language, extend this class.
abstract class VouchedLabels {
  /// For a language of your own.
  const VouchedLabels();

  /// The words in English.
  const factory VouchedLabels.en({
    String? spike,
    String? stuck,
    String? gap,
    String? placeholder,
  }) = VouchedEnglish;

  /// The words in French.
  const factory VouchedLabels.fr({
    String? spike,
    String? stuck,
    String? gap,
    String? placeholder,
  }) = VouchedFrench;

  /// Which way the words on the drawing are read. Time always goes to the right.
  TextDirection get direction => TextDirection.ltr;

  /// The name of a fault. Null is a gap.
  String fault(Reason? reason);

  /// Why this fault was called one, in a few short sentences, with whether it
  /// counts in the mean. [value] is what the sensor said, already written, with
  /// its unit. [rules] are the settings in use.
  String explain(Fault fault, String value, Rules rules);

  /// What stands above the mean.
  String get mean;

  /// The same, when doubtful values hold more than a twentieth of the time.
  String get doubtfulMean;

  /// The same, when there are too few samples to learn what is normal.
  String get uncheckedMean;

  /// The one of these three that suits what `vouched` says of the mean.
  String meanOf(Quality? quality) => switch (quality) {
    Quality.suspect => doubtfulMean,
    Quality.unchecked => uncheckedMean,
    _ => mean,
  };

  /// What stands above the number, live.
  String get last;

  /// The mean of everything, faults included, beside the checked one.
  String everything(String value);

  /// Instead of the mean, when too little was really measured.
  String get tooLittle;

  /// The share of the time that was really measured.
  String measured(String share);

  /// The share of good values, for the ribbon.
  String good(String share);

  /// Live, while there is too little to judge.
  String get learning;

  /// Live, once the chart judges.
  String get following;

  /// Live, when no sample comes any more. [length] is how long it has lasted.
  String silent(String length);

  /// A good value under the pointer.
  String get goodValue;

  /// A value too recent to be judged.
  String get pending;

  /// The panel when nothing is selected: a title, then a sentence.
  (String, String) get invitation;

  /// The panel when the signal has no fault.
  (String, String) get allGood;

  /// The panel when there are too few samples to learn what is normal.
  (String, String) get unchecked;

  /// When there is no sample at all.
  String get empty;

  /// Writes a number.
  String number(double value, int decimals);

  /// Writes a share, from 0 to 1.
  String percent(double share);

  /// A value and its unit.
  String withUnit(String value, String unit) =>
      unit.isEmpty || value.isEmpty ? value : '$value\u00a0$unit';

  /// Writes a length of time, such as 5.1 h.
  String span(Duration length) {
    final s = length.inMicroseconds / 1e6;
    final (v, unit) = switch (s) {
      >= 172800 => (s / 86400, days),
      >= 5400 => (s / 3600, 'h'),
      >= 90 => (s / 60, 'min'),
      >= 1 || 0 => (s, 's'),
      _ => (s * 1000, 'ms'),
    };
    final precise = v < 10 && (v - v.roundToDouble()).abs() >= 0.05;
    return withUnit(number(v, precise ? 1 : 0), unit);
  }

  /// The unit of a length counted in days.
  String get days;

  /// A mark of the axis of time. [step] is the time between two marks.
  String mark(DateTime time, Duration step) {
    if (step.inDays >= 365) return '${time.year}';
    if (step.inDays >= 28) return month(time);
    if (step.inHours >= 24 ||
        (time.hour == 0 &&
            time.minute == 0 &&
            time.second == 0 &&
            time.millisecond == 0)) {
      return step.inDays >= 3 ? shortDate(time) : day(time);
    }
    if (step.inSeconds >= 60) return clock(time);
    if (step.inMilliseconds >= 1000) return precise(time);
    return withUnit(
      number(
        time.second + time.millisecond / 1000 + time.microsecond / 1e6,
        step.inMilliseconds >= 100 ? 1 : 3,
      ),
      's',
    );
  }

  /// A day of the week and its number, such as Mon 4.
  String day(DateTime time);

  /// A day and its month, such as May 4.
  String shortDate(DateTime time);

  /// Both, such as Mon May 4.
  String date(DateTime time);

  /// A month and its year.
  String month(DateTime time);

  /// An hour and its minutes.
  String clock(DateTime time);

  /// The same, down to the second.
  String precise(DateTime time) =>
      '${time.hour}:${_two(time.minute)}:${_two(time.second)}';

  /// A day and an hour, for the panel and the pointer.
  String moment(DateTime time) =>
      '${date(time)}, ${time.second == 0 ? clock(time) : precise(time)}';

  /// The name of a fault and how many there are.
  String counted(String name, int count) => '$name: $count';

  /// What a screen reader says of the whole chart, never empty. The [title] may
  /// be. Unless the signal was [judged], it does not say that all is well.
  String summary(
    String title,
    Map<Reason?, int> faults, {
    bool judged = true,
  }) => [
    if (title.isNotEmpty) title,
    if (faults.isEmpty) judged ? allGood.$1 : unchecked.$1,
    for (final e in faults.entries) counted(fault(e.key), e.value),
  ].join(', ');
}

String _two(int n) => '$n'.padLeft(2, '0');

/// The words in English. Extend it to change some of them:
///
/// ```dart
/// class MyWords extends VouchedEnglish {
///   const MyWords();
///
///   @override
///   String get mean => 'Average';
/// }
/// ```
class VouchedEnglish extends VouchedLabels {
  /// The usual words, with your own names for the faults.
  const VouchedEnglish({this.spike, this.stuck, this.gap, this.placeholder});

  /// Your name for a fault, or null for the usual one.
  final String? spike, stuck, gap, placeholder;

  @override
  String fault(Reason? reason) => switch (reason) {
    null => gap ?? 'Gap',
    Reason.spike => spike ?? 'Spike',
    Reason.stuck => stuck ?? 'Stuck value',
    Reason.placeholder => placeholder ?? 'Placeholder code',
    Reason.maybePlaceholder => 'Maybe a code',
    Reason.missing => 'No value',
    Reason.notFinite => 'Infinite value',
    Reason.outOfRange => 'Out of range',
    Reason.timeBackwards => 'Time goes back',
    Reason.timeRepeated => 'Time repeated',
    Reason.learning => 'Learning',
    Reason.lowCoverage => tooLittle,
  };

  @override
  String explain(Fault fault, String value, Rules rules) {
    final n = fault.count, many = n > 1;
    final samples = many ? '$n samples' : '1 sample';
    final out = switch ((fault.leftOut, many)) {
      (true, true) => ' These $n samples are left out of the mean.',
      (true, false) => ' This sample is left out of the mean.',
      (false, true) => ' These $n samples still count in the mean.',
      (false, false) => ' This sample still counts in the mean.',
    };
    return switch (fault.reason) {
      null => switch (rules.cadence) {
        final c? =>
          'No usable value for ${span(fault.length)}, when one comes every ${span(c)}. Nothing is made up to fill it.',
        null =>
          'No usable value for ${span(fault.length)}. Nothing is made up to fill it.',
      },
      Reason.spike =>
        '$value, far from its neighbors, then the signal comes back.$out',
      Reason.stuck => switch (rules.stuckAfter) {
        final most? =>
          'The value stays at $value. This signal rarely holds one value for more than $most samples in a row.$out',
        null => 'The value stays at $value.$out',
      },
      Reason.placeholder => '$value is a code that means "nothing".$out',
      Reason.maybePlaceholder =>
        '$value may be a code that means "nothing", or a real value.$out',
      Reason.missing => 'The sensor sent $samples with no value.',
      Reason.notFinite => 'The sensor sent an infinite value.$out',
      Reason.outOfRange => '$value is outside of ${_range(rules)}.$out',
      Reason.timeBackwards => 'Dated earlier than the sample before it.$out',
      Reason.timeRepeated => 'Same time as the sample before it.$out',
      Reason.learning || Reason.lowCoverage => '',
    };
  }

  String _range(Rules rules) => switch ((rules.min, rules.max)) {
    (final a?, final b?) => 'what you declared, ${_short(a)} to ${_short(b)}',
    (final a?, null) => 'what you declared, ${_short(a)} or more',
    (null, final b?) => 'what you declared, ${_short(b)} or less',
    _ => 'what is possible',
  };

  String _short(double v) => number(v, usefulDecimals([v], 0));

  @override
  String get mean => 'Mean, checked';
  @override
  String get doubtfulMean => 'Mean, doubtful values included';
  @override
  String get uncheckedMean => 'Mean, not checked';
  @override
  String get last => 'Last good value';
  @override
  String everything(String value) => 'raw: $value';
  @override
  String get tooLittle => 'Too little measured';
  @override
  String measured(String share) => '$share of the time really measured';
  @override
  String good(String share) => '$share good values';
  @override
  String get learning => 'Learning what is normal';
  @override
  String get following => 'Following the sensor live';
  @override
  String silent(String length) => 'Silent for $length';
  @override
  String get goodValue => 'Good value';
  @override
  String get pending => 'Verdict to come';
  @override
  (String, String) get invitation => (
    'Tap a fault to know why',
    'The chart says what is wrong, when, and whether it counts in the mean.',
  );
  @override
  (String, String) get allGood =>
      ('No fault found', 'Every value passed the checks.');
  @override
  (String, String) get unchecked =>
      ('Too few samples to judge', 'It takes 30 to learn what is normal.');
  @override
  String get empty => 'No sample to show';
  @override
  String get days => 'days';

  @override
  String number(double value, int decimals) =>
      grouped(value, decimals, point: '.', apart: ',');
  @override
  String percent(double share) {
    final (v, decimals) = honestPercent(share);
    return '${number(v, decimals)}%';
  }

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  String day(DateTime time) => '${_days[time.weekday - 1]} ${time.day}';
  @override
  String shortDate(DateTime time) => '${_months[time.month - 1]} ${time.day}';
  @override
  String date(DateTime time) => '${_days[time.weekday - 1]} ${shortDate(time)}';
  @override
  String month(DateTime time) => '${_months[time.month - 1]} ${time.year}';
  @override
  String clock(DateTime time) => '${time.hour}:${_two(time.minute)}';
}

/// The words in French. Extend it to change some of them.
class VouchedFrench extends VouchedLabels {
  /// The usual words, with your own names for the faults.
  const VouchedFrench({this.spike, this.stuck, this.gap, this.placeholder});

  /// Your name for a fault, or null for the usual one.
  final String? spike, stuck, gap, placeholder;

  @override
  String fault(Reason? reason) => switch (reason) {
    null => gap ?? 'Trou',
    Reason.spike => spike ?? 'Saut',
    Reason.stuck => stuck ?? 'Valeur figée',
    Reason.placeholder => placeholder ?? 'Code de panne',
    Reason.maybePlaceholder => 'Code possible',
    Reason.missing => 'Valeur absente',
    Reason.notFinite => 'Valeur infinie',
    Reason.outOfRange => 'Hors limites',
    Reason.timeBackwards => 'Heure qui recule',
    Reason.timeRepeated => 'Heure répétée',
    Reason.learning => 'Apprentissage',
    Reason.lowCoverage => tooLittle,
  };

  @override
  String explain(Fault fault, String value, Rules rules) {
    final n = fault.count, many = n > 1;
    final samples = many ? '$n mesures' : '1 mesure';
    final out = switch ((fault.leftOut, many)) {
      (true, true) => ' Ces $n mesures sont écartées de la moyenne.',
      (true, false) => ' Cette mesure est écartée de la moyenne.',
      (false, true) => ' Ces $n mesures comptent encore dans la moyenne.',
      (false, false) => ' Cette mesure compte encore dans la moyenne.',
    };
    return switch (fault.reason) {
      null => switch (rules.cadence) {
        final c? =>
          "Aucune valeur utilisable pendant ${span(fault.length)}, alors qu'il en vient une toutes les ${span(c)}. Rien n'est inventé pour combler le trou.",
        null =>
          "Aucune valeur utilisable pendant ${span(fault.length)}. Rien n'est inventé pour combler le trou.",
      },
      Reason.spike =>
        '$value, loin de ses voisines, puis le signal revient.$out',
      Reason.stuck => switch (rules.stuckAfter) {
        final most? =>
          'La valeur reste à $value. Ce signal garde rarement la même valeur plus de $most mesures de suite.$out',
        null => 'La valeur reste à $value.$out',
      },
      Reason.placeholder =>
        '$value est un code qui veut dire «\u00a0rien\u00a0».$out',
      Reason.maybePlaceholder =>
        '$value est peut-être un code qui veut dire «\u00a0rien\u00a0», ou une vraie valeur.$out',
      Reason.missing => 'Le capteur a envoyé $samples sans valeur.',
      Reason.notFinite => 'Le capteur a envoyé une valeur infinie.$out',
      Reason.outOfRange => '$value sort ${_range(rules)}.$out',
      Reason.timeBackwards => 'Datée avant la mesure qui la précède.$out',
      Reason.timeRepeated => 'Même heure que la mesure qui la précède.$out',
      Reason.learning || Reason.lowCoverage => '',
    };
  }

  String _range(Rules rules) => switch ((rules.min, rules.max)) {
    (final a?, final b?) =>
      'des limites données, de ${_short(a)} à ${_short(b)}',
    (final a?, null) => 'des limites données, ${_short(a)} au moins',
    (null, final b?) => 'des limites données, ${_short(b)} au plus',
    _ => 'du possible',
  };

  String _short(double v) => number(v, usefulDecimals([v], 0));

  @override
  String get mean => 'Moyenne vérifiée';
  @override
  String get doubtfulMean => 'Moyenne, valeurs douteuses comprises';
  @override
  String get uncheckedMean => 'Moyenne non vérifiée';
  @override
  String get last => 'Dernière bonne valeur';
  @override
  String everything(String value) => 'brute\u00a0: $value';
  @override
  String get tooLittle => 'Trop peu de mesures';
  @override
  String measured(String share) => '$share du temps vraiment mesuré';
  @override
  String good(String share) => '$share de bonnes valeurs';
  @override
  String get learning => 'Apprend ce qui est normal';
  @override
  String get following => 'Suit le capteur en direct';
  @override
  String silent(String length) => 'Muet depuis $length';
  @override
  String get goodValue => 'Bonne valeur';
  @override
  String get pending => 'Verdict à venir';
  @override
  (String, String) get invitation => (
    'Touche un défaut pour savoir pourquoi',
    'Le graphique dit ce qui cloche, quand, et si ça compte dans la moyenne.',
  );
  @override
  (String, String) get allGood =>
      ('Aucun défaut trouvé', 'Chaque valeur a passé les contrôles.');
  @override
  (String, String) get unchecked => (
    'Trop peu de mesures pour juger',
    'Il en faut 30 pour apprendre ce qui est normal.',
  );
  @override
  String get empty => 'Aucune mesure à montrer';
  @override
  String get days => 'jours';

  @override
  String number(double value, int decimals) =>
      grouped(value, decimals, point: ',', apart: '\u00a0');
  @override
  String percent(double share) {
    final (v, decimals) = honestPercent(share);
    return '${number(v, decimals)}\u00a0%';
  }

  static const _days = [
    'lundi',
    'mardi',
    'mercredi',
    'jeudi',
    'vendredi',
    'samedi',
    'dimanche',
  ];
  static const _months = [
    'janv.', 'févr.', 'mars', 'avril', 'mai', 'juin', //
    'juill.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
  ];

  @override
  String day(DateTime time) => '${_days[time.weekday - 1]} ${time.day}';
  @override
  String shortDate(DateTime time) => '${time.day} ${_months[time.month - 1]}';
  @override
  String date(DateTime time) => '${_days[time.weekday - 1]} ${shortDate(time)}';
  @override
  String month(DateTime time) => '${_months[time.month - 1]} ${time.year}';
  @override
  String clock(DateTime time) => time.minute == 0
      ? '${time.hour}\u00a0h'
      : '${time.hour}\u00a0h\u00a0${_two(time.minute)}';

  @override
  String counted(String name, int count) => '$name\u00a0: $count';
}
