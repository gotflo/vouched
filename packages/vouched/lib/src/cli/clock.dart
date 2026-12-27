import 'dart:math' as math;

import '../words.dart';
import 'number.dart';
import 'stamp.dart';
import 'table.dart';

/// A unit in which time can be counted.
enum TimeUnit {
  /// Microseconds.
  us('microseconds', 1),

  /// Milliseconds.
  ms('milliseconds', 1e3),

  /// Seconds.
  s('seconds', 1e6),

  /// Minutes.
  min('minutes', 6e7),

  /// Hours.
  h('hours', 3.6e9);

  const TimeUnit(this.label, this.size);

  /// Its name in full.
  final String label;

  /// Its length in microseconds.
  final double size;
}

const _dayUs = Duration.microsecondsPerDay;

/// The years 1900 and 2200: beyond, a number is no date.
const _earliest = -2208988800000000.0, _latest = 7258118400000000.0;

const _timeWords = {
  'time', 'times', 'date', 'dates', 'datetime', 'stamp', 'epoch', 'unix', //
  'heure', 'heures', 'temps', 'horodatage', 'horodate', 'duree', 'elapsed',
  'duration', 'second', 'seconds', 'sec', 'secs', 'seconde', 'secondes',
  'millis', 'millisecond', 'milliseconds', 'micros', 'microseconds', 'uptime',
  'minutes', 'hours', 'zeit', 'uhrzeit', 'datum', 'zeitstempel', 'fecha',
  'hora', 'tiempo', 'chrono', 'chronometer', 'ms', 'ts',
};
final _camel = RegExp('(?<=[a-z])(?=[A-Z])');
final _notLetter = RegExp(r'[^a-z\u00E0-\u00FF]+');

/// Titles too short to be believed alone: "h" may be a height, and "min" a
/// minimum.
final _bare = RegExp(r'^(t|s|us|min|h)$', caseSensitive: false);
final _withUnit = RegExp(
  r'^t\s*[\[(](.*)[\])]$|^t_(s|ms|us|min|h)$',
  caseSensitive: false,
);
const _dateWords = {'date', 'dates', 'datum', 'fecha'};
const _statistics = {'max', 'moy', 'moyenne', 'avg', 'average', 'mean'};

Iterable<String> _words(String title) => title
    .replaceAllMapped(_camel, (_) => ' ')
    .toLowerCase()
    .split(_notLetter)
    .map((w) => w.replaceAll('\u00E9', 'e'));

/// Whether a title announces the time, by whole words: "update_count" does not.
bool saysTime(String title) =>
    _bare.hasMatch(title.trim()) ||
    _unitInTitle(title) ||
    _words(title).any(
      (w) =>
          _timeWords.contains(w) ||
          w.startsWith('timestamp') ||
          w.startsWith('datetime') ||
          w.length > 4 && w.endsWith('time'),
    );

/// Whether a title is "t" with a unit of time: "T (K)" is a temperature.
bool _unitInTitle(String title) => switch (_withUnit.firstMatch(title.trim())) {
  null => false,
  final m => m[2] != null || _unitOf(m[1]!) != null,
};

TimeUnit? _unitOf(String title) {
  final t = title.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(t);
  if (has(r'(^|[^a-z])ms($|[^a-z])|milli')) return TimeUnit.ms;
  if (has('(^|[^a-z])[u\u00B5\u03BC]s(\$|[^a-z])|micro')) return TimeUnit.us;
  if (has(r'(^|[^a-z])min(utes?)?($|[^a-z])')) return TimeUnit.min;
  if (has(r'(^|[^a-z])(h|hours?|heures)($|[^a-z])')) return TimeUnit.h;
  if (has(r'(^|[^a-z])s(ec|ecs|econds?|econdes?)?($|[^a-z])')) {
    return TimeUnit.s;
  }
  return null;
}

/// Where the time of each line comes from.
final class Clock {
  Clock._(
    this.times,
    this.used,
    this.note,
    this.name, {
    this.zoned = false,
    this.others = const {},
  });

