import 'dart:async';
import 'dart:typed_data';

import 'engine.dart';
import 'flags.dart';
import 'learn.dart';
import 'reading.dart';
import 'rules.dart';
import 'stats.dart';

/// Checks a live stream, and learns its settings on the way.
///
/// The first samples are unchecked. Then the gate knows the usual rhythm,
/// noise and resolution of the signal, and starts to judge. It learns again
/// every thousand samples or so, and after about sixty when they come much
/// slower than before, or three times faster. It learns from the last four
/// thousand samples: a smaller change of rhythm is known after about three
/// thousand, and a new noise after four to five thousand.
///
/// Each verdict waits for the next three samples, because a spike only shows
/// once the signal has come back. Call [close] to get the last ones, or [tick]
/// when the sensor may have stopped.
///
/// One gate follows one sensor: do not share it between two streams.
final class Gate extends StreamTransformerBase<Sample, Reading> {
  /// A gate that sets itself. [min] and [max] are the limits of what is
  /// physically possible: only you know them. [leaveOut] says which marked
  /// values lose their value: those that are surely wrong, unless you say
  /// otherwise.
  Gate({
    this.source,
    double? min,
    double? max,
    Set<double> placeholders = const {},
    LeaveOut leaveOut = LeaveOut.sure,
    this.warmUp = 60,
    this.flushAfter,
    this.onLearned,
  }) : _min = min,
       _max = max,
       _codes = placeholders,
       _fixed = false,
       _rules = Rules(
         min: min,
         max: max,
         placeholders: placeholders,
         leaveOut: leaveOut,
         learned: false,
       ) {
    checkRange(min, max);
    if (warmUp < fewestToLearn) {
      throw RangeError.range(warmUp, fewestToLearn, null, 'warmUp');
    }
  }

  /// A gate with rules that never change, written by hand or taken from an
  /// audit.
  Gate.withRules(Rules rules, {this.source, this.flushAfter})
    : _rules = rules,
      _min = rules.min,
      _max = rules.max,
      _codes = rules.placeholders,
      warmUp = 0,
      onLearned = null,
      _fixed = true;

  /// The name of the sensor, carried by every reading.
  final String? source;

  /// How many samples are seen before the first judgement.
  final int warmUp;

  /// On a stream, how long to wait for the next sample before handing over the
  /// readings that still wait. Null waits until the stream ends.
  ///
  /// Take it longer than the usual pause between two deliveries: a verdict
  /// given before the next samples cannot see a spike.
  final Duration? flushAfter;

  /// Called each time the rules are learned again.
  final void Function(Rules rules)? onLearned;

  final double? _min, _max;
  final Set<double> _codes;
  final bool _fixed;

  /// What the gate remembers to learn from.
  static const _memory = 4096;

  /// How many samples pass at most before it learns again.
  static const _pace = 1024;

  Rules _rules;
  late final _engine = Engine(_rules, _keep);
  final _out = <Reading>[];
  final _us = <int>[];
  final _values = <double>[];
  int _count = 0, _slow = 0, _fast = 0;
  late int _next = warmUp;
  StreamController<Reading>? _stream;

  /// The rules in use, each with its reason.
  Rules get rules => _rules;

  /// Takes one sample and returns the readings that are ready, often one, with
  /// the delay explained above.
  List<Reading> add(DateTime time, double? value) {
    final us = time.microsecondsSinceEpoch;
    final v = value ?? double.nan;
    _engine.add(us, v);
    if (!_fixed) _remember(us, v);
    return _take();
  }

  /// Hands over the readings that still wait, when the sensor has been silent
  /// for too long at the time [now].
  ///
  /// [now] belongs to the clock that dates the samples. If the sensor has its
  /// own clock, or sends its samples in packets, the clock of this device does
  /// not fit: use [close], or [flushAfter] on a stream.
  ///
  /// On a stream, these readings go to the stream, and the list is empty.
  List<Reading> tick(DateTime now) => isSilent(now) ? close() : const [];

