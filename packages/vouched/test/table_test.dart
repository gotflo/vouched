import 'package:test/test.dart';
import 'package:vouched/src/cli/clock.dart';
import 'package:vouched/src/cli/stamp.dart';
import 'package:vouched/src/cli/table.dart';

int us(int y, [int m = 1, int d = 1, int h = 0, int min = 0, int s = 0]) =>
    DateTime.utc(y, m, d, h, min, s).microsecondsSinceEpoch;

String at(int i) => '2026-03-01 08:${'${i % 60}'.padLeft(2, '0')}:00';

/// A file of thirty lines, one a minute.
String file(String title, String Function(int) line) =>
    [title, for (var i = 0; i < 30; i++) line(i)].join('\n');

Matcher asks(String option) => throwsA(
  isA<TableException>().having((e) => e.message, 'message', contains(option)),
);

const minute = 60000000;

void main() {
  group('numbers', () {
    List<double> values(String text, [Hints hints = const Hints()]) =>
        Table.read(text, hints).columns.values.first;

    test('thousands of every country', () {
      for (final (cell, plain) in [
        ('"1,200.5"', 1200.5),
        ('"1,234,567"', 1234567.0),
        ('1 200.5', 1200.5),
        ('1\u00A0200.5', 1200.5),
        ("1'200.5", 1200.5),
        ('-1200.5', -1200.5),
        ('\u22121200.5', -1200.5),
        ('1.2e3', 1200.0),
      ]) {
        final t = file('time,v', (i) => '${at(i)},$cell');
        expect(values(t).first, plain, reason: cell);
      }
      for (final (cell, plain) in [
        ('1.200,5', 1200.5),
        ('1\u202F200,5', 1200.5),
        ('1.234.567', 1234567.0),
        ('0,125', 0.125),
      ]) {
        final t = file('time;v', (i) => '${at(i)};$cell');
        expect(values(t).first, plain, reason: cell);
      }
    });

    test('thousands among smaller numbers', () {
      final t = file(
        'time;v',
        (i) => '${at(i)};${i.isEven ? '901,5' : '1\u00A0000,5'}',
      );
      expect(values(t).take(2), [901.5, 1000.5]);
      final u = file(
        'time;v',
        (i) => '${at(i)};${i.isEven ? '901,5' : '1.000,5'}',
      );
      expect(values(u).take(2), [901.5, 1000.5]);
    });

    test('1.200 is asked about when nothing tells', () {
      final german = file('time;v', (i) => '${at(i)};1.200');
      expect(() => Table.read(german), asks('--decimal'));
      expect(values(german, const Hints(decimal: ',')).first, 1200);
      expect(values(german, const Hints(decimal: '.')).first, 1.2);
      final excel = file('time,v', (i) => '${at(i)},"1,200"');
      expect(() => Table.read(excel), asks('--decimal'));
      expect(values(excel, const Hints(decimal: '.')).first, 1200);
    });

    test('1.200 is settled by the rest of the file', () {
      expect(values(file('time,v', (i) => '${at(i)},1.200')).first, 1.2);
      expect(values(file('time;v', (i) => '${at(i)};$i.200'))[3], 3.2);
      final t = file('time;v;w', (i) => '${at(i)};1.200;20,5');
      expect(values(t).first, 1200);
      final u = file('time,v,w', (i) => '${at(i)},"1,200",20.5');
      expect(values(u).first, 1200);
    });

    test('a comma that cuts its own decimals is never read as columns', () {
      final t = file('time,temp', (i) => '${at(i)},20,$i');
      expect(() => Table.read(t), asks('--decimal ,'));
      final r = Table.read(t, const Hints(decimal: ','));
      expect(r.columns.keys, ['temp']);
      expect(r.columns['temp']!.take(3), [20.0, 20.1, 20.2]);
      expect(r.times[1] - r.times[0], minute);

      final two = file('time,temp,hum', (i) => '${at(i)},20,5,41,2');
      expect(() => Table.read(two), asks('--decimal ,'));
      expect(Table.read(two, const Hints(decimal: ',')).columns, {
        'temp': everyElement(20.5),
        'hum': everyElement(41.2),
      });

      // Whole numbers lose their decimals: some lines are shorter.
      final mixed = file(
        'time,temp',
        (i) => '${at(i)},20${i % 5 == 0 ? ',5' : ''}',
      );
      expect(() => Table.read(mixed), throwsA(isA<TableException>()));
    });

    test('one column alone', () {
      final point = file('temp', (i) => '20.${i % 10}');
      expect(values(point).take(3), [20.0, 20.1, 20.2]);
      final comma = file('temp', (i) => '20,${i % 10}');
      expect(() => Table.read(comma), asks('--decimal ,'));
      expect(values(comma, const Hints(decimal: ',')).take(3), [
        20.0, 20.1, 20.2, //
      ]);
      final bare = [for (var i = 0; i < 30; i++) '20,${i % 10}'].join('\n');
      expect(() => Table.read(bare), asks('--decimal'));
      expect(Table.read(bare, const Hints(decimal: '.')).columns, hasLength(2));
      expect(Table.read(bare, const Hints(decimal: ',')).columns, hasLength(1));
    });

    test('whole numbers without titles are columns, when they prove it', () {
      final bare = [
        for (var i = 0; i < 30; i++)
          '${1037 + 1000 * i},${20 + i % 3},${45 + i % 4}',
      ].join('\n');
      final t = Table.read(bare);
      expect(t.columns.keys, ['column 1', 'column 2', 'column 3']);
      expect(t.columns['column 3']!.take(2), [45, 46]);
      expect(t.notes.join(), contains('every comma is taken as a separator'));
      // 20,3 then 20,7: the same whole part, and decimals of every size.
      final doubt = [
        for (var i = 0; i < 30; i++) '$i,20,${i * 7 % 10}',
      ].join('\n');
      expect(() => Table.read(doubt), asks('--decimal'));
    });

    test('a unit in the cells is set aside, and said', () {
      final t = Table.read(file('time,v', (i) => '${at(i)},20.$i C'));
      expect(t.columns['v']!.first, 20);
      expect(t.notes, contains('"v" is in C'));
    });

    test('a cell that cannot be read is said, not taken for silence', () {
      final t = Table.read(
        file('time,v', (i) => '${at(i)},${i == 7 ? 'error 12' : '20.5'}'),
      );
      expect(t.columns['v']![7], isNaN);
      expect(t.notes.join(), contains('1 cell of "v" could not be read'));
      expect(t.notes.join(), contains('error 12'));
    });
  });

  group('time', () {
    void reads(
      String text,
      int first,
      int step, {
      Hints hints = const Hints(),
      String? name,
    }) {
      final t = Table.read(text, hints);
      expect(t.times.first, first, reason: text.split('\n')[1]);
      expect(t.times[1] - t.times[0], step, reason: text.split('\n')[1]);
      if (name != null) expect(t.timeName, name);
    }

    String two(int i) => '$i'.padLeft(2, '0');

    test('compact dates', () {
      reads(
        file('timestamp,v', (i) => '2026030108${two(i)}00,5'),
        us(2026, 3, 1, 8),
        minute,
      );
      reads(
        file('date,v', (i) => '202603${two(i + 1)},5'),
        us(2026, 3),
        86400000000,
      );
      reads(
        file('time,v', (i) => '20260301T08${two(i)}00Z,5'),
        us(2026, 3, 1, 8),
        minute,
      );
    });

    test('months with a name', () {
      for (final date in [
        '01 Mar 2026 08:MM:00',
        '1 mars 2026 08:MM',
        '01-Mar-26 08:MM:00',
        '"Mar 1, 2026 8:MM:00 AM"',
        '"Sunday, March 1, 2026 8:MM AM"',
        'Sun Mar  1 08:MM:00 2026',
        '1 mars 2026 8 h MM',
      ]) {
        reads(
          file('when,v', (i) => '${date.replaceAll('MM', two(i))},5'),
          us(2026, 3, 1, 8),
          minute,
        );
      }
      reads(
        file('d,v', (i) => '${i + 1} d\u00E9c. 2025,5'),
        us(2025, 12),
        86400000000,
      );
    });

    test('months of other languages', () {
      for (final (date, month) in [
        ('15. M\u00E4rz 2026', 3),
        ('15. Dezember 2026', 12),
        ('15 de enero de 2026', 1),
        ('15 ene 2026', 1),
        ('15 abr 2026', 4),
        ('15 dic 2026', 12),
        ('15 gennaio 2026', 1),
        ('15 maggio 2026', 5),
        ('15 giugno 2026', 6),
        ('15 luglio 2026', 7),
        ('15 settembre 2026', 9),
        ('15 ottobre 2026', 10),
        ('15 de mar\u00E7o de 2026', 3),
        ('15 outubro 2026', 10),
        ('15 maart 2026', 3),
        ('15 mrt 2026', 3),
        ('15 mei 2026', 5),
      ]) {
        reads(
          file('when,v', (i) => '$date 08:${two(i)},5'),
          us(2026, month, 15, 8),
          minute,
        );
      }
    });

    test('the day of the week before a date in figures', () {
      // Every hour for two days: the steps settle the order.
      for (final day in ['lun.', 'Mon', 'Mo.,']) {
        reads(
          file(
            'Date;v',
            (i) => '$day 0${i ~/ 24 + 1}/03/2026 ${two(i % 24)}:00;5',
          ),
          us(2026, 3),
          60 * minute,
        );
      }
    });

    test('time zones in letters, when they have one meaning', () {
      for (final (zone, hours) in [
        ('UTC', 0),
        ('CET', 1),
        ('CEST', 2),
        ('EEST', 3),
        ('JST', 9),
        ('EST', -5),
        ('HAE', -4),
        ('PDT', -7),
      ]) {
        final t = Table.read(file('time,v', (i) => '${at(i)} $zone,5'));
        expect(t.times.first, us(2026, 3, 1, 8 - hours), reason: zone);
        expect(t.zoned, isTrue);
      }
      for (final zone in ['CST', 'BST', 'IST']) {
        final t = file('time,v', (i) => '${at(i)} $zone,5');
        expect(() => Table.read(t), asks('$zone is the name of several'));
      }
    });

    test('days of a spreadsheet', () {
      final day = file('Date;v', (i) => '${46082 + i};5');
      reads(day, us(2026, 3), 86400000000);
      final fine = file(
        'Date;v',
        (i) =>
            '${(46082 + i / 1440).toStringAsFixed(8).replaceAll('.', ',')};5,5',
      );
      final t = Table.read(fine);
      expect(t.times[29] - t.times[0], closeTo(29 * minute, 2000));
    });

    test('two figures for the year are asked about', () {
      final t = file('time,v', (i) => '26-03-01 08:${two(i)}:00,5');
      expect(() => Table.read(t), asks('--year-first'));
      reads(
        t,
        us(2026, 3, 1, 8),
        minute,
        hints: const Hints(dates: DateOrder.year),
      );
      reads(
        t,
        us(2001, 3, 26, 8),
        minute,
        hints: const Hints(dates: DateOrder.day),
      );
      // A night in the middle settles it.
      reads(
        file('time,v', (i) => '26-03-0${i ~/ 24 + 1} ${two(i % 24)}:00,5'),
        us(2026, 3),
        60 * minute,
      );
    });

    test('minutes and seconds are asked about', () {
      final t = file('Elapsed,v', (i) => '00:${two(i)},5');
      expect(() => Table.read(t), asks('--clock'));
      reads(t, 0, 1000000, hints: const Hints(minutes: true));
      reads(t, 0, minute, hints: const Hints(minutes: false));
      reads(file('time,v', (i) => '14:${two(i)},5'), 14 * 60 * minute, minute);
    });

    test('the date that moves is the time', () {
      final influx = [
        '#group,false,false,true,true,false,false',
        '#datatype,string,long,dateTime:RFC3339,dateTime:RFC3339,dateTime:RFC3339,double',
        '#default,_result,,,,,',
        ',result,table,_start,_stop,_time,_value',
        for (var i = 0; i < 30; i++)
          ',,0,2026-03-01T00:00:00Z,2026-03-02T00:00:00Z,'
              '2026-03-01T08:${two(i)}:00Z,20.5',
      ].join('\r\n');
      reads(influx, us(2026, 3, 1, 8), minute, name: '_time');
      expect(Table.read(influx).columns.keys, ['_value']);
      expect(
        () => Table.read(
          influx.replaceAll(
            ',,0,2026-03-01T00:00:00Z,2026-03-02T00:00:00Z,2026-03-01T08:1',
            ',,1,2026-03-01T00:00:00Z,2026-03-02T00:00:00Z,2026-03-01T08:1',
          ),
        ),
        asks('2 series'),
      );
      reads(
        file('day,timestamp,v', (i) => '2026-03-01,${at(i)},5'),
        us(2026, 3, 1, 8),
        minute,
        name: 'timestamp',
      );
      final both = Table.read(
        file('received,measured,v', (i) => '${at(i + 1)},${at(i)},5'),
      );
      expect(both.notes.join(), contains('"measured" could be it too'));
    });

    test('a counter of a small board', () {
      reads(file('millis,v', (i) => '${i * 250},5'), 0, 250000, name: 'millis');
      reads(file('micros,v', (i) => '${i * 250},5'), 0, 250);
      reads(file('Time (ms),v', (i) => '${i * 250},5'), 0, 250000);
      reads(file('time;v\nms;C', (i) => '${i * 250};5'), 0, 250000);
      final t = Table.read(file('time,v', (i) => '${i * 250},5'));
      expect(t.times[1], 250000000);
      expect(t.notes.join(), contains('--unit'));
      reads(
        file('time,v', (i) => '${i * 250},5'),
        0,
        250000,
        hints: const Hints(unit: TimeUnit.ms),
      );
    });

    test('a count since the start is not a date since 1970', () {
      // A board switched on two weeks ago.
      for (final title in ['millis', 'time_ms', 'Time (ms)']) {
        final t = Table.read(
          file('$title,v', (i) => '${1200000000 + 1000 * i},5'),
        );
        expect(t.times.first, 1200000000000, reason: title);
        expect(t.times[1] - t.times[0], 1000000, reason: title);
        expect(t.notes.join(), contains('counted in milliseconds'));
        expect(t.zoned, isFalse);
      }
      reads(
        file('micros,v', (i) => '${2000000000 + 1000000 * i},5'),
        2000000000,
        1000000,
      );
      // The same unit, and a date.
      final dated = Table.read(
        file('time_ms,v', (i) => '${1772352000000 + 1000 * i},5'),
      );
      expect(dated.times.first, us(2026, 3, 1, 8));
      expect(dated.notes.join(), contains('in milliseconds since 1970'));

      // With no unit, lines exactly 1000 apart can be both.
      final bare = file('time,v', (i) => '${1200000000 + 1000 * i},5');
      expect(() => Table.read(bare), asks('--unit ms'));
      reads(
        bare,
        1200000000000000,
        1000000000,
        hints: const Hints(unit: TimeUnit.s),
      );
      reads(
        bare,
        1200000000000,
        1000000,
        hints: const Hints(unit: TimeUnit.ms),
      );
      for (final step in [1, 60, 900, 3600]) {
        reads(
          file('time,v', (i) => '${1772352000 + step * i},5'),
          us(2026, 3, 1, 8),
          step * 1000000,
        );
      }
    });

    test('the unit of a title is believed, or asked about', () {
      // Seconds since midnight are not the days of a spreadsheet.
      reads(
        file('time_s,v', (i) => '${43200.25 + i / 4},5'),
        43200250000,
        250000,
      );
      final t = file('time (s),v', (i) => '${1772352000000 + 1000 * i},5');
      expect(() => Table.read(t), asks('--unit'));
      reads(
        t,
        us(2026, 3, 1, 8),
        1000000,
        hints: const Hints(unit: TimeUnit.ms),
      );
    });

    test('a short title is not the time without a proof', () {
      for (final (titles, line) in <(String, String Function(int))>[
        ('T (K),P', (i) => '${290 + i / 2},1.$i'),
        ('h,flow', (i) => '${1 + i / 10},${3 + i % 4}'),
        ('min,max,moy', (i) => '$i,${30 + i % 3},${20 + i % 5}'),
        ('t,v', (i) => '${i * i},5'),
      ]) {
        final t = Table.read(file(titles, line));
        final title = titles.split(',').first;
        expect(t.timeName, isNull, reason: titles);
        expect(t.columns.keys.first, title);
        expect(t.notes.join(), contains('--time "$title"'));
      }
      reads(file('t,v', (i) => '${i / 2},5'), 0, 500000, name: 't');
      reads(file('h,v', (i) => '${i / 10},5'), 0, 360000000, name: 'h');
      reads(file('T (s),v', (i) => '${20 + i / 2},5'), 20000000, 500000);
      // A title in full words goes first.
      reads(file('min,elapsed,v', (i) => '$i,${i * 10},5'), 0, 10000000);
    });

    test('hours written in figures', () {
      final gps = file(
        'time,speed',
        (i) => '08${two(i ~/ 2)}${two(i % 2 * 30)},12.5',
      );
      reads(gps, 8 * 60 * minute, 30000000, name: 'time');
      expect(Table.read(gps).times[3] - Table.read(gps).times[0], 90000000);
      expect(Table.read(gps).notes.join(), contains('080000 is read as'));
      reads(file('time,v', (i) => '08${two(i)},5'), 8 * 60 * minute, minute);

      // The date beside it has six figures too, in an order to be told.
      final dated = file(
        'date,time,lat',
        (i) => '010326,08${two(i)}00.00,48.$i',
      );
      expect(() => Table.read(dated), asks('--day-first'));
      final t = Table.read(dated, const Hints(dates: DateOrder.day));
      expect(t.times.first, us(2026, 3, 1, 8));
      expect(t.times[1] - t.times[0], minute);
      expect(t.timeName, 'date and time');
      expect(t.columns.keys, ['lat']);

      // A counter padded with zeros goes on evenly as a number.
      final padded = [
        'time,v',
        for (var i = 0; i < 20; i++) '${'${i * 250}'.padLeft(6, '0')},5',
      ].join('\n');
      expect(Table.read(padded).times[1], 250000000);
      expect(Table.read(padded).notes.join(), contains('--unit'));
    });

    test('a column that grows is not the time for that', () {
      for (final title in ['update_count', 'T_ext', 'energy', 'temperature']) {
        final t = Table.read(file('$title,v', (i) => '${1200000000 + i},5.$i'));
        expect(t.timeName, isNull, reason: title);
        expect(t.columns.keys, [title, 'v']);
        expect(t.notes.join(), contains('--time "$title"'));
      }
    });

    test('a time that cannot be read is refused, not replaced', () {
      final t = file('Date,v', (i) => 'week $i,5');
      expect(() => Table.read(t), asks('--time none'));
      expect(Table.read(t, const Hints(time: 'none')).columns.keys, ['v']);
      final far = file('timestamp,v', (i) => '9${'0' * 20}$i,5');
      expect(() => Table.read(far), throwsA(isA<TableException>()));
    });

    test('a file without a time zone keeps its own hours', () {
      expect(Table.read(file('time,v', (i) => '${at(i)},5')).zoned, isFalse);
      expect(Table.read(file('time,v', (i) => '${at(i)}Z,5')).zoned, isTrue);
      expect(
        Table.read(file('time,v', (i) => '${at(i)}-05:00,5')).zoned,
        isTrue,
      );
    });
  });

  group('the shape of the table', () {
    test('columns of words are named, not forgotten', () {
      final t = Table.read(file('time,v,state', (i) => '${at(i)},5,ON'));
      expect(t.columns.keys, ['v']);
      expect(t.notes, contains('left out, not numbers: "state"'));
    });

    test('spaces, when nothing else separates', () {
      final t = Table.read(file('date time temp', (i) => '${at(i)} 20.$i'));
      expect(t.notes.first, 'columns separated by spaces');
      expect(t.timeName, 'date and time');
      expect(t.times[1] - t.times[0], minute);
      expect(t.columns['temp']!.first, 20);
      final one = Table.read(file('v', (i) => '1 200.$i'));
      expect(one.columns['v']!.first, 1200);
    });

    test('spaces between the columns, and commas for the decimals', () {
      String line(int i) =>
          '0${i ~/ 24 + 1}/03/2026 ${'${i % 24}'.padLeft(2, '0')}:00:00';
      final t = Table.read(
        file('Date Heure Temp', (i) => '${line(i)} 2${i % 3},5'),
      );
      expect(t.notes.first, 'columns separated by spaces, decimal comma');
      expect(t.timeName, 'Date and Heure');
      expect(t.times.first, us(2026, 3));
      expect(t.columns['Temp']!.take(3), [20.5, 21.5, 22.5]);
      final bare = Table.read(
        [for (var i = 0; i < 30; i++) '${at(i)} 2${i % 3},5 4$i,25'].join('\n'),
      );
      expect(bare.columns.values.map((v) => v.first), [20.5, 40.25]);

      // One line without its value: nothing proves the spaces any more.
      final holed = file(
        'Date Heure Temp',
        (i) => i == 7 ? line(i) : '${line(i)} 2${i % 3},5',
      );
      expect(() => Table.read(holed), asks('--decimal ,'));
      final told = Table.read(holed, const Hints(decimal: ','));
      expect(told.times, hasLength(29));
      expect(told.notes.join(), contains('1 line cut or broken'));
      final torn = file(
        'Date Heure Temp',
        (i) => i % 5 == 0 ? line(i) : '${line(i)} 2${i % 3},5',
      );
      expect(
        () => Table.read(torn, const Hints(decimal: ',')),
        asks('6 lines out of 30 do not have 3 cells'),
      );

      // Commas go on separating where they did.
      final commas = Table.read(
        [for (var i = 0; i < 30; i++) '${at(i)},2$i'].join('\n'),
      );
      expect(commas.notes.first, 'columns separated by commas');
      expect(commas.columns.values.single.first, 20);
    });

    test('spaces cannot also group thousands', () {
      final t = file(
        'date time power',
        (i) => '${at(i)} ${i == 9 ? '1 200' : '950'}',
      );
      expect(() => Table.read(t), asks('is 1 200 one number or two columns'));
      final all = file('date time power', (i) => '${at(i)} 1 2${i}0');
      expect(() => Table.read(all), asks('one number or two columns'));
    });

    test('a line with a cell missing is left out, unless it ends the file', () {
      String line(int i) => '${at(i)},1.5,20,300';
      final t = Table.read(
        file('time,a,b,c', (i) => i == 5 ? '${at(i)},1.5,300' : line(i)),
      );
      expect(t.times, hasLength(29));
      expect(t.columns['b'], everyElement(20));
      expect(t.notes.join(), contains('1 line cut or broken'));
      final cut = Table.read(
        file('time,a,b,c', (i) => i == 29 ? '${at(i)},1.5,20' : line(i)),
      );
      expect(cut.times, hasLength(30));
      expect(cut.columns['c']!.last, isNaN);
      expect(cut.notes.join(), contains('the last line stops one cell early'));
    });

    test('titles that do not fit are left out, and said', () {
      final t = Table.read(
        file('time,v', (i) => '0,${1772352000000000 + i * 7692},-13$i'),
      );
      expect(t.notes.join(), contains('the 2 titles do not fit the 3 columns'));
      expect(t.times[1] - t.times[0], 7692);
      expect(t.columns.keys, ['column 1', 'column 3']);
    });

    test('two tables, one above the other', () {
      final t = Table.read(
        'Name,Date,Length\nA run,2026-03-01,00:30:00\n'
        '${file('Sample,Time,HR', (i) => '$i,00:00:${'$i'.padLeft(2, '0')},12$i')}',
      );
      expect(t.timeName, 'Time');
      expect(t.columns.keys, ['Sample', 'HR']);
    });

    test('titles on two lines, or in figures', () {
      final a = Table.read(file('time,"temp\n(room)"', (i) => '${at(i)},5'));
      expect(a.columns.keys, ['temp (room)']);
      final b = Table.read(file('time,2025,2026', (i) => '${at(i)},5,6'));
      expect(b.columns.keys, ['2025', '2026']);
    });

    test('a first line with no value is a line, not units', () {
      final t = Table.read(
        file('time,v', (i) => i == 0 ? 'NA,NA' : '${at(i)},5'),
      );
      expect(t.notes.join(), contains('1 line without a readable time'));
      final u = Table.read(file('v,w', (i) => i == 0 ? 'NA,NA' : '5.$i,6'));
      expect(u.columns['v'], hasLength(30));
    });

    test('remarks, a comma at the end, and a lonely quote', () {
      final a = Table.read(
        file('# made by hand\n# time,v', (i) => '${at(i)},5'),
      );
      expect(a.columns.keys, ['v']);
      final b = Table.read(file('time,v', (i) => '${at(i)},5,'));
      expect(b.columns.keys, ['v']);
      final c = Table.read(file('time,pipe 5" wide', (i) => '${at(i)},5'));
      expect(c.columns.keys, ['pipe 5" wide']);
      expect(c.times, hasLength(30));
    });

    test('a comma too many after the titles', () {
      final t = Table.read(file('time,v,', (i) => '${at(i)},5'));
      expect(t.columns.keys, ['v']);
      expect(t.timeName, 'time');
    });

    test('the header of a Campbell Scientific logger', () {
      final t = Table.read(
        file(
          '"TOA5","CR1000","CR1000","123","OS","CPU:a.CR1","1","T"\n'
          '"TIMESTAMP","RECORD","BattV_Avg","AirT"\n'
          '"TS","RN","Volts","Deg C"\n'
          '"","","Avg","Smp"',
          (i) => '"${at(i)}",$i,12.5,${20 + i % 3}',
        ),
      );
      expect(t.columns.keys, ['BattV_Avg', 'AirT']);
      expect(t.times, hasLength(30));
      expect(t.notes.join('; '), contains('"RECORD" counts the lines'));
    });

    test('several sensors in one column are never mixed', () {
      String line(int i) => '${at(i ~/ 3)},${'ABC'[i % 3]},${i % 3 * 10}';
      final mixed = file('time,sensor,value', line);
      expect(
        () => Table.read(mixed),
        throwsA(
          isA<TableException>().having(
            (e) => e.message,
            'message',
            contains('--only "sensor=A"'),
          ),
        ),
      );
      final one = Table.read(mixed, const Hints(only: ('sensor', 'B')));
      expect(one.columns['value'], List.filled(10, 10));
      // A state that changes now and then is not a sensor.
      final state = Table.read(
        file('time,state,v', (i) => '${at(i)},${i < 20 ? 'on' : 'off'},5'),
      );
      expect(state.columns.keys, ['v']);
    });

    test('an hour written with dots is an hour', () {
      String two(int n) => '$n'.padLeft(2, '0');
      final apart = Table.read(
        file(
          'Date;Time;CO',
          (i) => '${two(10 + i ~/ 24)}/03/2004;${two(i % 24)}.00.00;2,$i',
        ),
      );
      expect(apart.columns.keys, ['CO']);
      expect(
        apart.times[25],
        DateTime.utc(2004, 3, 11, 1).microsecondsSinceEpoch,
      );
      final together = Table.read(
        file('Date;CO', (i) => '23/03/2004 18.${two(i)};2,$i'),
      );
      expect(
        together.times[7],
        DateTime.utc(2004, 3, 23, 18, 7).microsecondsSinceEpoch,
      );
      // The same figures can be a day, a month and a year.
      final days = Table.read(
        file('Date;CO', (i) => '${two(i % 28 + 1)}.${two(3 + i ~/ 28)}.24;2'),
        const Hints(dates: DateOrder.day),
      );
      expect(days.times[1], DateTime.utc(2024, 3, 2).microsecondsSinceEpoch);
    });
  });

  group('several sensors in one file', () {
    String two(int n) => '$n'.padLeft(2, '0');
    String file(String title, String Function(int i) line) =>
        ['time,$title', for (var i = 0; i < 100; i++) line(i)].join('\n');
    String at(int i) => '2026-03-01 ${two(i ~/ 60)}:${two(i % 60)}:00';

    test('words that change are not names of sensors', () {
      const winds = ['N', 'NE', 'E', 'NE', 'SE'];
      final wind = Table.read(
        file('speed,wind_dir', (i) => '${at(i)},${i % 7}.5,${winds[i % 5]}'),
      );
      expect(wind.columns.keys, ['speed']);
      expect(wind.notes.join(), contains('left out, not numbers: "wind_dir"'));
      final door = Table.read(
        file(
          't,door',
          (i) => '${at(i)},2${i % 7}.5,${i.isOdd ? 'open' : 'shut'}',
        ),
      );
      expect(door.columns.keys, ['t']);
    });

    test('names and numbers are told by the times they share', () {
      for (final (title, names) in [
        ('what', ['a', 'b']),
        ('sensor_id', ['1', '2']),
      ]) {
        final text = file(
          '$title,v',
          (i) => '${at(i ~/ 2)},${names[i % 2]},${i % 7}.5',
        );
        expect(
          () => Table.read(text),
          throwsA(
            isA<TableException>().having(
              (e) => '$e',
              'text',
              contains('--only "$title=${names.first}"'),
            ),
          ),
        );
        final one = Table.read(text, Hints(only: (title, names.last)));
        expect(one.times, hasLength(50));
      }
    });

    test('sensors that speak in turn are told by the title', () {
      expect(
        () => Table.read(
          file('sensor,v', (i) => '${at(i)},${i.isOdd ? 'a' : 'b'},${i % 7}.5'),
        ),
        throwsA(isA<TableException>()),
      );
    });
  });
}
