import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:vouched/src/cli/command.dart';
import 'package:vouched/src/cli/table.dart';
import 'package:vouched/vouched.dart';

// What the page asks of the package. The file is read by the same code as the
// `vouched` command, and the choices of the page are the options of that
// command: the page can then show the line that does the same.

@JS('vouchedDemo.read')
external set _readFunction(JSFunction f);

@JS('vouchedDemo.check')
external set _checkFunction(JSFunction f);

@JS('vouchedDemo.flags')
external set _flagsFunction(JSFunction f);

Table? _table;

/// How a sample is drawn, then what is added when a gap comes just before.
const _good = 0, _learning = 1, _stuck = 2, _hidden = 3, _cut = 8;

/// What a sensor sends when it has nothing to say.
const _nothing = {'placeholder', 'missing', 'outOfRange'};

Options _options(JSArray<JSString> args) =>
    Options.parse([for (final a in args.toDart) a.toDart]);

/// What a person has to settle, as text for the page.
String _said(Object? Function() ask) {
  try {
    return jsonEncode(ask());
  } on TableException catch (e) {
    return jsonEncode({'error': e.message});
  }
}

String _read(String text, JSArray<JSString> args) => _said(() {
  final o = _options(args);
  final table = _table = Table.read(
    text,
    Hints(
      time: o.time,
      dates: o.dates,
      decimal: o.decimal,
      unit: o.unit,
      minutes: o.minutes,
      only: o.only,
    ),
  );
  return {
    'columns': [...table.columns.keys],
    'notes': table.notes,
    'time': table.timeName,
    'utc': table.zoned,
    'lines': table.times.length,
  };
});

extension type _Checked._(JSObject _) implements JSObject {
  external factory _Checked({
    String json,
    JSFloat64Array? times,
    JSFloat64Array? values,
    JSUint8Array? kinds,
  });
}

_Checked _check(String column, JSArray<JSString> args) {
  final table = _table!;
  Float64List? times, values;
  Uint8List? kinds;
  final json = _said(() {
    final o = _options(args);
    final audit = Audit.columns(
      table.times,
      table.columns[column]!,
      min: o.min,
      max: o.max,
      placeholders: o.placeholders,
      leaveOut: o.leaveOut,
      source: column,
    );
    times = Float64List(audit.length);
    values = Float64List(audit.length);
    kinds = Uint8List(audit.length);
    final faults = _faults(audit, times!, values!, kinds!);
    final rules = audit.rules;
    return {
      'count': audit.length,
      'good': audit.count(Quality.good),
      'judged': audit.count(Quality.unchecked) < audit.length,
      'faults': faults,
      'summary': audit.summary().toJson(),
      'impact': audit.impact().toJson(),
      'sight': audit.sight.toJson(),
      'questions': [
        for (final q in rules.questions) {'about': q.about, 'text': q.text},
      ],
      'cadence': _maybeMs(rules.cadence),
      'gap': _maybeMs(rules.gap),
      'stuckAfter': rules.stuckAfter,
      'report': audit.report(zone: table.zoned),
    };
  });
  return _Checked(
    json: json,
    times: times?.toJS,
    values: values?.toJS,
    kinds: kinds?.toJS,
  );
}

double _ms(DateTime time) => time.microsecondsSinceEpoch / 1000;

double? _maybeMs(Duration? d) => d == null ? null : d.inMicroseconds / 1000;

/// Puts the readings in columns, and gathers those in a row with the same
/// problem, as the Flutter chart does.
List<Map<String, Object?>> _faults(
  Audit audit,
  Float64List times,
  Float64List values,
  Uint8List kinds,
) {
  final faults = <Map<String, Object?>>[];
  Map<String, Object?>? open;
  var last = double.negativeInfinity;
  for (var i = 0; i < audit.length; i++) {
    final r = audit[i];
    final t = _ms(r.time), raw = r.raw;
    var cut = 0;
    if (r.silence case final s?) {
      open = null;
      final from = t - s.inMicroseconds / 1000;
      // Codes or empty values that came all along a gap already name it.
      final named =
          faults.isNotEmpty &&
          _nothing.contains(faults.last['why']) &&
          (faults.last['from']! as double) >= from &&
          (faults.last['to']! as double) - (faults.last['from']! as double) >
              (t - from) / 2;
      if (!named) {
        faults.add({
          'why': 'gap',
          'from': from,
          'to': t,
          'count': 0,
          'out': true,
        });
      }
      cut = _cut;
    }
    final why = r.reasons
        .where((x) => x != Reason.learning)
        .map((x) => x.name)
        .firstOrNull;
    // A repeated time is suspect, and yet counts for no time in the mean.
    final out = r.value == null || r.reasons.contains(Reason.timeRepeated);
    if (why == null) {
      open = null;
    } else if (open != null && open['why'] == why && open['out'] == out) {
      open['to'] = t;
      open['count'] = (open['count']! as int) + 1;
    } else {
      open = {
        'why': why,
        'from': t,
        'to': t,
        // A time that goes back is shown where it came.
        if (why == Reason.timeBackwards.name && last.isFinite) 'at': last,
        'count': 1,
        'value': raw != null && raw.isFinite ? raw : null,
        'out': out,
      };
      faults.add(open);
    }
    times[i] = t;
    values[i] = raw ?? double.nan;
    final kind = why == null && raw != null
        ? (r.quality == Quality.unchecked ? _learning : _good)
        : why == Reason.stuck.name && raw != null
        ? _stuck
        : _hidden;
    // A time that goes back is not on the way of the line.
    kinds[i] = (t < last ? _hidden : kind) | cut;
    if (t > last) last = t;
  }
  return faults;
}

/// Every value with its verdict, as the command writes it.
String _flags(String text, JSArray<JSString> args) {
  final report = Report.of(text, _options(args));
  return '${report.flags.join('\n')}\n';
}

void main() {
  _readFunction = _read.toJS;
  _checkFunction = _check.toJS;
  _flagsFunction = _flags.toJS;
}
