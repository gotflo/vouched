/// In which order a date such as 03/04/26 is written.
enum DateOrder {
  /// 03/04 is the 3rd of April.
  day,

  /// 03/04 is the 4th of March.
  month,

  /// 26-03-04 is the 4th of March 2026.
  year,
}

/// How months start in English, French, German, Spanish, Italian, Portuguese
/// and Dutch, without their accents.
const _months = {
  'jan': 1, 'gen': 1, 'ene': 1, 'fev': 2, 'feb': 2, 'mar': 3, 'mae': 3, //
  'maa': 3, 'mrt': 3, 'avr': 4, 'apr': 4, 'abr': 4, 'mai': 5, 'may': 5,
  'mag': 5, 'mei': 5, 'juin': 6, 'jun': 6, 'giu': 6, 'juil': 7, 'jul': 7,
  'lug': 7, 'aou': 8, 'aug': 8, 'ago': 8, 'sep': 9, 'set': 9, 'oct': 10,
  'okt': 10, 'ott': 10, 'out': 10, 'nov': 11, 'dec': 12, 'dez': 12, 'dic': 12,
};

const _accents = {
  '\u00E0': 'a', '\u00E1': 'a', '\u00E2': 'a', '\u00E3': 'a', '\u00E4': 'a', //
  '\u00E7': 'c', '\u00E8': 'e', '\u00E9': 'e', '\u00EA': 'e', '\u00FB': 'u',
  '\u00FC': 'u',
};

int? _month(String name) {
  final t = name.toLowerCase().split('').map((c) => _accents[c] ?? c).join();
  for (final MapEntry(:key, :value) in _months.entries) {
    // "juin" and "juil" come before "jun" and "jul".
    if (t.startsWith(key)) return value;
  }
  return null;
}

/// Zones whose letters have one meaning. HNE, HAE, HNP and HAP are those of
/// Canada in French. In minutes ahead of UTC.
const _zones = {
  'Z': 0, 'UTC': 0, 'GMT': 0, 'WET': 0, 'WEST': 60, 'CET': 60, 'CEST': 120, //
  'EET': 120, 'EEST': 180, 'JST': 540, 'EST': -300, 'HNE': -300, 'EDT': -240,
  'HAE': -240, 'MST': -420, 'MDT': -360, 'PST': -480, 'HNP': -480, 'PDT': -420,
  'HAP': -420,
};

/// Central time in America, in China or in Cuba; British or Bangladesh; India,
/// Ireland or Israel.
final _vagueZone = RegExp(r'^(.*\d)\s*(CST|BST|IST)$');

/// A date, a time, or both, found in a cell.
final class Stamp {
  Stamp._(this.date, this.time, {this.zoned = false, this.short = false});

  /// Days since 1970, or null if the cell holds no date.
  final int? date;

  /// Microseconds since midnight, or null if it holds no time.
  final int? time;

  /// Whether it says its time zone.
  final bool zoned;

  /// Whether its time has two parts only, such as 10:05.
  final bool short;

  static const _then = r'(?:(?:[T\s_]+|,\s*|\s+(?:\u00E0|at)\s+)(.+))?$';
  static final _iso = RegExp('^(\\d{4})[-/.](\\d{1,2})[-/.](\\d{1,2})$_then');
  static final _digits = RegExp(
    r'^((?:19|20)\d{2})(\d{2})(\d{2})(?:[T_ -]?(\d{2})(\d{2})(\d{2})?(Z?))?$',
  );
  static final _local = RegExp(
    '^(\\d{1,2})([-/.])(\\d{1,2})[-/.](\\d{4}|\\d{2})$_then',
  );
  static const _word = r'[A-Za-z\u00C0-\u00FF]{3,9}';
  static final _dayName = RegExp(
    '^(?:$_word\\.?,?\\s+)?(\\d{1,2})\\.?[\\s-]+(?:de\\s+)?'
    '($_word)\\.?,?[\\s-]+(?:de\\s+)?(\\d{4}|\\d{2})$_then',
  );
  static final _nameDay = RegExp(
    '^(?:$_word\\.?,?\\s+)?($_word)\\.?\\s+'
    '(\\d{1,2})(?:st|nd|rd|th)?,?\\s+(\\d{4})$_then',
  );
  static final _unix = RegExp(
    '^$_word\\s+($_word)\\s+(\\d{1,2})\\s+([\\d:]{8})\\s+(\\d{4})\$',
  );
  static final _clock = RegExp(
    r'^(\d{1,3}):(\d{2})(?::(\d{2})(?:[.,](\d{1,9}))?)?\s*([aApP]\.?[mM]\.?)?'
    r'\s*(Z|[A-Z]{3,4}|[+-]\d{2}(?::?\d{2})?)?$',
  );