  /// Finds the time in a table, or throws a [TableException] when it would
  /// have to guess.
  factory Clock.find(
    List<String> titles,
    List<List<String>> cells,
    Numbers numbers, {
    required Hints hints,
    required List<String> units,
  }) => _Search(
    titles,
    [for (final c in cells) _hoursWithDots(c) ?? c],
    numbers,
    hints,
    units,
    cells,
  ).run();

  /// The same column with 18.30.00 written 18:30:00, or null when it does not
  /// hold such hours. A date such as 10.03.04 looks the same: most of the cells
  /// must be no date at all.
  static List<String>? _hoursWithDots(List<String> cells) {
    var said = 0, noDate = 0;
    for (final x in cells) {
      if (isNothing(x)) continue;
      if (!Stamp.dottedHours.hasMatch(x.trim())) return null;
      said++;
      if (DateOrder.values.every((o) => Stamp.read(x, o) == null)) noDate++;
    }
    if (noDate <= said / 2) return null;
    return [
      for (final x in cells) isNothing(x) ? x : x.trim().replaceAll('.', ':'),
    ];
  }

  /// Microseconds since 1970, null where the cell cannot be read.
  final List<int?> times;

  /// The columns that hold the time.
  final Set<int> used;

  /// What was understood, in plain words.
  final String note;

  /// The title of the column, or null if there is none.
  final String? name;

  /// Whether the file says its time zone.
  final bool zoned;

  /// Other columns of dates, already named in [note].
  final Set<int> others;
}

final class _Search {
  _Search(
    this.titles,
    this.cells,
    this.numbers,
    this.hints,
    this.units, [
    List<List<String>>? asWritten,
  ]) : asWritten = asWritten ?? cells;

  final List<String> titles, units;
  final List<List<String>> cells;
  final Numbers numbers;
  final Hints hints;

  /// The cells as the file has them, to quote in a question.
  final List<List<String>> asWritten;

  int get length => cells.first.length;

  String _example(int c) => asWritten[c].firstWhere((x) => !isNothing(x));

  Clock run() {
    if (hints.time == 'none' && !titles.contains('none')) return _byLine();
    if (_inFigures() case (final search, final columns, final example)?) {
      final clock = search.run();
      if (!clock.used.any(columns.contains)) return clock;
      return Clock._(
        clock.times,
        clock.used,
        '${clock.note} ($example is read as an hour of the day)',
        clock.name,
        zoned: clock.zoned,
        others: clock.others,
      );
    }
    if (hints.time case final title?) {
      final c = titles.indexOf(title);
      final clock = _written(c) ?? _counted(c, chosen: true);
      if (clock != null) return clock;
      throw TableException('"$title" cannot be read as a time.');
    }
    final all = [for (var c = 0; c < titles.length; c++) c];

    // First, the columns that write dates or times in full. The one that
    // changes most often is the time: "started at" stays the same.
    final dates = <int, int>{};
    for (final c in all) {
      final s =
          _stamps(c, DateOrder.day) ??
          _stamps(c, DateOrder.month) ??
          _stamps(c, DateOrder.year);
      if (s == null) {
        _refuseVagueZone(c);
        continue;
      }
      if (_onlyDigits(c) && !saysTime(titles[c]) && !untitled(c)) continue;
      final known = s.nonNulls.first;
      final whole = known.date != null && known.time != null;
      dates[c] = 2 * cells[c].toSet().length + (whole ? 1 : 0);
    }
    final ranked = dates.keys.toList()
      ..sort((a, b) {
        final d = dates[b]!.compareTo(dates[a]!);
        return d == 0 ? a.compareTo(b) : d;
      });
    for (final c in ranked) {
      if (dates[c]! < 4 && length > 2) continue;
      final clock = _written(c)!;
      final others = {
        for (final k in ranked)
          if (!clock.used.contains(k) &&
              dates[k]! >= 4 &&
              (saysTime(titles[k]) || dates[k]!.isOdd))
            k,
      };
      if (others.isEmpty) return clock;
      final names = others.map((k) => '"${titles[k]}"').join(', ');
      return Clock._(
        clock.times,
        clock.used,
        '${clock.note} ($names could be it too: --time chooses)',
        clock.name,
        zoned: clock.zoned,
        others: others,
      );
    }
    // Then numbers that count time. A title in full words goes first: beside
    // "elapsed", a column named "min" is a minimum.
    for (final bare in [false, true]) {
      for (final c in all) {
        if (_bare.hasMatch(titles[c]) != bare) continue;
        if (_counted(c) case final clock?) return clock;
      }
    }
    // A date that never changes is better than nothing.
    if (ranked.isNotEmpty) return _written(ranked.first)!;

    for (final c in all) {
      if (!saysTime(titles[c]) || cells[c].any(isNumber)) continue;
      if (cells[c].every(isNothing)) continue;
      final example = _example(c);
      throw TableException(
        '"${titles[c]}" looks like the time, but "$example" cannot be read. '
        'Name another column with --time, or add --time none to go without.',
      );
    }
    return _byLine();
  }

