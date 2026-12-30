import 'dart:convert';

import '../audit.dart';
import '../reading.dart';
import '../words.dart';
import '../rules.dart';
import 'clock.dart';
import 'stamp.dart';
import 'table.dart';

/// What the command prints with `--help`.
const usage = '''
Catches bad sensor readings in a CSV file, gives the reason for each one, and
says how small a fault it can see.

vouched <file.csv>
vouched - < file.csv

There is usually nothing to set. Separator, decimal sign, dates, rhythm and
noise are recognised from the content. When it does not tell, the command stops
and asks.

  --range <min:max>     what is physically possible, such as 20:250, for every
                        column read: add --column to choose one
  --column <title>      check this column only (repeatable)
  --only <title=word>   read only the lines where this column is this word
  --time <title>        the column that holds the time, or "none"
  --day-first           03/04/26 is the 3rd of April
  --month-first         03/04/26 is the 4th of March
  --year-first          26-03-04 is the 4th of March
  --decimal <, or .>    the sign before the decimals
  --unit <unit>         the unit of a time in numbers: us, ms, s, min or h
  --clock <hh:mm|mm:ss> what 05:12 means
  --nothing <code>      a value that means "nothing", such as -200 (repeatable)
  --leave-out <what>    what leaves the results: sure (what is surely wrong, the
                        usual choice), marked (all that is marked) or nothing
                        (only a known code, a value out of range or a
                        time that goes back)
  --flags <out.csv>     write every value with its flag and its reason
  --json                print the report for a program
  --good <percent>      exit with 1 if a column has fewer good values
  --help, --version

Exit codes: 0 read, 1 below --good, 2 not read.''';

/// The version printed with `--version`, the same as in pubspec.yaml.
const version = '0.4.2';

/// What the person asked for.
final class Options {
  Options._();

  /// Reads the arguments. Throws a [TableException] when one makes no sense.
  factory Options.parse(List<String> given) {
    final args = [
      for (final a in given)
        // --range=15:30 is the same as --range 15:30.
        if (a.startsWith('--') && a.contains('=')) ...[
          a.substring(0, a.indexOf('=')),
          a.substring(a.indexOf('=') + 1),
        ] else
          a,
    ];
    final o = Options._();
    var i = 0;
    String next(String name) {
      if (++i >= args.length) throw TableException('$name needs a value.');
      return args[i];
    }

    double numberFor(String name, String text) =>
        double.tryParse(text) ??
        (throw TableException('$name needs a number, not "$text".'));

    T one<T extends Object>(String name, String text, Map<String, T> known) =>
        known[text] ??
        (throw TableException(
          '$name takes ${known.keys.map((k) => '"$k"').join(' or ')}.',
        ));

    for (; i < args.length; i++) {
      final a = args[i];
      switch (a) {
        case '--help' || '-h':
          o.help = true;
        case '--version':
          o.showVersion = true;
        case '--json':
          o.json = true;
        case '--day-first':
          o.dates = DateOrder.day;
        case '--month-first':
          o.dates = DateOrder.month;
        case '--year-first':
          o.dates = DateOrder.year;
        case '--decimal':
          o.decimal = one(a, next(a), const {',': ',', '.': '.'});
        case '--unit':
          o.unit = one(a, next(a), TimeUnit.values.asNameMap());
        case '--clock':
          o.minutes = one(a, next(a), const {'hh:mm': false, 'mm:ss': true});
        case '--column':
          o.columns.add(next(a));
        case '--only':
          final said = next(a);
          final cut = said.indexOf('=');
          if (cut < 1) {
            throw const TableException('--only is written title=word.');
          }
          o.only = (said.substring(0, cut), said.substring(cut + 1));
        case '--time':
          o.time = next(a);
        case '--nothing':
          o.placeholders.add(numberFor(a, next(a)));
        case '--leave-out':
          o.leaveOut = one(a, next(a), LeaveOut.values.asNameMap());
        case '--flags':
          o.flags = next(a);
        case '--good':
          o.good = numberFor(a, next(a));
        case '--range':
          final parts = next(a).split(':');
          if (parts.length != 2) {
            throw const TableException('--range is written min:max.');
          }
          o.min = parts[0].isEmpty ? null : numberFor(a, parts[0]);
          o.max = parts[1].isEmpty ? null : numberFor(a, parts[1]);
          if (o.min != null && o.max != null && o.min! >= o.max!) {
            throw const TableException('--range starts with the smaller one.');
          }
        case _ when a.startsWith('-') && a != '-':
          throw TableException('Unknown option $a. See --help.');
        case _ when o.file != null:
          throw const TableException('One file at a time.');
        case _:
          o.file = a;
      }
    }
    return o;
  }

  /// The file to read, `-` for the standard input.
  String? file;

  /// Whether to print the help, the version, or JSON.
  bool help = false, showVersion = false, json = false;

