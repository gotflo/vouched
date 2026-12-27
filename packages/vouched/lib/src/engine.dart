import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'flags.dart';
import 'reading.dart';
import 'rules.dart';
import 'stats.dart';

/// Receives a judged sample: time in microseconds, raw value, flags, and the
/// unusual silence before it, 0 if none.
typedef Emit = void Function(int us, double raw, int mask, int silence);

/// The fewest values a median can be trusted with.
const _fewest = 4;

/// After this many samples in a row dated before the last one, the clock was
/// reset: the new time becomes the right one.
const _clockReset = 5;

final class _Pending {
  _Pending(this.us, this.raw, this.mask, this.silence, this.waits);

  final int us;
  final double raw;
  int mask;
  final int silence;

  /// True while its neighbours are awaited.
  final bool waits;
}

/// Judges samples one by one. A live gate and an audit both run this, so the
/// same samples and the same rules always give the same verdicts.
final class Engine {
  /// Judges against [rules] and hands each verdict to [emit], in order.
  Engine(this.rules, this._emit);

  /// Can be replaced between two samples.
  Rules rules;
  final Emit _emit;

  final _pending = ListQueue<_Pending>();
  Float64List _ring = Float64List(0);
  List<int> _times = const [];
  SmallWindow _window = SmallWindow(1);

  /// How many usable values were heard, how many of them have been judged, and
  /// which one opened the current stretch.
  int _held = 0, _judged = 0, _opening = 0;

  /// Whether a silence came before the current stretch.
  bool _silent = false;

  int? _last, _heard, _astray;
  int _strays = 0, _run = 0;
  double _previous = double.nan;

  /// When the last value was heard, in microseconds.
  int? get heard => _heard;

  /// How many samples wait for their neighbours.
  int get waiting => _pending.length;

  /// Takes one sample. A missing value is NaN.
  void add(int us, double v) {
    final r = rules;
    var mask = 0;
    if (_last case final last? when us < last) {
      _strays = _astray != null && us >= _astray! ? _strays + 1 : 1;
      _astray = us;
      if (_strays <= _clockReset) {
        mask |= Reason.timeBackwards.bit;
      } else {
        _endStretch();
        _held = _judged = _opening = 0;
        _heard = null;
      }
    } else if (us == _last && !r.sharedTimes) {
      mask |= Reason.timeRepeated.bit;
    }
    if (mask & Reason.timeBackwards.bit == 0) {
      _last = us;
      _astray = null;
      _strays = 0;
    }

    if (v.isNaN) {
      mask |= Reason.missing.bit;
    } else if (v.isInfinite) {
      mask |= Reason.notFinite.bit;
    } else if (r.placeholders.contains(v)) {
      mask |= Reason.placeholder.bit;
    } else if (r.doubtful.contains(v)) {
      mask |= Reason.maybePlaceholder.bit;
    }
    final spoke = mask & refusing == 0;
    if (spoke &&
        ((r.min != null && v < r.min!) || (r.max != null && v > r.max!))) {
      mask |= Reason.outOfRange.bit;
    }

    var silence = 0;
    if (mask & Reason.timeBackwards.bit == 0) {
      if ((_heard, r.gap) case (
        final heard?,
        final gap?,
      ) when apart(heard, us) > gap.inMicroseconds) {
        _endStretch();
        _silent = true;
        if (spoke) silence = apart(heard, us);
      }
      if (spoke) _heard = us;
    }

    final usable = mask == 0;
    if (usable) {
      _run = v == _previous ? _run + 1 : 1;
      _previous = v;
      if (r.stuckAfter case final after? when _run > after && v != r.restsAt) {
        mask |= Reason.stuck.bit;
      }
      if (!r.learned) mask |= Reason.learning.bit;
    }

    final spike = r.spike;
    if (!usable || spike == null) {
      _put(_Pending(us, v, mask, silence, false));
      return;
    }
    final size = spike.before + spike.after + 1;
    if (_ring.length != size) {
      _endStretch();
      _held = _judged = _opening = 0;
      _ring = Float64List(size);
      _times = List.filled(size, 0);
      _window = SmallWindow(size);
    }
    _put(_Pending(us, v, mask, silence, true));
    _ring[_held % size] = v;
    _times[_held % size] = us;
    _held++;
    if (_held - _opening > spike.after) _judge(spike);
  }

  /// Judges what still waits, without its missing neighbours.
  void close() {
    _endStretch();
    _silent = false;
  }

  void _put(_Pending p) {
    if (_pending.isEmpty && !p.waits) {
      _emit(p.us, p.raw, p.mask, p.silence);
    } else {
      _pending.add(p);
    }
  }

  /// Judges the oldest value that waits. It is always at the head of the line,
  /// because everything ready before it has already left.
  /// With [past], it is held against what came before the silence.
  void _judge(SpikeRule spike, {bool past = false}) {
    final i = _judged++;
    final size = _ring.length;
    var from = math.max(_opening, i - spike.before);
    final to = math.min(i + spike.after, _held - 1);
    var floor = spike.floor;
    if (rules.cadence?.inMicroseconds case final usual?
        when past && usual > 0) {
      // With room for how far the signal could have gone in that time, at its
      // usual pace.
      from = math.max(0, i - spike.before);
      final time = apart(_times[from % size], _times[i % size]);
      floor *= math.max(1, time / usual);
    }
    if (to - from + 1 >= _fewest) {
      // On a slope, the neighbours spread out and hide a jump. The slope is
      // read from the neighbours alone, so the value judged cannot bend it.
      var slope = 0.0;
      if (spike.slope && i - from >= 3 && to - i >= 3) {
        slope = middleOf(
          (_ring[(i + 1) % size] - _ring[(i - 1) % size]) / 2,
          (_ring[(i + 2) % size] - _ring[(i - 2) % size]) / 4,
          (_ring[(i + 3) % size] - _ring[(i - 3) % size]) / 6,
        );
      }
      _window.clear();
      for (var k = from; k <= to; k++) {
        _window.add(_ring[k % size] - slope * (k - i));
      }
      _window.compute();
      final own = madToSd * _window.deviation;
      final sd = own > floor ? own : floor;
      if ((_ring[i % size] - _window.middle).abs() > spike.limit * sd * slack) {
        _pending.first.mask |= Reason.spike.bit;
      }
    }
    do {
      final p = _pending.removeFirst();
      _emit(p.us, p.raw, p.mask, p.silence);
    } while (_pending.isNotEmpty && !_pending.first.waits);
  }

  void _endStretch() {
    if (rules.spike case final spike?) {
      // Too few values between two silences cannot judge one another.
      final past = _silent && _held - _opening < _fewest;
      while (_judged < _held) {
        _judge(spike, past: past);
      }
    }
    _opening = _held;
  }
}
