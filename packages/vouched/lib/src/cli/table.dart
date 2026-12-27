import 'clock.dart';
import 'number.dart';
import 'stamp.dart';

/// A file that cannot be read without guessing.
final class TableException implements Exception {
  /// Says what is missing.
  const TableException(this.message);

  /// What to tell the person.
  final String message;

  @override
  String toString() => message;
}

/// What a person can say of a file, when it does not say it by itself.
final class Hints {
  /// Nothing is needed most of the time.
  const Hints({
    this.time,
    this.dates,
    this.decimal,
    this.unit,
    this.minutes,
    this.only,
  });

  /// The title of the time column, or `none`.
  final String? time;

  /// The order of dates such as 03/04/2026.
  final DateOrder? dates;

  /// The decimal sign, a comma or a point.
  final String? decimal;

  /// The unit of a time given as a number.
  final TimeUnit? unit;

  /// Whether 05:12 is minutes and seconds.
  final bool? minutes;

  /// Which lines to read: the title of a column, then what it must say.
  final (String, String)? only;
}

/// A table of sensor values, read without being told its format.
final class Table {
  Table._(this.times, this.columns, this.notes, this.timeName, this.zoned);

  /// When each line was measured, in microseconds since 1970.
  final List<int> times;

  /// The values of each column that holds numbers. A missing one is NaN.
  final Map<String, List<double>> columns;

  /// What was recognised, and what was left out, in plain words.
  final List<String> notes;

  /// The title of the time column, or null if there is none.
  final String? timeName;

  /// Whether the times are known in UTC. If not, they are those of the file.
  final bool zoned;

  /// Reads [text]. Throws a [TableException] rather than guess.
  factory Table.read(String text, [Hints hints = const Hints()]) {
    final notes = <String>[];
    final (lines, remarks) = _withoutRemarks(text);
    if (lines.isEmpty) throw const TableException('The file is empty.');
    if (remarks.isNotEmpty) {
      notes.add('${_lines(remarks.length)} starting with # skipped');
    }
    final clean = lines.join('\n');
    final separator = _separator(clean, hints.decimal);
    var rows = _rows(clean, separator);
    if (rows.length < 2) throw const TableException('There is only one line.');
    rows = _withoutCampbellHeader(_withoutLastEmpty(rows), notes);

    // The table starts where the usual number of cells does: some loggers
    // write a few lines about themselves first.
    final width = _usualWidth(rows);
    var first = rows.indexWhere((r) => r.length == width);
    // Two tables on top of each other: the titles that count are the last ones
    // before the long list of values.
    for (var i = first + 1; i < rows.length - 1 && i < first + 20; i++) {
      if (_areNames(rows[i], width) && rows[i + 1].any(_isData)) {
        if (rows.take(i).any((r) => r.any(_isData))) first = i;
      }
    }
    var titles = const <String>[], units = const <String>[];
    if (_areTitles(rows, first, width)) {
      titles = rows[first];
      if (first > 0) notes.add('${_lines(first)} before the table skipped');
      first++;
      // A line of units, such as "degC;hPa".
      if (first < rows.length &&
          rows[first].length == width &&
          !rows[first].any(_isData) &&
          rows[first].any((x) => !isNothing(x))) {
        units = rows[first];
        first++;
      }
    } else if (remarks.isNotEmpty && first == 0) {
      // "# time, temperature" just above the numbers.
      final last = _rows(
        remarks.last.replaceFirst(RegExp(r'^#+\s*'), ''),
        separator,
      ).first;
      if (last.length == width && !last.any(_isData)) titles = last;
    } else if (first > 0) {
      final above = rows[first - 1];
      notes.add(
        above.length > 1 && !above.any(_isData)
            ? 'the ${above.length} titles do not fit the $width columns, left out'
            : '${_lines(first)} before the table skipped',
      );
    }

    var data = rows.skip(first).toList();
    if (separator == ' ') {
      final above = titles.isEmpty && first > 0 ? rows[first - 1] : titles;
      _checkSpaces(data, width, named: above.any(_isData) ? 0 : above.length);
    }
    if (separator == ',' && hints.decimal != '.') {
      final joined = _joinDecimals(
        data,
        width,
        titles,
        before: titles.isEmpty && first > 0 ? rows[first - 1] : null,
        comma: hints.decimal == ',',
      );
      if (joined != null) {
        (titles, data) = joined;
        notes.add(
          joined.$1.isEmpty && hints.decimal == null
              ? 'no titles, and no two cells behave as one number with its '
                    'decimals: every comma is taken as a separator'
              : 'decimals after a comma put back in their numbers',
        );
      }
    }
    return Table._of(titles, units, data, separator, notes, hints);
  }