  bool untitled(int c) => titles[c] == 'column ${c + 1}';

  Clock _byLine() {
    var hint = '';
    for (var c = 0; c < titles.length && hints.time == null; c++) {
      final v = numbers.column(c);
      if (v.length < 3 || v.any((x) => x.isNaN)) continue;
      var grows = true;
      for (var i = 1; i < v.length && grows; i++) {
        grows = v[i] > v[i - 1];
      }
      if (!grows) continue;
      hint =
          '. "${titles[c]}" only goes up: if it is the time, add '
          '--time "${titles[c]}"';
      break;
    }
    return Clock._(
      [for (var i = 0; i < length; i++) i * 1000000],
      const {},
      'no time column: lines are taken as one per second, so gaps cannot be '
      'seen$hint',
      null,
    );
  }

  /// CST is the time of Chicago, of Havana and of Beijing: no reading is safe.
  void _refuseVagueZone(int c) {
    final said = cells[c].where((x) => !isNothing(x)).firstOrNull;
    final zone = said == null ? null : Stamp.vagueZone(said);
    if (zone == null) return;
    throw TableException(
      'In "$said", $zone is the name of several time zones. Write the '
      'difference with UTC in the file instead, such as +01:00, or name '
      'another column with --time.',
    );
  }

  static final _hhmmss = RegExp(r'^([01]\d|2[0-3])([0-5]\d)([0-5]\d)(\.\d+)?$');
  static final _hhmm = RegExp(r'^([01]\d|2[0-3])([0-5]\d)()()$');
  static final _sixFigures = RegExp(r'^(\d{2})(\d{2})(\d{2})$');

  /// The same table with 080530 written 08:05:30, as GPS loggers do, and the
  /// date beside it written 01-03-26 for 010326. Null when no column proves
  /// to hold such hours.
  (_Search, Set<int>, String)? _inFigures() {
    final spelled = <int, List<String>>{};
    String? example;
    for (var c = 0; c < titles.length; c++) {
      final words = _words(titles[c]);
      if (!saysTime(titles[c]) && titles[c] != hints.time) continue;
      if (words.any(_dateWords.contains)) continue;
      final said = cells[c].where((x) => !isNothing(x)).toList();
      if (said.isEmpty) continue;
      for (final form in [_hhmmss, _hhmm]) {
        if (!said.every(form.hasMatch)) continue;
        String spell(String x) => x.replaceFirstMapped(
          form,
          (m) => [m[1], m[2], if (m[3] != '') '${m[3]}${m[4] ?? ''}'].join(':'),
        );
        final hours = _pastMidnight([
          for (final x in said) Stamp.read(spell(x), DateOrder.day)!.time,
        ]);
        final counts = [for (final x in said) (double.parse(x) * 1e6).round()];
        // A number does not start with 0. A counter padded with zeros does,
        // but it goes on evenly as a number, not as hours.
        final asHours = _paces(hours), asCounts = _paces(counts);
        final padded = said.any((x) => x.startsWith('0'));
        final proven = padded
            ? asCounts != 1 || asHours <= 1
            : asHours < asCounts;
        if (!proven) continue;
        spelled[c] = [for (final x in cells[c]) spell(x)];
        example ??= said.first;
      }
    }
    if (spelled.isEmpty) return null;
    for (var c = 0; c < titles.length; c++) {
      if (!_words(titles[c]).any(_dateWords.contains)) continue;
      final said = cells[c].where((x) => !isNothing(x));
      if (said.isEmpty || !said.every(_sixFigures.hasMatch)) continue;
      spelled[c] = [
        for (final x in cells[c])
          x.replaceFirstMapped(_sixFigures, (m) => '${m[1]}-${m[2]}-${m[3]}'),
      ];
    }
    return (
      _Search(
        titles,
        [for (var c = 0; c < cells.length; c++) spelled[c] ?? cells[c]],
        numbers,
        hints,
        units,
        cells,
      ),
      spelled.keys.toSet(),
      example!,
    );
  }