  /// 18.30.00, as some loggers write the hour.
  static final dottedHours = RegExp(r'^([01]?\d|2[0-3])\.[0-5]\d\.[0-5]\d$');
  static final _afterDate = RegExp(
    r'^(\d{1,2})\.(\d{2})(?:\.(\d{2}))?(?=\s|$)',
  );
  static final _spoken = RegExp(r'^(\d{1,2})\s*h\s*(\d{2})');
  static final _weekday = RegExp(
    '^[A-Za-z\u00C0-\u00FF]{2,9}\\.?,?\\s+(?=\\d{1,4}[-/.]\\d{1,2}[-/.]\\d)',
  );

  /// The time zone of [cell] when its letters have several meanings, or null.
  static String? vagueZone(String cell) {
    final m = _vagueZone.firstMatch(cell.trim());
    if (m == null) return null;
    final known = DateOrder.values.any((o) => read(m[1]!, o) != null);
    return known ? m[2] : null;
  }

  /// Reads [cell], or returns null. [order] is used for dates in figures that
  /// do not start with a year in four digits.
  static Stamp? read(String cell, DateOrder order) {
    // "lun. 02/03/2026": the day of the week adds nothing to the date.
    final t = cell.trim().replaceFirst(_weekday, '');
    if (t.length < 4) return null;
    if (_iso.firstMatch(t) case final m?) {
      return _join(_day(m[1]!, m[2]!, m[3]!), m[4]);
    }
    if (_digits.firstMatch(t) case final m?) {
      return _join(
        _day(m[1]!, m[2]!, m[3]!),
        m[4] == null ? null : '${m[4]}:${m[5]}:${m[6] ?? '00'}${m[7]}',
      );
    }
    if (_local.firstMatch(t) case final m?) {
      final a = m[1]!, b = m[3]!, c = m[4]!;
      final date = switch (order) {
        DateOrder.day => _day(c, b, a),
        DateOrder.month => _day(c, a, b),
        // Nobody writes 26/03/01 with slashes for a year first.
        DateOrder.year =>
          c.length == 2 && a.length == 2 && m[2] != '/' ? _day(a, b, c) : null,
      };
      return _join(date, m[5]);
    }
    if (_dayName.firstMatch(t) case final m? when _month(m[2]!) != null) {
      return _join(_day(m[3]!, '${_month(m[2]!)}', m[1]!), m[4]);
    }
    if (_unix.firstMatch(t) case final m? when _month(m[1]!) != null) {
      return _join(_day(m[4]!, '${_month(m[1]!)}', m[2]!), m[3]);
    }
    if (_nameDay.firstMatch(t) case final m? when _month(m[1]!) != null) {
      return _join(_day(m[3]!, '${_month(m[1]!)}', m[2]!), m[4]);
    }
    return _hours(t, null);
  }

  static Stamp? _join(int? date, String? rest) => date == null
      ? null
      : rest == null
      ? Stamp._(date, null)
      : _hours(rest.trim(), date);

  static Stamp? _hours(String text, int? date) {
    var t = text.replaceFirstMapped(_spoken, (m) => '${m[1]}:${m[2]}');
    if (date != null) {
      t = t.replaceFirstMapped(
        _afterDate,
        (m) => [m[1], m[2], ?m[3]].join(':'),
      );
    }
    final m = _clock.firstMatch(t);
    if (m == null) return null;
    var hour = int.parse(m[1]!);
    final minute = int.parse(m[2]!), second = int.parse(m[3] ?? '0');
    if (minute > 59 || second > 60) return null;
    if (m[5] case final half?) {
      if (hour < 1 || hour > 12) return null;
      hour = hour % 12 + (half.toLowerCase().startsWith('p') ? 12 : 0);
    }
    if (date != null && hour > 24) return null;
    final fraction = int.parse((m[4] ?? '').padRight(6, '0').substring(0, 6));
    var us = ((hour * 60 + minute) * 60 + second) * 1000000 + fraction;
    if (m[6] case final zone?) {
      final int ahead;
      if (zone.startsWith(RegExp('[+-]'))) {
        final digits = zone.replaceAll(RegExp('[^0-9]'), '').padRight(4, '0');
        final minutes =
            int.parse(digits.substring(0, 2)) * 60 +
            int.parse(digits.substring(2));
        ahead = zone.startsWith('-') ? -minutes : minutes;
      } else if (_zones[zone] case final minutes?) {
        ahead = minutes;
      } else {
        return null;
      }
      us -= ahead * 60000000;
    }
    return Stamp._(
      date,
      us,
      zoned: m[6] != null,
      short: m[3] == null && m[5] == null,
    );
  }

  static int? _day(String year, String month, String day) {
    final m = int.parse(month), d = int.parse(day);
    final y = int.parse(year) + (year.length == 2 ? 2000 : 0);
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime.utc(y, m, d);
    // The 30th of February would become the 2nd of March.
    return date.month == m
        ? (date.millisecondsSinceEpoch / Duration.millisecondsPerDay).round()
        : null;
  }
}
