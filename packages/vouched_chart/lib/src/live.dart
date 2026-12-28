import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:vouched/vouched.dart';

/// A [Gate] that remembers what it saw, for a chart that follows a sensor.
///
/// ```dart
/// final gate = LiveGate(gate: Gate(min: 20, max: 250));
/// gate.follow(sensor); // or gate.add(time, value), sample by sample
/// ```
///
/// Create it once, outside of `build`, and [dispose] of it with your page. It
/// keeps its memory while no chart is on the screen.
final class LiveGate extends ChangeNotifier {
  /// Follows one sensor. Without a [gate], one that sets itself.
  LiveGate({Gate? gate, this.keep = 20000, this.silentAfter})
    : gate = gate ?? Gate() {
    if (keep < 100) throw RangeError.range(keep, 100, null, 'keep');
  }

  /// What judges the samples. Feed it only through this object.
  final Gate gate;

  /// How many readings are kept. The oldest go first.
  ///
  /// A chart cannot look further back: with 100 samples per second, 20,000
  /// readings are a little over three minutes.
  final int keep;

  /// How long to wait for the next sample before the chart shows a gap that
  /// grows. Null waits for the sensor to come back.
  ///
  /// Take it longer than the usual pause between two deliveries.
  final Duration? silentAfter;

  final _readings = <Reading>[];
  final _pending = <Sample>[];
  final _sources = <StreamSubscription<Sample>>{};
  final _since = Stopwatch();
  Timer? _late;
  DateTime? _quiet;
  bool _forgot = false;

  /// Whether the oldest readings are already gone.
  bool get forgot => _forgot;

  /// The readings that have their verdict, oldest first.
  List<Reading> get readings => UnmodifiableListView(_readings);

  /// The last samples, which still wait for their verdict.
  List<Sample> get pending => UnmodifiableListView(_pending);

  /// How far the present silence goes, on the clock of the sensor. Null while
  /// it speaks.
  DateTime? get quietUntil => _quiet;

  /// Takes one sample.
  void add(DateTime time, double? value) {
    _pending.add((time, value));
    _quiet = null;
    _judged(gate.add(time, value));
    if (silentAfter case final wait?) {
      _since
        ..reset()
        ..start();
      _late?.cancel();
      _late = Timer(wait, _fallSilent);
    }
    notifyListeners();
  }

  /// Takes every sample of [samples], until it ends or until you cancel.
  ///
  /// An error does not stop it. It goes to [onError] or, without one, where the
  /// errors that nobody catches go, as with [Stream.listen].
  StreamSubscription<Sample> follow(
    Stream<Sample> samples, {
    void Function(Object error, StackTrace stack)? onError,
  }) {
    late final StreamSubscription<Sample> source;
    source = samples.listen(
      (s) => add(s.$1, s.$2),
      onError: onError,
      onDone: () {
        _sources.remove(source);
        close();
      },
    );
    _sources.add(source);
    return source;
  }

  /// Gives their verdict to the samples that wait, when no more will come.
  void close() {
    _late?.cancel();
    _judged(gate.close());
    notifyListeners();
  }

  void _judged(List<Reading> ready) {
    if (ready.isEmpty) return;
    _readings.addAll(ready);
    _pending.removeRange(0, ready.length);
    // By a quarter at a time, so that the list is not moved at each sample.
    if (_readings.length > keep + keep ~/ 4) {
      _readings.removeRange(0, _readings.length - keep);
      _forgot = true;
    }
  }

  void _fallSilent() {
    _judged(gate.close());
    _grow();
    _late = Timer.periodic(const Duration(milliseconds: 500), (_) => _grow());
  }

  void _grow() {
    for (final r in _readings.reversed) {
      if (r.reasons.contains(Reason.timeBackwards)) continue;
      _quiet = r.time.add(_since.elapsed);
      notifyListeners();
      return;
    }
  }

  @override
  void dispose() {
    _late?.cancel();
    for (final s in _sources) {
      unawaited(s.cancel());
    }
    super.dispose();
  }
}