  factory Table._of(
    List<String> given,
    List<String> givenUnits,
    List<List<String>> rows,
    String? separator,
    List<String> notes,
    Hints hints,
  ) {
    final width = given.isEmpty ? _usualWidth(rows) : given.length;
    final titles = _unique([
      for (var c = 0; c < width; c++)
        c < given.length && given[c].trim().isNotEmpty
            ? given[c].trim().replaceAll(RegExp(r'\s+'), ' ')
            : 'column ${c + 1}',
    ]);
    final units = [
      for (var c = 0; c < width; c++)
        c < givenUnits.length ? givenUnits[c].trim() : '',
    ];
    // A file cut while it was written ends with a short line. Anywhere else,
    // nothing tells which cell is missing.
    final cut = width > 2 && rows.last.length == width - 1;
    var data = [
      for (final r in rows)
        if (r.length == width || cut && identical(r, rows.last)) r,
    ];
    if (data.length < rows.length) {
      notes.add('${_lines(rows.length - data.length)} cut or broken, left out');
    }
    if (cut) notes.add('the last line stops one cell early: kept as it is');
    if (hints.only case (final title, final said)?) {
      final c = titles.indexOf(title);
      if (c < 0) {
        throw TableException(
          'There is no column "$title". Columns: ${titles.join(', ')}.',
        );
      }
      final all = data.length;
      data = [
        for (final r in data)
          if (c < r.length && r[c].trim() == said) r,
      ];
      notes.add('${_lines(data.length)} of $all where "$title" is "$said"');
    }
    if (data.isEmpty) throw const TableException('No line holds data.');

    final cells = [
      for (var c = 0; c < width; c++)
        [for (final r in data) c < r.length ? r[c].trim() : ''],
    ];
    if (hints.time case final t? when t != 'none' && !titles.contains(t)) {
      throw TableException(
        'There is no column "$t". Columns: ${titles.join(', ')}.',
      );
    }
    final numbers = Numbers.of(
      cells,
      titles,
      separator: separator ?? '',
      decimal: hints.decimal,
    );
    notes.insert(
      0,
      '${separator == null ? 'one column' : 'columns separated by '
                '${_names[separator]}'}'
      '${numbers.comma ? ', decimal comma' : ''}',
    );
    final clock = Clock.find(
      titles,
      cells,
      numbers,
      hints: hints,
      units: units,
    );
    notes.add(clock.note);

    final kept = [
      for (var i = 0; i < data.length; i++)
        if (clock.times[i] != null) i,
    ];
    if (kept.length < data.length) {
      notes.add(
        '${_lines(data.length - kept.length)} without a readable time, left out',
      );
    }
    _checkMixed(titles, cells, numbers, clock, kept);
    final columns = <String, List<double>>{};
    final words = <String>[], counters = <String>[];
    for (var c = 0; c < width; c++) {
      if (clock.used.contains(c) || clock.others.contains(c)) continue;
      final all = numbers.column(c);
      final said = [
        for (final i in kept)
          if (!isNothing(cells[c][i])) i,
      ];
      final unread = [
        for (final i in said)
          if (all[i].isNaN) i,
      ];
      if (said.isEmpty) {
        notes.add('"${titles[c]}" is empty');
      } else if (unread.length > 0.2 * said.length) {
        words.add('"${titles[c]}"');
      } else if (_isCounter(titles[c], all, kept)) {
        counters.add(titles[c]);
        columns[titles[c]] = [for (final i in kept) all[i]];
      } else {
        columns[titles[c]] = [for (final i in kept) all[i]];
        if (unread.isEmpty) continue;
        notes.add(
          '${unread.length} ${unread.length == 1 ? 'cell' : 'cells'} of '
          '"${titles[c]}" could not be read, such as '
          '"${cells[c][unread.first]}": taken as no value',
        );
      }
    }
    if (counters.length < columns.length) {
      for (final c in counters) {
        columns.remove(c);
        notes.add('"$c" counts the lines, left out');
      }
    }
    if (words.isNotEmpty) {
      notes.add('left out, not numbers: ${words.join(', ')}');
    }
    for (final MapEntry(:key, :value) in numbers.units.entries) {
      if (columns.containsKey(key)) notes.add('"$key" is in $value');
    }
    _checkSeries(columns);
    if (columns.isEmpty) throw const TableException('No column holds numbers.');
    return Table._(
      [for (final i in kept) clock.times[i]!],
      columns,
      notes,
      clock.name,
      clock.zoned,
    );
  }
}

