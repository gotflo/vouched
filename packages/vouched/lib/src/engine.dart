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

/// How far back a good neighbour is looked for, past the spikes.
const _farBack = 8;

/// How many earlier windows tell the usual spread around a run.
const _memory = 15;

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
/// same samples and the same rules give the same verdicts. An audit then goes
/// back over the stuck values, to mark them from the first one.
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

  /// The last values that were not spikes, the latest first, and their ranks.
  final _kept = Float64List(3);
  final _keptAt = List.filled(3, -1);

  /// The rank of the last spike.
  int _lastSpike = -_farBack;

  /// The spread of the last windows, by rank.
  final _spreads = Float64List(_memory + 4);
  late final _around = SmallWindow(3 + math.max(3, rules.spike?.after ?? 0));
  final _usual = SmallWindow(_memory);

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
        _forget();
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
      if (r.leaveOut != LeaveOut.nothing) mask |= leftOut;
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
        if (_leaves(false)) mask |= leftOut;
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
      _forget();
      _ring = Float64List(size);
      _times = List.filled(size, 0);
      // A run is judged against 3 values before it, whatever the rule says.
      _window = SmallWindow(math.max(3, spike.before) + spike.after + 1);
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

  void _forget() {
    _held = _judged = _opening = 0;
    _lastSpike = -_farBack;
    _keptAt.fillRange(0, 3, -1);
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
    var spread = double.nan;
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
      spread = madToSd * _window.deviation;
      final sd = spread > floor ? spread : floor;
      if ((_ring[i % size] - _window.middle).abs() > spike.limit * sd * slack) {
        _pending.first.mask |= Reason.spike.bit;
      }
    }
    if (!past && spike.longest > 1) _lookForRun(spike, i, to);
    _spreads[i % _spreads.length] = spread;
    if (_pending.first.mask & Reason.spike.bit != 0) {
      if (_leaves(spike.sure && _standsFar(spike, i, to, floor))) {
        _pending.first.mask |= leftOut;
      }
      _lastSpike = i;
    } else {
      for (var k = 2; k > 0; k--) {
        _kept[k] = _kept[k - 1];
        _keptAt[k] = _keptAt[k - 1];
      }
      _kept[0] = _ring[i % size];
      _keptAt[0] = i;
    }
    do {
      final p = _pending.removeFirst();
      _emit(p.us, p.raw, p.mask, p.silence);
    } while (_pending.isNotEmpty && !_pending.first.waits);
  }

  /// Whether a marked value is left out of the results, once it is known to be
  /// [sure] or not.
  bool _leaves(bool sure) => switch (rules.leaveOut) {
    LeaveOut.nothing => false,
    LeaveOut.sure => sure,
    LeaveOut.marked => true,
  };

  /// Whether the spike [i] stands far beyond the limit, away from the values that
  /// come before it and from those that follow. As a level changes, a value may
  /// be far from one side only: it is not sure. The values before a silence
  /// count too, so that the first ones after it can be judged. The last one
  /// before a silence has nothing after it, and is not sure.
  bool _standsFar(SpikeRule spike, int i, int to, double floor) {
    final size = _ring.length;
    final oldest = math.max(0, i - _farBack);
    final v = _ring[i % size];
    double middle(int from, int to, double Function(int) at) {
      _around.clear();
      for (var k = from; k < to; k++) {
        _around.add(at(k));
      }
      _around.compute();
      return _around.middle;
    }

    var before = 0;
    while (before < 3 && _keptAt[before] >= oldest) {
      before++;
    }
    final next = [
      for (var k = i + 1; k <= to; k++)
        if (_waiting(k - i).mask & Reason.spike.bit == 0) _ring[k % size],
    ];
    if (before < 2 || next.isEmpty) return false;
    final left = middle(0, before, (k) => _kept[k]);
    final right = middle(0, next.length, (k) => next[k]);
    middle(
      0,
      before + next.length,
      (k) => k < before ? _kept[k] : next[k - before],
    );
    final away = math.max(v - math.max(left, right), math.min(left, right) - v);
    // A sensor that fails comes back at once. What comes back little by little,
    // as a river after the rain, did happen.
    final level = v > left ? math.max(left, right) : math.min(left, right);
    for (var k = math.max(_opening, i - 3); k <= to; k++) {
      final part = (_ring[k % size] - level) / (v - level);
      if (part > halfway && part < 1 - halfway) return false;
    }
    final center = _around.middle;
    var farthest = 0.0;
    for (var k = 0; k < before; k++) {
      farthest = math.max(farthest, (_kept[k] - center).abs());
    }
    for (final near in next) {
      farthest = math.max(farthest, (near - center).abs());
    }
    if (away <= sureReach * farthest) return false;
    // Six neighbours can be close to one another by chance.
    final sd = math.max(
      math.max(floor, _usualSpread(i)),
      madToSd * _around.deviation,
    );
    return away > sureSpike * spike.limit * sd * slack;
  }

  /// Faults in a row hide one another: among seven values, two or three wrong
  /// ones spread the window so much that none stands out. The value [i] is
  /// looked at again without the spikes already found, then with the one or two
  /// that follow it, as a run that leaves the signal and comes back.
  void _lookForRun(SpikeRule spike, int i, int to) {
    final size = _ring.length;
    final oldest = math.max(_opening, i - _farBack);
    var before = 0;
    while (before < 3 && _keptAt[before] >= oldest) {
      before++;
    }
    bool isSpike(int k) =>
        k > i && _waiting(k - i).mask & Reason.spike.bit != 0;

    final v = _ring[i % size];
    final here = _pending.first;
    if (here.mask & Reason.spike.bit == 0 && i - _lastSpike <= 3) {
      _window.clear();
      for (var k = 0; k < before; k++) {
        _window.add(_kept[k]);
      }
      for (var k = i; k <= to; k++) {
        if (!isSpike(k)) _window.add(_ring[k % size]);
      }
      if (_window.length >= _fewest) {
        _window.compute();
        final sd = math.max(spike.floor, madToSd * _window.deviation);
        if ((v - _window.middle).abs() > spike.limit * sd * slack) {
          here.mask |= Reason.spike.bit;
        }
      }
    }

    final limit = runTimes * spike.limit * slack;
    if (before < 2) return;
    _around.clear();
    for (var k = 0; k < before; k++) {
      _around.add(_kept[k]);
    }
    _around.compute();
    final left = _around.middle;
    if ((v - left).abs() <= limit * spike.floor) return;
    var usual = -1.0;
    for (var last = i + 1; last < i + spike.longest && last < to; last++) {
      _around.clear();
      for (var k = last + 1; k <= to; k++) {
        _around.add(_ring[k % size]);
      }
      _around.compute();
      final low = math.min(left, _around.middle);
      final high = math.max(left, _around.middle);
      var above = double.infinity, below = double.infinity;
      for (var k = i; k <= last; k++) {
        above = math.min(above, _ring[k % size] - high);
        below = math.min(below, low - _ring[k % size]);
      }
      final away = math.max(above, below);
      if (away <= limit * spike.floor) continue;
      if (usual < 0) usual = _usualSpread(i);
      for (var k = 0; k < before; k++) {
        _around.add(_kept[k]);
      }
      _around.compute();
      final sd = math.max(
        math.max(spike.floor, usual),
        madToSd * _around.deviation,
      );
      if (away <= limit * sd) continue;
      for (var k = i; k <= last; k++) {
        _waiting(k - i).mask |= Reason.spike.bit;
      }
    }
  }

  /// The usual spread of the windows that end before the value [i].
  double _usualSpread(int i) {
    _usual.clear();
    for (var k = math.max(_opening, i - 3 - _memory); k <= i - 4; k++) {
      final spread = _spreads[k % _spreads.length];
      if (!spread.isNaN) _usual.add(spread);
    }
    if (_usual.length < 3) return 0;
    _usual.compute();
    return _usual.middle;
  }

  /// The value that waits [rank] places after the oldest one.
  _Pending _waiting(int rank) {
    var left = rank;
    for (final p in _pending) {
      if (p.waits && left-- == 0) return p;
    }
    throw StateError('Only $rank values wait.');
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
