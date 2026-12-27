import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:vouched/src/cli/command.dart';
import 'package:vouched/src/cli/stamp.dart';
import 'package:vouched/src/cli/table.dart';
import 'package:vouched/src/words.dart';

import '../bin/vouched.dart' show decode;
import '../tool/signals.dart';

int us(int y, [int m = 1, int d = 1, int h = 0, int min = 0, int s = 0]) =>
    DateTime.utc(y, m, d, h, min, s).microsecondsSinceEpoch;

Report read(String text, [List<String> args = const []]) =>
    Report.of(text, Options.parse(['x', ...args]));

void main() {
  test('titles from an older spreadsheet keep their accents', () {
    final bytes = [0x54, 0xE9, 0x20, 0x80, 0x20, 0x92];
    expect(decode(bytes).runes, [0x54, 0xE9, 0x20, 0x20AC, 0x20, 0x2019]);
    expect(decode(utf8.encode('T\u00e9')), 'T\u00e9');
  });

  group('a table is read without being told its format', () {
    test('ISO dates, commas', () {
      final t = Table.read(
        'time,temp,room\n'
        '2026-01-02T03:04:05Z,20.5,A\n2026-01-02T03:05:05Z,20.6,A\n',
      );
      expect(t.times.first, us(2026, 1, 2, 3, 4, 5));
      expect(t.columns, {
        'temp': [20.5, 20.6],
      });
    });

    test('semicolons, decimal comma, lines about the logger, units', () {
      final t = Table.read(
        '\uFEFFLogger X12\r\nSerial;0045\r\n\r\n'
        'Date;Heure;Temp;Hum\r\n;;degC;%\r\n'
        '02/01/2026;23:59:30;20,5;41\r\n03/01/2026;00:00:30;20,6;42\r\n'
        '31/01/2026;00:01:30;;42\r\n',
      );
      expect(t.timeName, 'Date and Heure');
      expect(t.times, [
        us(2026, 1, 2, 23, 59, 30),
        us(2026, 1, 3, 0, 0, 30),
        us(2026, 1, 31, 0, 1, 30),
      ]);
      expect(t.columns['Temp']!.take(2), [20.5, 20.6]);
      expect(t.columns['Temp']!.last, isNaN);
      expect(t.notes.first, 'columns separated by semicolons, decimal comma');
    });

    test('numbers since 1970, in any unit', () {
      for (final (text, step) in [
        ('1767225600,1767225601', 1),
        ('1767225600000,1767225601000', 1),
        ('1767225600000000,1767225601000000', 1),
        ('1767225600000000000,1767225601000000000', 1),
      ]) {
        final [a, b] = text.split(',');
        final t = Table.read('timestamp;v\n$a;5\n$b;6\n');
        expect(t.times.first, us(2026));
        expect(t.times[1] - t.times[0], step * 1000000);
      }
    });

    test('time counted from the start, in the unit of the title', () {
      expect(Table.read('t (ms),v\n0,1\n250,2\n').times[1], 250000);
      expect(Table.read('elapsed_min,v\n0,1\n2,2\n').times[1], 120000000);
      expect(Table.read('Time,v\n0,1\n0.5,2\n').times[1], 500000);
    });

    test('hours with no date go on after midnight', () {
      final t = Table.read('time,v\n23:59:59,1\n00:00:00,2\n00:00:01,3\n');
      expect(t.times[1] - t.times[0], 1000000);
      expect(t.times[2] - t.times[1], 1000000);
    });

    test('no time at all is said, and lines are counted', () {
      final t = Table.read('a,b\n5,7\n6,8\n7,8\n');
      expect(t.timeName, isNull);
      expect(t.notes.join(), contains('gaps cannot be seen'));
      expect(t.columns.keys, ['a', 'b']);
    });

    test('quotes, twin titles, cut lines', () {
      final t = Table.read(
        'time,"a, left",v,v\n'
        '2026-01-01 00:00:00,1,"2",3\n2026-01-01 00:00:01,1,2,3\n'
        '2026-01-01 00:00:02,1,2,3\n2026-01\n',
      );
      expect(t.columns.keys, ['a, left', 'v', 'v (2)']);
      expect(t.notes.join(), contains('1 line cut or broken'));
    });
  });

  group('a date that could be read two ways', () {
    // Every hour, for five days.
    String two(int i) => '$i'.padLeft(2, '0');
    String hours(String Function(int) date) => [
      'date,v',
      for (var i = 0; i < 120; i++) '${date(i ~/ 24 + 1)} ${i % 24}:00,$i',
    ].join('\n');

    test('is settled by the steps when they can tell', () {
      final a = Table.read(hours((d) => '$d/03/2026'));
      expect(a.times.last - a.times.first, 119 * 3600 * 1000000);
      expect(a.notes.join(), contains('day first'));
      final b = Table.read(hours((d) => '03/$d/2026'));
      expect(b.times.last - b.times.first, 119 * 3600 * 1000000);
      expect(b.notes.join(), contains('month first'));
    });

    test('is asked about when twelve days could be twelve months', () {
      expect(
        () => Table.read(
          ['date,v', for (var d = 1; d <= 12; d++) '$d/03/2026,$d'].join('\n'),
        ),
        throwsA(isA<TableException>()),
      );
    });

    test('is asked about when three days could be three months', () {
      String visits(String Function(int) date) => [
        'date,v',
        for (var d = 2; d <= 4; d++)
          for (var m = 10; m < 30; m++) '${date(d)}/2026 08:$m,$m',
      ].join('\n');
      // The 1st of three months, or three days in a row: both are likely.
      for (final text in [visits((d) => '01/0$d'), visits((d) => '0$d/01')]) {
        expect(() => Table.read(text), throwsA(isA<TableException>()));
      }
    });

    test('is settled by one midnight, even with a long gap elsewhere', () {
      final text = [
        'date,v',
        for (var m = 0; m < 60; m++) '01/03/2026 23:${two(m)},$m',
        for (var m = 0; m < 60; m++) '02/03/2026 00:${two(m)},$m',
        for (var m = 0; m < 60; m++) '09/06/2026 10:${two(m)},$m',
      ].join('\n');
      final t = Table.read(text);
      expect(t.notes.join(), contains('day first'));
      expect(t.times.first, us(2026, 3, 1, 23));
      expect(t.times.last, us(2026, 6, 9, 10) + 59 * 60000000);
    });

    test('is asked about when they cannot', () {
      const text = 'date time,v\n03/04/2026 10:00,1\n03/04/2026 10:01,2\n';
      expect(
        () => Table.read(text),
        throwsA(
          isA<TableException>().having(
            (e) => e.message,
            'message',
            allOf(contains('03/04/2026'), contains('--day-first')),
          ),
        ),
      );
      expect(
        Table.read(text, const Hints(dates: DateOrder.day)).times.first,
        us(2026, 4, 3, 10),
      );
      expect(
        Table.read(text, const Hints(dates: DateOrder.month)).times.first,
        us(2026, 3, 4, 10),
      );
    });

    test('impossible dates are not turned into other days', () {
      final t = Table.read(
        'date,v\n30/02/2026,1\n27/02/2026,2\n28/02/2026,3\n'
        '${[for (var i = 1; i < 20; i++) '$i/03/2026,4'].join('\n')}\n',
      );
      expect(t.times.first, us(2026, 2, 27));
      expect(t.notes.join(), contains('1 line without a readable time'));
    });
  });

  test('what cannot be read is refused in plain words', () {
    for (final text in ['', 'a,b', 'hello\nworld', 'a,b\nx,y\nz,t']) {
      expect(() => Table.read(text), throwsA(isA<TableException>()));
    }
    for (final args in [
      ['--range', '5'],
      ['--range', '9:2'],
      ['--good'],
      ['--nothing', 'x'],
      ['--what'],
      ['--leave-out', 'all'],
      ['second.csv'],
    ]) {
      expect(() => read('t,v\n0,1\n1,2', args), throwsA(isA<TableException>()));
    }
  });

  test('the whole way, from a file to its flags', () {
    final s = heartRate(1200).withSpikes([600], 80);
    final text = [
      'timestamp;hr',
      for (var i = 0; i < s.values.length; i++)
        if (i < 800 || i > 900) '${s.at(i).toIso8601String()};${s.values[i]}',
    ].join('\n');
    final r = read(text, ['--range', '20:250']);
    expect(r.exitCode, 0);
    expect('$r', allOf(contains('gap: 1'), contains('spike: ')));
    final flags = r.flags.toList();
    expect(flags.first, 'time,hr,hr flag,hr why');
    // Surely wrong: left empty, unless the whole column must stay.
    expect(flags[601], endsWith(',,4,spike'));
    final whole = read(text, ['--leave-out', 'nothing']).flags.toList();
    expect(whole[601], endsWith('${exact(s.values[600]!)},3,spike'));
    expect(flags, hasLength(1100));
    final json = jsonDecode(r.toJson()) as Map<String, Object?>;
    expect(json['columns'], hasLength(1));
    expect(read(text, ['--good', '99.99']).exitCode, 1);
    expect(read(text, ['--good', '90']).exitCode, 0);
  });

  test('numbers keep their size', () {
    expect(number(120.4), '120');
    expect(number(1200), '1200');
    expect(number(0.05), '0.05');
    expect(number(2.5), '2.5');
    expect(number(20.04), '20');
    expect(exact(999.99), '999.99');
    expect(exact(-999), '-999');
    expect(span(const Duration(minutes: 100)), '100 min');
    expect(percent(0.99999), 'over 99.9%');
    expect(percent(1), '100%');
  });

  test('the version is the one of the package', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('\nversion: $version\n'),
    );
  }, testOn: 'vm');
}