const _counters = {
  'record', 'recnum', 'index', 'row', 'line', 'unnamed: 0', '#', 'no', //
};

/// Whether a column only counts the lines: by its title, and because it goes up
/// by one from each line to the next.
bool _isCounter(String title, List<double> all, List<int> kept) {
  if (kept.length < 10 || !_counters.contains(title.toLowerCase())) {
    return false;
  }
  var next = 0;
  for (var k = 1; k < kept.length; k++) {
    if (all[kept[k]] - all[kept[k - 1]] == 1) next++;
  }
  return next >= 0.99 * (kept.length - 1);
}

/// Titles that tell one sensor from another.
final _naming = RegExp(
  r'^(id|name|nom|tag|node|unit_?id|entity|series)$|sensor|capteur|sonde|probe|'
  r'device|appareil|station|channel|canal|entity_id|parameter|variable|'
  r'measurement|metric|location|_id$',
  caseSensitive: false,
);

/// Stops when the lines of several sensors are in the same columns, told apart
/// by a name or a number: read together, they would make one series that means
/// nothing.
///
/// Words are not enough: a wind goes from N to NE, a door from open to closed.
/// Several sensors speak at the same times, one after the other, or under a
/// title that says so.
void _checkMixed(
  List<String> titles,
  List<List<String>> cells,
  Numbers numbers,
  Clock clock,
  List<int> kept,
) {
  if (kept.length < 10) return;
  final times = {for (final i in kept) clock.times[i]!};
  final together = times.length <= 0.75 * kept.length;
  for (var c = 0; c < titles.length; c++) {
    if (clock.used.contains(c) || clock.others.contains(c)) continue;
    final all = numbers.column(c);
    final names = <String>{};
    final pairs = <(int, String)>{};
    var numbered = 0, whole = 0, changes = 0, back = 0;
    for (final (k, i) in kept.indexed) {
      if (!all[i].isNaN) numbered++;
      if (all[i] == all[i].roundToDouble()) whole++;
      names.add(cells[c][i]);
      if (together) pairs.add((clock.times[i]!, cells[c][i]));
      if (k == 0 || cells[c][i] == cells[c][kept[k - 1]]) continue;
      changes++;
      if (clock.times[i]! < clock.times[kept[k - 1]]!) back++;
    }
    if (names.length < 2 || names.length > kept.length / 5) continue;
    if (numbered > 0 && whole < kept.length) continue;
    final titled = _naming.hasMatch(titles[c]);
    final inBlocks = numbered == 0 && back > 0 && back >= changes;
    final inTurns = titled && changes >= 0.5 * kept.length;
    // At each time, one line for each name.
    final apart = together && pairs.length >= 0.95 * kept.length;
    final atOnce = apart && (titled || numbered == 0);
    if (!inBlocks && !inTurns && !atOnce) continue;
    final some = names.take(3).map((n) => '"$n"').join(', ');
    throw TableException(
      'The lines of ${names.length} sensors are mixed in this file, told apart '
      'by the column "${titles[c]}": $some${names.length > 3 ? '...' : ''}. '
      'Read one at a time, such as --only "${titles[c]}=${names.first}".',
    );
  }
}

String _lines(int n) => n == 1 ? '1 line' : '$n lines';

const _names = {
  ';': 'semicolons',
  ',': 'commas',
  '\t': 'tabs',
  '|': 'bars',
  ' ': 'spaces',
};

/// Lines worth reading, and the remarks that some programs start with #.
(List<String>, List<String>) _withoutRemarks(String text) {
  final lines = <String>[], remarks = <String>[];
  final start = text.startsWith('\uFEFF') ? 1 : 0;
  for (final l in text.substring(start).split(RegExp(r'\r\n|\r|\n'))) {
    if (l.trim().isEmpty) continue;
    l.trimLeft().startsWith('#') ? remarks.add(l.trim()) : lines.add(l);
  }
  return (lines, remarks);
}