  /// Which columns to check. All of them when empty.
  final columns = <String>[];

  /// What the person says of the file, see [Hints].
  String? time, decimal;

  /// See [Hints].
  DateOrder? dates;

  /// See [Hints].
  TimeUnit? unit;

  /// See [Hints].
  bool? minutes;

  /// See [Hints].
  (String, String)? only;

  /// What is physically possible.
  double? min, max;

  /// Values that mean "nothing".
  final placeholders = <double>{};

  /// What leaves the results.
  LeaveOut leaveOut = LeaveOut.sure;

  /// Where to write the flags.
  String? flags;

  /// The smallest share of good values accepted, in percent.
  double? good;
}

/// What came out of a file.
final class Report {
  Report._(this.table, this.audits, this.options);

  /// Reads [text] and checks its columns.
  factory Report.of(String text, Options options) {
    final table = Table.read(
      text,
      Hints(
        time: options.time,
        dates: options.dates,
        decimal: options.decimal,
        unit: options.unit,
        minutes: options.minutes,
        only: options.only,
      ),
    );
    for (final c in options.columns) {
      if (!table.columns.containsKey(c)) {
        throw TableException(
          'There is no column of numbers "$c". '
          'Columns: ${table.columns.keys.join(', ')}.',
        );
      }
    }
    return Report._(table, {
      for (final MapEntry(:key, :value) in table.columns.entries)
        if (options.columns.isEmpty || options.columns.contains(key))
          key: Audit.columns(
            table.times,
            value,
            min: options.min,
            max: options.max,
            placeholders: options.placeholders,
            leaveOut: options.leaveOut,
            source: key,
          ),
    }, options);
  }

  /// The file as it was understood.
  final Table table;

  /// One audit for each column.
  final Map<String, Audit> audits;

  /// What was asked.
  final Options options;

  /// 1 when a column has fewer good values than asked for.
  int get exitCode {
    final least = options.good;
    if (least == null) return 0;
    return audits.values.any(
          (a) => 100 * a.count(Quality.good) / a.length < least,
        )
        ? 1
        : 0;
  }

  /// The report for a program.
  String toJson() => const JsonEncoder.withIndent('  ').convert({
    'vouched': version,
    'read': table.notes,
    'utc': table.zoned,
    'columns': [
      for (final a in audits.values)
        table.zoned ? a.toJson() : _bare(a.toJson()),
    ],
  });

  /// A file that does not say its time zone gets its own times back, without
  /// the Z that would call them UTC.
  static Object? _bare(Object? json) => switch (json) {
    final Map<String, Object?> m => {
      for (final e in m.entries)
        e.key: switch (e) {
          MapEntry(key: 'from' || 'to', value: final String t) => _local(t),
          _ => _bare(e.value),
        },
    },
    final List<Object?> l => [for (final v in l) _bare(v)],
    _ => json,
  };

  static String _local(String iso) =>
      iso.endsWith('Z') ? iso.substring(0, iso.length - 1) : iso;

  @override
  String toString() {
    final b = StringBuffer('Read: ${table.notes.join('; ')}\n');
    for (final a in audits.values) {
      b.writeln('\n${a.report(zone: table.zoned)}');
      final worst = [...a.episodes]
        ..sort((x, y) => _weight(y).compareTo(_weight(x)));
      if (worst.isEmpty) continue;
      final shown = worst.take(8).toList()
        ..sort((x, y) => x.from.compareTo(y.from));
      b.writeln(
        '\nWhere${worst.length > 8 ? ', the 8 longest of ${worst.length}' : ''}',
      );
      for (final e in shown) {
        b.writeln('  ${e.describe(zone: table.zoned)}');
      }
    }
    return b.toString().trimRight();
  }

  static int _weight(Episode e) => e.length.inMicroseconds;

  /// Every value with its verdict, as a CSV file. A refused value is left
  /// empty: what the sensor said is in the original file.
  Iterable<String> get flags sync* {
    final all = audits.values.toList();
    yield [
      'time',
      for (final name in audits.keys) ...[
        _cell(name),
        _cell('$name flag'),
        _cell('$name why'),
      ],
    ].join(',');
    final codes = [for (final a in all) a.qartod];
    for (var i = 0; i < all.first.length; i++) {
      final time = all.first[i].time.toIso8601String();
      final cells = <String>[if (table.zoned) time else _local(time)];
      for (var k = 0; k < all.length; k++) {
        final r = all[k][i];
        cells
          ..add(r.value == null ? '' : exact(r.value!))
          ..add('${codes[k][i]}')
          ..add(r.reasons.map((x) => x.label).join('; '));
      }
      yield cells.join(',');
    }
  }

  static String _cell(String text) => text.contains(RegExp('[",\n]'))
      ? '"${text.replaceAll('"', '""')}"'
      : text;
}
