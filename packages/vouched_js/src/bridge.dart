import 'dart:convert';
import 'dart:js_interop';

import 'package:vouched/vouched.dart';

// What JavaScript sees of the Dart package. Times cross as milliseconds since
// 1970 and a missing value as NaN. Results cross as JSON text, so that nothing
// of Dart is left on the other side.

@JS('__vouched.audit')
external set _auditFunction(JSFunction f);

@JS('__vouched.gate')
external set _gateFunction(JSFunction f);

@JS('__vouched.adjust')
external set _adjustFunction(JSFunction f);

int _us(double ms) => (ms * 1000).round();

double _ms(DateTime time) => time.microsecondsSinceEpoch / 1000;

DateTime _at(double ms) =>
    DateTime.fromMicrosecondsSinceEpoch(_us(ms), isUtc: true);

DateTime? _maybeAt(double? ms) => ms == null ? null : _at(ms);

Duration _span(double ms) => Duration(microseconds: _us(ms));

Duration? _maybeSpan(double? ms) => ms == null ? null : _span(ms);

Set<double>? _set(JSArray<JSNumber>? numbers) =>
    numbers?.toDart.map((n) => n.toDartDouble).toSet();

LeaveOut? _leaveOut(String? name) =>
    name == null ? null : LeaveOut.values.byName(name);

/// Beyond this, the size is most likely in the wrong unit, and the answer would
/// not fit in memory.
const _mostWindows = 1000000;

Rules _rules(String json) {
  try {
    return Rules.fromJson(jsonDecode(json) as Map<String, Object?>);
  } on FormatException catch (e) {
    // Said with the name of the option, as for the others.
    throw FormatException('rules: ${e.message}');
  }
}

extension type _Options._(JSObject _) implements JSObject {
  external double? get min;
  external double? get max;
  external JSArray<JSNumber>? get placeholders;
  external String? get source;
  external String? get rules;
  external String? get leaveOut;
  external int? get warmUp;
  external JSFunction? get onLearned;
}

extension type _Changes._(JSObject _) implements JSObject {
  external double? get cadence;
  external double? get gap;
  external double? get min;
  external double? get max;
  external JSArray<JSNumber>? get placeholders;
  external JSArray<JSNumber>? get doubtful;
  external int? get stuckAfter;
  external String? get leaveOut;
}

extension type _Reading._(JSObject _) implements JSObject {
  external factory _Reading({
    double time,
    double? value,
    double? raw,
    String quality,
    JSArray<JSString> reasons,
    int qartod,
    double? silence,
  });
}

_Reading _reading(Reading r) => _Reading(
  time: _ms(r.time),
  value: r.value,
  raw: r.raw,
  quality: r.quality.name,
  reasons: [for (final x in r.reasons) x.name.toJS].toJS,
  qartod: r.qartod,
  silence: switch (r.silence) {
    final d? => d.inMicroseconds / 1000,
    _ => null,
  },
);

JSArray<_Reading> _readings(List<Reading> some) =>
    [for (final r in some) _reading(r)].toJS;

Map<String, Object?> _impact(Impact i) => {...i.toJson(), 'changes': i.changes};

@JSExport()
class _AuditHandle {
  _AuditHandle(this._audit);

  final Audit _audit;

  int length() => _audit.length;
  _Reading at(int i) => _reading(_audit[i]);
  JSUint8Array qartod() => _audit.qartod.toJS;
  String report() => _audit.report();
  String json() => jsonEncode(_audit.toJson());
  String rules() => jsonEncode(_audit.rules.toJson());
  String sight() => jsonEncode(_audit.sight.toJson());

  String counts() =>
      jsonEncode({for (final e in _audit.counts.entries) e.key.name: e.value});

  String episodes() =>
      jsonEncode([for (final e in _audit.episodes) e.toJson()]);

  String excursions() =>
      jsonEncode([for (final e in _audit.excursions) e.toJson()]);