  /// Whether the sensor should have spoken by now. See [tick] for [now].
  bool isSilent(DateTime now) => switch ((_engine.heard, _rules.gap)) {
    (final heard?, final gap?) =>
      apart(heard, now.microsecondsSinceEpoch) > gap.inMicroseconds,
    _ => false,
  };

  /// Hands over the readings that still wait. The gate can be used again.
  ///
  /// On a stream, they go to the stream, and the list is empty.
  List<Reading> close() {
    _engine.close();
    final ready = _take();
    final stream = _stream;
    if (stream == null) return ready;
    ready.forEach(stream.add);
    return const [];
  }

  @override
  Stream<Reading> bind(Stream<Sample> stream) {
    if (_stream != null) {
      throw StateError(
        'This gate already follows a stream. Use one per sensor.',
      );
    }
    StreamSubscription<Sample>? source;
    Timer? late;
    void leave() {
      late?.cancel();
      _stream = null;
    }

    final out = StreamController<Reading>(
      sync: true,
      onPause: () => source?.pause(),
      onResume: () => source?.resume(),
      onCancel: () {
        leave();
        return source?.cancel();
      },
    );
    _stream = out;
    out.onListen = () {
      source = stream.listen(
        (sample) {
          late?.cancel();
          if (flushAfter case final wait?) late = Timer(wait, close);
          add(sample.$1, sample.$2).forEach(out.add);
        },
        onError: out.addError,
        onDone: () {
          close();
          leave();
          out.close();
        },
      );
    };
    return out.stream;
  }

  void _remember(int us, double v) {
    final step = _us.isEmpty ? 0 : apart(_us.last, us);
    _us.add(us);
    _values.add(v);
    if (_us.length >= 2 * _memory) _forget(_memory);
    if (_rules case Rules(
      learned: true,
      :final cadence?,
      :final gap?,
    ) when step > 0) {
      _slow = step > gap.inMicroseconds ? _slow + 1 : 0;
      _fast = !_rules.sharedTimes && 3 * step < cadence.inMicroseconds
          ? _fast + 1
          : 0;
    }
    // The rhythm has changed for good: what came before no longer helps.
    final changed = _slow >= warmUp || _fast >= warmUp;
    if (changed) {
      _forget(warmUp);
      _slow = _fast = 0;
      _count = warmUp;
    } else if (++_count < _next) {
      return;
    }
    final from = _us.length > _memory ? _us.length - _memory : 0;
    final rules = learn(
      _us.sublist(from),
      Float64List.fromList(_values.sublist(from)),
      min: _min,
      max: _max,
      placeholders: _codes,
      leaveOut: _rules.leaveOut,
    );
    // Soon at first, while each new sample teaches a lot, then less often.
    _next = _count + (_count < _pace ? _count : _pace);
    if (!rules.learned) return;
    // What waits was heard under the previous rules.
    if (_rules.learned && rules.spike == null) _engine.close();
    // A calm night, then a busy day: what lasted before may last again.
    final next = _rules.learned && !changed
        ? withLongerStay(rules, _rules)
        : rules;
    _engine.rules = _rules = next;
    onLearned?.call(next);
  }

  void _forget(int kept) {
    if (_us.length <= kept) return;
    _us.removeRange(0, _us.length - kept);
    _values.removeRange(0, _values.length - kept);
  }

  void _keep(int us, double raw, int mask, int silence) =>
      _out.add(readingOf(us, raw, mask, silence, source));

  List<Reading> _take() {
    if (_out.isEmpty) return const [];
    final ready = List.of(_out);
    _out.clear();
    return ready;
  }
}

/// Puts a verdict of the engine in words.
Reading readingOf(int us, double raw, int mask, int silence, String? source) {
  final quality = worstOf(mask);
  return Reading(
    time: DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true),
    value: quality == Quality.refused ? null : raw,
    raw: raw.isNaN ? null : raw,
    quality: quality,
    reasons: reasonsOf(mask),
    source: source,
    silence: silence == 0 ? null : Duration(microseconds: silence),
  );
}