  /// How many different steps a column takes from one line to the next.
  static int _paces(List<int?> times) {
    final steps = <int>{};
    int? last;
    for (final t in times.nonNulls) {
      if (last != null) steps.add(t - last);
      last = t;
    }
    return steps.length;
  }

  bool _onlyDigits(int c) => cells[c].every(
    (x) => isNothing(x) || x.trim().codeUnits.every((u) => u >= 48 && u <= 57),
  );

  List<Stamp?>? _stamps(int c, DateOrder order) {
    final said = cells[c].where((x) => !isNothing(x)).length;
    if (said == 0) return null;
    // A quick look before reading a long column.
    final few = cells[c].where((x) => !isNothing(x)).take(20);
    if (few.every((x) => Stamp.read(x, order) == null)) return null;
    final s = [for (final x in cells[c]) Stamp.read(x, order)];
    return s.nonNulls.length >= 0.9 * said ? s : null;
  }

  Clock? _written(int c) {
    final readings = {for (final o in DateOrder.values) o: ?_stamps(c, o)};
    if (readings.isEmpty) return null;
    final sample = readings.values.first.nonNulls.first;

    // A date alone often has its time in another column, and the reverse.
    int? partner;
    if ((sample.date == null) != (sample.time == null)) {
      for (var k = 0; k < cells.length && partner == null; k++) {
        if (k == c) continue;
        for (final o in DateOrder.values) {
          final other = _stamps(k, o)?.nonNulls.firstOrNull;
          if (other != null &&
              (other.date == null) != (sample.date == null) &&
              (other.time == null) != (sample.time == null)) {
            partner = k;
            break;
          }
        }
      }
    }
    final used = {if (partner != null && partner < c) partner, c, ?partner};
    final name = [for (final k in used) titles[k]].join(' and ');
    final zoned = readings.values.first.nonNulls.any((s) => s.zoned);

    if (sample.date == null && partner == null) {
      final s = readings.values.first;
      final short = _shortTimes(c, s);
      return Clock._(
        _pastMidnight([
          for (final x in s)
            if (x == null) null else x.time! ~/ (short ? 60 : 1),
        ]),
        used,
        'time in "$name", with no date'
        '${short ? ', in minutes and seconds' : ''}',
        name,
        zoned: zoned,
      );
    }

    final hours = partner == null || sample.date == null
        ? null
        : _stamps(partner, DateOrder.day);
    final dated = sample.date == null ? partner! : c;
    final possible = <DateOrder, List<int?>>{};
    for (final o in DateOrder.values) {
      final days = _stamps(dated, o);
      if (days == null) continue;
      final clock = dated == c ? hours : readings.values.first;
      final times = [
        for (var i = 0; i < days.length; i++)
          if (days[i] case final d?)
            if (d.time ?? clock?[i]?.time case final t?)
              d.date! * _dayUs + t
            else if (clock == null)
              d.date! * _dayUs
            else
              null
          else
            null,
      ];
      if (!possible.values.any((p) => _same(p, times))) possible[o] = times;
    }
    if (hints.dates case final o?) {
      if (_stamps(dated, o) == null) {
        throw TableException(
          '"${titles[dated]}" does not fit --${o.name}-first.',
        );
      }
      possible.removeWhere((k, _) => k != o && possible.containsKey(o));
    }
    if (possible.length == 1) {
      return Clock._(
        possible.values.single,
        used,
        'time in "$name"',
        name,
        zoned: zoned,
      );
    }
    // Several orders can be read. Only a midnight passed without a break tells:
    // read the wrong way, the next minute falls a month later. Regular steps
    // prove nothing, as the 1st of three months is also three days in a row.
    for (final o in possible.keys) {
      final others = possible.keys.where((k) => k != o);
      if (others.every(
        (k) =>
            _passesMidnight(possible[o]!, possible[k]!) &&
            !_passesMidnight(possible[k]!, possible[o]!),
      )) {
        return Clock._(
          possible[o]!,
          used,
          'time in "$name", ${o.name} first',
          name,
          zoned: zoned,
        );
      }
    }
    final example = _example(dated);
    final ways = [for (final o in possible.keys) '--${o.name}-first'];
    throw TableException(
      'The date $example can be read in ${ways.length} ways, and nothing in the '
      'file tells which. Add ${ways.take(ways.length - 1).join(', ')} or '
      '${ways.last}.',
    );
  }