/// The separator that cuts the most lines into the same number of cells, or
/// null for a single column.
String? _separator(String text, String? decimal) {
  final sample = text.split('\n').take(200).join('\n');
  String? best;
  var score = 0.0;
  for (final s in _names.keys) {
    // Spaces also stand inside dates and numbers: they come last.
    if (s == ' ' &&
        (score >= 0.4 ||
            2 * sample.split('\n').where(isNumber).length >
                sample.split('\n').length)) {
      break;
    }
    // Told that commas are decimals, they only cut when quotes protect them.
    if (s == ',' && decimal == ',' && best != null) continue;
    final rows = _rows(sample, s);
    final widths = <int, int>{};
    for (final r in rows) {
      if (r.length > 1) widths[r.length] = (widths[r.length] ?? 0) + 1;
    }
    if (widths.isEmpty) continue;
    final top = widths.entries.reduce((a, b) => a.value >= b.value ? a : b);
    // "12,5;13,1" also cuts at commas: the wider table does not win alone.
    final points = top.value / rows.length + (s == ';' || s == '\t' ? 0.1 : 0);
    if (points > score) {
      score = points;
      best = s;
    }
  }
  if (best == ',' && decimal != '.' && _spacesCut(sample, decimal)) return ' ';
  return score < 0.4 ? null : best;
}

final _decimalComma = RegExp(r'^[+-]?\d+,\d+$');
final _hourComma = RegExp(r'^\d{1,2}:\d{2}:\d{2},\d+$');

/// Whether spaces separate the columns of a file whose commas only write
/// decimals, as in "01/03/2026 08:00:00 20,5". Throws when it may be so and
/// nothing proves it.
bool _spacesCut(String sample, String? decimal) {
  final lines = sample.split('\n');
  // "1 200,5" alone on its line is one number.
  if (2 * lines.where(isNumber).length > lines.length) return false;
  final rows = _rows(sample, ' ');
  final width = _usualWidth(rows);
  if (width < 2) return false;
  bool fits(List<String> r) => r.every(
    (x) =>
        !x.contains(',') || _decimalComma.hasMatch(x) || _hourComma.hasMatch(x),
  );
  if (decimal == ',') return rows.every(fits);

  // Lines of values start with a date or a number. The others are titles,
  // and titles cut by commas settle it.
  final values = rows.where((r) => _isData(r.first)).toList();
  final titles = rows.where((r) => !_isData(r.first));
  if (titles.any((r) => r.any((x) => x.contains(',')))) return false;
  // "1 mars 2026 8 h 00,5" has words between its spaces: it proves nothing.
  bool proves(List<String> r) =>
      r.any(_decimalComma.hasMatch) &&
      fits(r) &&
      r.every((x) => _isData(x) || isNothing(x));
  final proven = values.where(proves).length;
  if (proven == 0 || 2 * proven < values.length) return false;
  if (proven == values.length && values.every((r) => r.length == width)) {
    return true;
  }
  throw TableException(
    'In the line "${values.firstWhere(proves).join(' ')}", do spaces separate '
    'the columns, and commas the decimals? Not every line fits. Add '
    '--decimal , if they are decimals, or --decimal . if commas separate the '
    'columns.',
  );
}

/// Cuts [text] into rows of cells. A cell between quotes may hold separators
/// and new lines.
List<List<String>> _rows(String text, String? separator) {
  if (separator == null) {
    return [
      for (final l in text.split('\n')) [l.replaceAll('"', '')],
    ];
  }
  if (separator == ' ') {
    final spaces = RegExp(r'\s+');
    return [for (final l in text.split('\n')) l.trim().split(spaces)];
  }
  if (!text.contains('"')) {
    return [for (final l in text.split('\n')) l.split(separator)];
  }
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false, opened = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && !opened && cell.toString().trim().isEmpty) {
      cell.clear();
      quoted = opened = true;
    } else if (c == separator || c == '\n') {
      row.add(cell.toString());
      cell.clear();
      opened = false;
      if (c == '\n') {
        rows.add(row);
        row = [];
      }
    } else {
      cell.write(c);
    }
  }
  if (quoted) {
    // A quote never closed would swallow the file: it is only a character.
    return [
      for (final l in text.split('\n')) l.replaceAll('"', '').split(separator),
    ];
  }
  return rows..add(row..add(cell.toString()));
}

