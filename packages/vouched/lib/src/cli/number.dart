import 'table.dart';

const _nothing = {
  '', 'na', 'n/a', 'nan', 'null', 'none', 'nil', '-', '--', '?', 'nd', //
  '#n/a', 'missing', 'inf', '-inf',
};

/// Whether a cell says that there is no value.
bool isNothing(String cell) => _nothing.contains(cell.trim().toLowerCase());

final _plain = RegExp(r'^[+-]?(\d+([.,]\d*)?|[.,]\d+)([eE][+-]?\d+)?$');
final _bothSigns = RegExp(
  r'^[+-]?\d{1,3}(?:(?:,\d{3})+\.\d*|(?:\.\d{3})+,\d*)$',
);
final _manyGroups = RegExp(r'^[+-]?\d{1,3}(?:(?:,\d{3}){2,}|(?:\.\d{3}){2,})$');

/// One and a fifth, or one thousand two hundred: 1.200 can be both.
final _twoWays = RegExp(r'^[+-]?[1-9]\d{0,2}[.,]\d{3}$');

// Spaces of all kinds and apostrophes, between groups of three digits.
final _spaced = RegExp(
  '^([+-]?\\d{1,3}(?:[ \u00A0\u202F\u2009\'\u2019]\\d{3})+)([.,]\\d*)?\$',
);
final _gaps = RegExp('[ \u00A0\u202F\u2009\'\u2019]');
final _withUnit = RegExp(
  r'^([+-]?[\d.,]*\d[.,]?)\s*([^\d\s.,+\-:/][^\d]{0,9})$',
);

String _clean(String cell) {
  final t = cell.trim().replaceFirst('\u2212', '-');
  return _spaced.hasMatch(t) ? t.replaceAll(_gaps, '') : t;
}

/// Whether a cell holds a number, whatever the country that wrote it.
bool isNumber(String cell) {
  final t = _clean(cell);
  return _plain.hasMatch(t) ||
      _bothSigns.hasMatch(t) ||
      _manyGroups.hasMatch(t);
}

/// The decimal sign that a number proves, `?` if it could be either, and null
/// if it tells nothing.
String? _proof(String t) {
  final comma = t.contains(','), point = t.contains('.');
  if (!comma && !point) return null;
  if (comma && point) {
    return t.lastIndexOf(',') > t.lastIndexOf('.') ? ',' : '.';
  }
  if (_manyGroups.hasMatch(t)) return comma ? '.' : ',';
  if (_twoWays.hasMatch(t)) return '?';
  return comma ? ',' : '.';
}

/// Reads the numbers of a table, written in any country.
final class Numbers {
  Numbers._(this._cells, this._titles, this._decimal, this._units);

  /// Looks at every column first: one cell is seldom enough to tell. Throws a
  /// [TableException] when nothing does.
  factory Numbers.of(
    List<List<String>> cells,
    List<String> titles, {
    required String separator,
    String? decimal,
  }) {
    final units = <int, String>{};
    final clean = <List<String>>[];
    for (var c = 0; c < cells.length; c++) {
      final unit = _unitOf(cells[c]);
      if (unit != null) units[c] = unit;
      clean.add([
        for (final x in cells[c])
          switch (unit == null ? null : _withUnit.firstMatch(x.trim())) {
            final m? when m[2]!.trim() == unit => _clean(m[1]!),
            _ => _clean(x),
          },
      ]);
    }

    final signs = List<String?>.filled(cells.length, null);
    final doubts = <int, String>{};
    for (var c = 0; c < cells.length; c++) {
      for (final x in clean[c]) {
        if (!isNumber(x)) continue;
        final sign = _proof(x);
        if (sign == null) continue;
        if (sign == '?') {
          doubts.putIfAbsent(c, () => x);
        } else if (signs[c] == null) {
          signs[c] = sign;
        } else if (signs[c] != sign && decimal == null) {
          throw TableException(
            '"${titles[c]}" writes its decimals with a comma and with a point. '
            'Add --decimal , or --decimal . to choose.',
          );
        }
      }
    }
    final proven = signs.nonNulls.toSet();
    for (var c = 0; c < cells.length; c++) {
      if (decimal != null) {
        signs[c] = decimal;
      } else if (signs[c] == null && doubts[c] != null) {
        final x = doubts[c]!;
        // Where commas cut the columns, a point outside quotes is a decimal.
        if (separator == ',' && x.contains('.')) {
          signs[c] = '.';
        } else if (proven.length == 1) {
          signs[c] = proven.single;
        } else {
          final whole = x.replaceAll(RegExp('[.,]'), '');
          throw TableException(
            'Is $x in "${titles[c]}" a number with decimals, or $whole? '
            'Nothing in the file tells. Add --decimal , or --decimal . to '
            'choose.',
          );
        }
      }
    }
    return Numbers._(clean, titles, signs, units);
  }

  /// The unit written in every cell of a column, or null.
  static String? _unitOf(List<String> cells) {
    final count = <String, int>{};
    var said = 0;
    for (final x in cells) {
      if (isNothing(x)) continue;
      said++;
      if (isNumber(x)) continue;
      if (_withUnit.firstMatch(x.trim()) case final m?) {
        final unit = m[2]!.trim();
        count[unit] = (count[unit] ?? 0) + 1;
      }
    }
    if (count.isEmpty) return null;
    final top = count.entries.reduce((a, b) => a.value >= b.value ? a : b);
    return top.value >= 0.8 * said ? top.key : null;
  }

  final List<List<String>> _cells;
  final List<String> _titles;
  final List<String?> _decimal;
  final Map<int, String> _units;

  /// Whether a column writes decimals with a comma.
  bool get comma => _decimal.contains(',');

  /// The units found in the cells, by title.
  Map<String, String> get units => {
    for (final e in _units.entries) _titles[e.key]: e.value,
  };

  /// The numbers of column [c], NaN where there is none.
  List<double> column(int c) {
    final comma = _decimal[c] == ',';
    return [
      for (final x in _cells[c])
        if (!isNumber(x))
          double.nan
        else
          double.tryParse(
                comma
                    ? x.replaceAll('.', '').replaceFirst(',', '.')
                    : x.replaceAll(',', ''),
              ) ??
              double.nan,
    ];
  }
}