  /// Whether 05:12 is minutes and seconds. Asks when it could be both.
  bool _shortTimes(int c, List<Stamp?> s) {
    if (!s.nonNulls.every((x) => x.short)) return false;
    if (hints.minutes case final given?) return given;
    final first = s.nonNulls.first.time!;
    final longest = s.nonNulls.map((x) => x.time!).reduce(math.max);
    const hour = Duration.microsecondsPerHour;
    final counted = _words(titles[c]).any(
      const {'elapsed', 'duration', 'duree', 'chrono', 'chronometer'}.contains,
    );
    if (!counted && first >= hour && longest < 24 * hour) return false;
    final example = _example(c);
    throw TableException(
      'Is $example in "${titles[c]}" hours and minutes, or minutes and '
      'seconds? Add --clock hh:mm or --clock mm:ss.',
    );
  }

  static bool _same(List<int?> a, List<int?> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Whether two lines that follow each other closely in [a] are days apart in [b].
  static bool _passesMidnight(List<int?> a, List<int?> b) {
    int? last;
    for (var i = 0; i < a.length; i++) {
      if (a[i] == null || b[i] == null) continue;
      if (last != null &&
          (a[i]! - a[last]!).abs() <= _dayUs ~/ 4 &&
          (b[i]! - b[last]!).abs() > _dayUs) {
        return true;
      }
      last = i;
    }
    return false;
  }

  /// Hours with no date start again at midnight: the day after follows.
  static List<int?> _pastMidnight(List<int?> times) {
    var days = 0;
    int? last;
    return [
      for (final t in times)
        if (t == null)
          null
        else
          () {
            if (last != null && last! - t > _dayUs ~/ 2) days++;
            last = t;
            return t + days * _dayUs;
          }(),
    ];
  }

  Clock? _counted(int c, {bool chosen = false}) {
    final title = titles[c];
    final announced = chosen || saysTime(title);
    if (!announced && !untitled(c)) return null;
    final v = numbers.column(c);
    final known = v.where((x) => !x.isNaN).toList();
    if (known.length < 0.9 * v.length || known.length < 2) return null;
    var rising = 0, falling = 0;
    for (var i = 1; i < known.length; i++) {
      if (known[i] >= known[i - 1]) rising++;
      if (known[i] <= known[i - 1]) falling++;
    }
    final steady = math.max(rising, falling) >= 0.9 * (known.length - 1);
    if (!chosen && !steady) return null;

    Clock build(
      double Function(double) toUs,
      String note, {
      bool zoned = false,
    }) => Clock._(
      [
        for (final x in v)
          if (x.isNaN) null else _plausible(toUs(x)),
      ],
      {c},
      'time in "$title", $note',
      title,
      zoned: zoned,
    );

    final first = known.first;
    final steps = [
      for (var i = 1; i < known.length; i++) (known[i] - known[i - 1]).abs(),
    ]..sort();
    final said = hints.unit ?? _unitOf('$title ${units[c]}');

    // Since 1970, for a date between 2001 and 2100. A unit that is written
    // settles it: a board switched on two weeks ago counts 1200000000 ms.
    for (final (label, size, name, smaller) in const [
      ('seconds', 1e6, 's', 'ms or --unit us'),
      ('milliseconds', 1e3, 'ms', 'us'),
      ('microseconds', 1.0, 'us', null),
      ('nanoseconds', 1e-3, null, null),
    ]) {
      if (said != null && said.size != size) continue;
      final s = first * size / 1e6;
      if (s < 1e9 || s > 4.1e9) continue;
      // Without a unit, lines exactly 1000 apart are rather such a count.
      if (said == null && smaller != null && !_natural(steps, size / 1e6)) {
        if (!announced) return null;
        throw TableException(
          'Is ${_example(c)} in "$title" a date, in $label since 1970, or a '
          'count since the device was switched on? Its lines are '
          '${number(steps[steps.length ~/ 2])} apart, which is unusual for a '
          'date. Add --unit $name if it is a date, or --unit $smaller if it '
          'is a count.',
        );
      }
      return build((x) => x * size, 'in $label since 1970', zoned: true);
    }
    if (!announced || !chosen && known.first == known.last) return null;
    if (!chosen &&
        _bare.hasMatch(title) &&
        (!_fromZero(known) || _aMinimum(c))) {
      return null;
    }

    // A spreadsheet counts the days since 1900.
    final words = _words(title).toSet();
    final inYears = first > 20000 && first < 80000;
    final fine =
        steps[steps.length ~/ 2] < 0.5 && first != first.roundToDouble();
    final aDate = words.any(_dateWords.contains);
    if (said == null && inYears && (aDate || fine)) {
      return build(
        (x) => ((x - 25569) * 86400e3).roundToDouble() * 1e3,
        'in days as spreadsheets count them',
      );
    }
    if (said != null &&
        hints.unit == null &&
        _plausible(first * said.size) == null) {
      throw TableException(
        '"$title" says ${said.label}, but ${_example(c)} is too large for '
        'that. Add --unit to say what it counts.',
      );
    }
    return build(
      (x) => x * (said ?? TimeUnit.s).size,
      said == null
          ? 'counted in seconds, since no unit is given (--unit changes it)'
          : 'counted in ${said.label}',
    );
  }

  /// Whether dates would follow each other as loggers are set: less than 100 s
  /// apart, or by a round share of an hour or of a day. Uneven steps tell
  /// nothing, and pass.
  static bool _natural(List<double> steps, double seconds) {
    final usual = steps[steps.length ~/ 2] * seconds;
    if (usual < 100) return true;
    final even = steps.where((d) => (d * seconds - usual).abs() <= usual / 100);
    if (even.length < 0.8 * steps.length) return true;
    final (unit, whole) = usual < 3600
        ? (60, 60)
        : usual < 86400
        ? (3600, 24)
        : (86400, 0);
    final count = (usual / unit).round();
    return (usual - count * unit).abs() <= usual / 100 &&
        (whole == 0 || whole % count == 0);
  }

  /// Whether numbers start within a step of zero and go on evenly, as a time
  /// counted from the start does.
  static bool _fromZero(List<double> v) {
    final steps = [for (var i = 1; i < v.length; i++) v[i] - v[i - 1]]..sort();
    final usual = steps[steps.length ~/ 2];
    if (usual <= 0 || v.first < 0 || v.first > usual) return false;
    final even = steps.where((d) => (d - usual).abs() <= usual / 10);
    return even.length >= 0.9 * steps.length;
  }

  /// Whether "min" stands beside "max" or a mean.
  bool _aMinimum(int c) =>
      titles[c].toLowerCase() == 'min' &&
      titles.any((t) => _words(t).any(_statistics.contains));

  static int? _plausible(double us) =>
      us > _earliest && us < _latest ? us.round() : null;
}