  String summary(double? from, double? to, double minCoverage) => jsonEncode(
    _audit
        .summary(
          from: _maybeAt(from),
          to: _maybeAt(to),
          minCoverage: minCoverage,
        )
        .toJson(),
  );

  /// One text per window: a single text for all of them takes ten times the
  /// memory.
  JSArray<JSString> windows(double size, double minCoverage) {
    final all = _audit.windows(_span(size), minCoverage: minCoverage);
    // Seconds given for milliseconds ask for a thousand times too many: they
    // are counted first, only when the dates leave room for that many.
    final n = _audit.length;
    final whole = n == 0 ? 0.0 : _ms(_audit[n - 1].time) - _ms(_audit[0].time);
    if (size > 0 &&
        whole.abs() / size > _mostWindows &&
        all.take(_mostWindows + 1).length > _mostWindows) {
      throw ArgumentError(
        'size: more than $_mostWindows windows. The size is in milliseconds.',
      );
    }
    return [for (final s in all) jsonEncode(s.toJson()).toJS].toJS;
  }

  String impact(double? from, double? to) => jsonEncode(
    _impact(_audit.impact(from: _maybeAt(from), to: _maybeAt(to))),
  );

  String toReview(double? window, double least) => jsonEncode([
    for (final r in _audit.toReview(window: _maybeSpan(window), least: least))
      {...r.toJson(), 'impact': _impact(r.impact)},
  ]);
}

@JSExport()
class _GateHandle {
  _GateHandle(this._gate);

  final Gate _gate;

  JSArray<_Reading> add(double ms, double value) =>
      _readings(_gate.add(_at(ms), value.isNaN ? null : value));
  JSArray<_Reading> tick(double ms) => _readings(_gate.tick(_at(ms)));
  JSArray<_Reading> close() => _readings(_gate.close());
  bool isSilent(double ms) => _gate.isSilent(_at(ms));
  String rules() => jsonEncode(_gate.rules.toJson());
}

JSObject _audit(JSFloat64Array times, JSFloat64Array values, _Options o) {
  final rules = o.rules;
  final audit = Audit.columns(
    [for (final ms in times.toDart) _us(ms)],
    values.toDart,
    min: o.min,
    max: o.max,
    placeholders: _set(o.placeholders) ?? const {},
    leaveOut: _leaveOut(o.leaveOut),
    rules: rules == null ? null : _rules(rules),
    source: o.source,
  );
  return createJSInteropWrapper(_AuditHandle(audit));
}

JSObject _gate(_Options o) {
  if (o.rules case final rules?) {
    final gate = Gate.withRules(
      _rules(rules).copyWith(leaveOut: _leaveOut(o.leaveOut)),
      source: o.source,
    );
    return createJSInteropWrapper(_GateHandle(gate));
  }
  final onLearned = o.onLearned;
  final gate = Gate(
    source: o.source,
    min: o.min,
    max: o.max,
    placeholders: _set(o.placeholders) ?? const {},
    leaveOut: _leaveOut(o.leaveOut) ?? LeaveOut.sure,
    warmUp: o.warmUp ?? 60,
    onLearned: onLearned == null
        ? null
        : (rules) =>
              onLearned.callAsFunction(null, jsonEncode(rules.toJson()).toJS),
  );
  return createJSInteropWrapper(_GateHandle(gate));
}

String _adjust(String rules, _Changes c) => jsonEncode(
  _rules(rules)
      .copyWith(
        cadence: _maybeSpan(c.cadence),
        gap: _maybeSpan(c.gap),
        min: c.min,
        max: c.max,
        placeholders: _set(c.placeholders),
        doubtful: _set(c.doubtful),
        stuckAfter: c.stuckAfter,
        leaveOut: _leaveOut(c.leaveOut),
      )
      .toJson(),
);

void main() {
  _auditFunction = _audit.toJS;
  _gateFunction = _gate.toJS;
  _adjustFunction = _adjust.toJS;
}