/// Some programs end every line with a separator.
List<List<String>> _withoutLastEmpty(List<List<String>> rows) {
  var width = _usualWidth(rows);
  final usual = rows.where((r) => r.length == width);
  if (width >= 2 && usual.every((r) => r.last.trim().isEmpty)) width--;
  return [
    for (final r in rows)
      if (r.length == width + 1 && r.last.trim().isEmpty)
        r.sublist(0, width)
      else
        r,
  ];
}

/// The loggers of Campbell Scientific write four lines above the values, the
/// titles on the second one, the units on the third.
List<List<String>> _withoutCampbellHeader(
  List<List<String>> rows,
  List<String> notes,
) {
  if (rows.length < 5 || rows.first.first.trim() != 'TOA5') return rows;
  notes.add('header of a Campbell Scientific logger recognised');
  return [rows[1], rows[2], ...rows.skip(4)];
}

int _usualWidth(List<List<String>> rows) {
  final widths = <int, int>{};
  for (final r in rows) {
    widths[r.length] = (widths[r.length] ?? 0) + 1;
  }
  return widths.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
}

List<String> _unique(List<String> titles) {
  final seen = <String, int>{};
  return [
    for (final t in titles)
      (seen[t] = (seen[t] ?? 0) + 1) == 1 ? t : '$t (${seen[t]})',
  ];
}

bool _isStamp(String cell) =>
    !isNumber(cell) && DateOrder.values.any((o) => Stamp.read(cell, o) != null);

bool _isData(String cell) => isNumber(cell) || _isStamp(cell);

/// Whether a row holds nothing but different words.
bool _areNames(List<String> row, int width) {
  final said = [
    for (final x in row)
      if (!isNothing(x)) x.trim(),
  ];
  return row.length == width &&
      said.length >= 2 &&
      2 * said.length > width &&
      said.toSet().length == said.length &&
      !row.any(_isData);
}

/// Whether a row names the columns rather than fills them.
bool _areTitles(List<List<String>> rows, int at, int width) {
  final row = rows[at];
  final said = row.where((x) => !isNothing(x));
  if (said.isEmpty) return false;
  if (!row.any(_isData)) return true;
  // A year can be a title: then the time column still starts with a word.
  final next = rows.skip(at + 1).where((r) => r.length == width).take(20);
  for (var c = 0; c < width; c++) {
    if (isNothing(row[c]) || _isData(row[c]) || next.isEmpty) continue;
    final dates = next.where((r) => _isStamp(r[c])).length;
    if (dates >= 0.8 * next.length) return true;
  }
  return false;
}

final _whole = RegExp(r'^\s*[+-]?\d+\s*$'), _figures = RegExp(r'^\d{1,6}\s*$');
final _upToThree = RegExp(r'^[+-]?\d{1,3}$');
final _threeMore = RegExp(r'^\d{3}([.,]\d+)?$');

/// Spaces that separate columns cannot also stand for a missing value, or
/// group thousands: such lines would be read one column off.
void _checkSpaces(List<List<String>> data, int width, {required int named}) {
  final others = [
    for (final r in data)
      if (r.length != width) r,
  ];
  // "1 200" in a line longer than the others, or than the titles.
  final expected = named > 1 && named < width ? named : width;
  for (final r in data) {
    if (r.length <= expected) continue;
    for (var c = 0; c + 1 < r.length; c++) {
      if (!_upToThree.hasMatch(r[c])) continue;
      if (!_threeMore.hasMatch(r[c + 1])) continue;
      throw TableException(
        'In the line "${r.join(' ')}", is ${r[c]} ${r[c + 1]} one number or '
        'two columns? Spaces separate the columns of this file. Export it '
        'again without spaces in the numbers, or with another separator.',
      );
    }
  }
  if (20 * others.length > data.length) {
    throw TableException(
      'Spaces separate the columns, but ${_lines(others.length)} out of '
      '${data.length} do not have $width cells, such as '
      '"${others.first.join(' ')}". An empty cell cannot be seen between '
      'spaces. Export the file again with another separator.',
    );
  }
}

/// Finds numbers such as 20,5 cut in two by a comma that also separates the
/// columns. Puts them back together when [comma] says so. Returns null when
/// there is nothing to do, and throws when only a person can tell.
(List<String>, List<List<String>>)? _joinDecimals(
  List<List<String>> data,
  int width,
  List<String> titles, {
  required List<String>? before,
  required bool comma,
}) {
  final usual = [
    for (final r in data)
      if (r.length == width) r,
  ];
  if (usual.isEmpty) return null;
  bool halves(int c) =>
      usual.every((r) => _whole.hasMatch(r[c]) && _figures.hasMatch(r[c + 1]));
  // Titles for fewer columns than the lines hold.
  final names = titles.isNotEmpty
      ? titles
      : before != null &&
            !before.any(_isData) &&
            before.length < width &&
            2 * before.length >= width
      ? before
      : null;
  // Whole numbers have one cell, the others have two.
  final longer = [
    for (final r in data)
      if (r.length > width && r.skip(width).any((x) => _figures.hasMatch(x))) r,
  ];
  final uneven = longer.length > 2 && longer.length > 0.02 * data.length;
  var pairs = 0;
  for (var c = 0; c + 1 < width; c++) {
    if (halves(c)) pairs++;
  }
  final short = names != null && names.length < width && pairs > 0;
  final unnamed = names == null && pairs > 0;
  if (!uneven && !short && !unnamed) return null;
  if (!comma && !uneven && !short) {
    var apart = true;
    for (var c = 0; c + 1 < width && apart; c++) {
      apart = !halves(c) || _twoColumns(usual, c);
    }
    if (apart) return (const [], data);
  }
  if (!comma) {
    final example = (uneven ? longer.first : usual.first).join(',');
    throw TableException(
      'In the line "$example", do some commas separate the columns, and others '
      'the decimals? ${unnamed || uneven ? 'Nothing in the file tells' : 'There '
                '${names!.length == 1 ? 'is 1 title' : 'are ${names.length} titles'} for $width cells'}. '
      'Add --decimal , if they are decimals'
      '${short ? '.' : ', or --decimal . if they are columns.'}',
    );
  }

  final columns = names?.length;
  final out = <List<String>>[];
  for (final r in data) {
    final cells = <String>[];
    // The time comes first, and the rest goes by pairs.
    final alone = r.length.isOdd ? 1 : 0;
    for (var c = 0; c < r.length; c++) {
      final pair =
          c >= alone &&
          c + 1 < r.length &&
          _whole.hasMatch(r[c]) &&
          _figures.hasMatch(r[c + 1]);
      cells.add(pair ? '${r[c].trim()},${r[c + 1].trim()}' : r[c]);
      if (pair) c++;
    }
    out.add(cells);
  }
  final wide = _usualWidth(out);
  if (uneven || columns != null && columns != wide) {
    throw const TableException(
      'The commas of this file cannot be told apart. Export it again with '
      'semicolons between the columns, or points for the decimals.',
    );
  }
  return (names ?? const [], out);
}

/// Whether the whole numbers of columns [c] and [c + 1] cannot be the two
/// halves of one number with decimals.
bool _twoColumns(List<List<String>> rows, int c) {
  final right = [for (final r in rows) r[c + 1].trim()];
  final sizes = {for (final x in right) x.length};
  // Decimals have the same length, or never end with a zero: not 5 then 120.
  if (sizes.length > 1 && right.any((x) => x.length > 1 && x.endsWith('0'))) {
    return true;
  }
  // When the whole part moves on, real decimals start again from the other
  // end: 20,98 then 21,02. Here they stay in a narrow band and never do.
  final left = [for (final r in rows) double.parse(r[c])];
  final parts = [for (final x in right) double.parse(x)];
  var full = 1.0;
  for (var i = 0; i < sizes.reduce((a, b) => a > b ? a : b); i++) {
    full *= 10;
  }
  final sorted = [...parts]..sort();
  if (2 * (sorted.last - sorted.first) >= full) return false;
  var moves = 0;
  for (var i = 1; i < rows.length; i++) {
    final move = left[i] - left[i - 1];
    if (move == 0) continue;
    if (2 * (move * full + parts[i] - parts[i - 1]).abs() <= full) return false;
    moves++;
  }
  return moves >= 3;
}

/// InfluxDB puts its series one under the other, with their number in "table".
void _checkSeries(Map<String, List<double>> columns) {
  if (!columns.containsKey('_value')) return;
  final series = columns.remove('table')?.toSet().length ?? 1;
  if (series > 1) {
    throw TableException(
      'This file holds $series series, one after the other. Keep one of them '
      'and try again.',
    );
  }
}
