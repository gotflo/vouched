import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/widgets.dart';
import 'package:vouched/vouched.dart';

import 'fault.dart';
import 'lettering.dart';
import 'labels.dart';
import 'look.dart';
import 'marks.dart';
import 'numbers.dart';
import 'series.dart';
import 'style.dart';

/// How the faults are named.
enum Naming {
  /// Not at all.
  none,

  /// On the curve, beside each one.
  beside,

  /// A number on the curve, and a list below.
  numbered,

  /// Too many for that: a list by kind, with how many.
  counted,
}

/// Where a fault stands on the screen.
@immutable
final class Place {
  /// Places [fault].
  const Place(this.fault, this.left, this.right, this.y, [this.beyond = 0]);

  /// The fault.
  final Fault fault;

  /// From where to where.
  final double left, right;

  /// The height of its mark, or null for a band.
  final double? y;

  /// Whether its value is past the scale: 1 above, -1 below, 0 inside.
  final int beyond;

  /// Whether it is drawn as a band.
  bool get isBand => y == null;
}

/// Words and where they go.
typedef Written = ({TextPainter words, TextPainter? halo, Offset at});

/// Everything that is drawn, worked out once and then painted.
final class Plan {
  Plan._(this.series, this.look, this.labels, this.unit, this.size, this.plot);

  /// Works out the chart of [series] in [size].
  factory Plan.of(
    Series series, {
    required Look look,
    required VouchedLabels labels,
    required String unit,
    required Set<VouchedPart> hide,
    required Size size,
    required TextScaler scaler,
    required Lettering ink,
    required bool utc,
    (double, double)? scale,
    bool steady = false,
  }) {
    ink
      ..begin()
      ..direction = labels.direction;
    final small = _flat(look.small, scaler);
    final strong = _flat(look.strong, scaler);
    final axes = !hide.contains(VouchedPart.axes);
    final w = size.width, h = size.height;
    final line = ink.of('0', small).height;
    final foot =
        (axes ? line + 9 : 6.0) + (hide.contains(VouchedPart.ribbon) ? 0 : 20);

    // The scale follows the good values. A fault too far away stands on the
    // edge.
    final (low, high) = scale ?? limitsOf(series);
    final guess = roundMarks(low, high, 6);
    final left = axes
        ? 14 +
              guess.at.fold<double>(
                0,
                (m, v) => math.max(
                  m,
                  ink.of(labels.number(v, guess.decimals), small).width,
                ),
              )
        : 4.0;
    final head = ink.of('0', strong).height + line + 12;

    Plan attempt(Naming naming, {bool overhead = false}) {
      // Live, the curve must not jump when the names come and go.
      final top = overhead || (steady && naming != Naming.none) ? head : 14.0;
      final p =
          Plan._(
              series,
              look,
              labels,
              unit,
              size,
              Rect.fromLTRB(
                left,
                top,
                math.max(left + 1, w - 6),
                math.max(top + 1, h - foot),
              ),
            )
            ..naming = naming
            .._low = low
            .._high = high;
      p.places = [for (final f in series.faults) ?p._place(f)];
      return p;
    }

    var plan = attempt(
      hide.contains(VouchedPart.labels) ? Naming.none : Naming.beside,
    );
    if (plan.naming == Naming.beside && plan.places.isEmpty) {
      plan = attempt(Naming.none);
    } else if (plan.naming == Naming.beside) {
      // The names of the bands stand above the curve.
      if (plan.places.any((p) => p.isBand)) {
        plan = attempt(Naming.beside, overhead: true);
      }
      if (!plan._nameBeside(ink, strong, small)) {
        plan = attempt(Naming.numbered);
        if (!plan._number(ink, strong)) plan = attempt(Naming.counted);
      }
    }
    final plot = plan.plot;

    final marks = roundMarks(
      low,
      high,
      math.max(3, plot.height ~/ 46),
      fits: (n) => plot.height / n > line * 1.5,
    );
    for (final v in marks.at) {
      final y = plan.yOf(v);
      if (!hide.contains(VouchedPart.grid)) plan.grid.add(y);
      if (axes) {
        final words = ink.of(labels.number(v, marks.decimals), small);
        plan.written.add((
          words: words,
          halo: null,
          at: Offset(left - 8 - words.width, y - words.height / 2),
        ));
      }
    }
    if (axes) plan._writeTimes(ink, small, utc, h - foot + 7);
    if (!hide.contains(VouchedPart.ribbon)) plan.ribbon = h - 5;
    ink.tidy();
    return plan;
  }

  /// Text on the drawing: at the size the phone asks for, and not too tall.
  static TextStyle _flat(TextStyle s, TextScaler scaler) =>
      s.copyWith(fontSize: scaler.scale(s.fontSize!), height: 1.25);

  /// The limits of the scale of [s].
  static (double, double) limitsOf(Series s) {
    var spread = s.high - s.low;
    if (!(spread > 0)) spread = s.high == 0 ? 1 : s.high.abs() * 0.1;
    final high = math.max(
      s.high + spread * 0.12,
      math.min(s.high + spread * 0.55, s.top),
    );
    final low = s.low - spread * (s.floor < s.low ? 0.28 : 0.12);
    return high.isFinite && low.isFinite
        ? (low, high)
        : (-double.maxFinite / 4, double.maxFinite / 4);
  }

  /// What is drawn.
  final Series series;

  /// The colors and the shapes.
  final Look look;

  /// The words.
  final VouchedLabels labels;

  /// The unit of the signal.
  final String unit;

  /// The room for all of it.
  final Size size;

  /// The room for the curve.
  final Rect plot;

  late final double _low, _high;

  /// How the faults are named.
  late final Naming naming;

  /// The faults in view, in order of time.
  late final List<Place> places;

  /// Half the width of a mark. Smaller in a crowd.
  double get reach =>
      naming == Naming.counted ? math.min(look.reach, 3.2) : look.reach;

  /// The heights of the horizontal lines.
  final grid = <double>[];

  /// Every word on the drawing.
  final written = <Written>[];

  /// The height of the ribbon, if there is one.
  double? ribbon;

  /// Where an instant falls.
  double xOf(num us) => series.end == series.start
      ? plot.center.dx
      : plot.left +
            plot.width * (us - series.start) / (series.end - series.start);

  /// Where a value falls. Past the edge, it stands on the edge.
  double yOf(double v) {
    if (v.isNaN) return plot.bottom - 4;
    final part = (clampDouble(v, _low, _high) - _low) / (_high - _low);
    return plot.bottom - 4 - (plot.height - 4) * part;
  }

  /// Whether [v] is past the scale: 1 above, -1 below, 0 inside.
  int beyond(double v) => v > _high
      ? 1
      : v < _low
      ? -1
      : 0;

  /// What the sensor said, with its unit. A code has none.
  String valueText(Reason? reason, double? v) {
    if (v == null || !v.isFinite) return '';
    final isCode =
        reason == Reason.placeholder || reason == Reason.maybePlaceholder;
    return isCode
        ? labels.number(v, usefulDecimals([v], 0))
        : labels.withUnit(labels.number(v, series.decimals), unit);
  }

  Place? _place(Fault f) {
    final from = f.at.microsecondsSinceEpoch;
    // A time that goes back is a mark where it came, whatever it says.
    final to = f.reason == Reason.timeBackwards
        ? from
        : f.to.microsecondsSinceEpoch;
    if (to < series.start || from > series.end) return null;
    final a = xOf(math.max(from, series.start));
    final b = math.max(xOf(math.min(to, series.end)), a + 3);
    final band = f.isGap || f.reason == Reason.stuck || b - a > 4 * reach;
    final v = f.value ?? double.nan;
    return Place(f, a, b, band ? null : yOf(v), beyond(v));
  }

  /// Writes the name of each fault beside it. False when one does not fit.
  bool _nameBeside(Lettering ink, TextStyle strong, TextStyle small) {
    if (places.length > 9) return false;
    final taken = <Rect>[];
    final bands = [
      for (final p in places)
        if (p.isBand) p,
    ];
    final lines = <Written>[];
    void write(String text, TextStyle style, Offset at) {
      if (text.isEmpty) return;
      lines.add((
        words: ink.of(text, style),
        halo: ink.of(text, style, halo: look.behind),
        at: at,
      ));
    }

    // Codes or empty values that came all along a gap already name it.
    bool filled(Place gap) =>
        gap.fault.isGap &&
        bands.any(
          (q) =>
              !q.fault.isGap &&
              q.left >= gap.left &&
              q.right <= gap.right &&
              q.right - q.left > (gap.right - gap.left) / 2,
        );
    for (final p in places) {
      if (filled(p)) continue;
      final name = labels.fault(p.fault.reason);
      final style = strong.copyWith(color: look.wordOf(p.fault.reason));
      final value = valueText(p.fault.reason, p.fault.value);
      final second = !p.isBand
          ? value
          : p.beyond == 0
          ? labels.span(p.fault.length)
          // Its line is not on the drawing: the value is said instead.
          : '$value, ${labels.span(p.fault.length)}';
      final a = ink.of(name, style), b = ink.of(second, small);
      final width = math.max(a.width, b.width);
      final height = a.height + (second.isEmpty ? 0 : b.height);
      if (p.isBand) {
        if (width > size.width) return false;
        final x = clampDouble(
          (p.left + p.right) / 2,
          width / 2,
          size.width - width / 2,
        );
        final room = Rect.fromLTWH(x - width / 2, 0, width, height);
        if (taken.any(room.inflate(4).overlaps)) return false;
        taken.add(room);
        write(name, style, Offset(x - a.width / 2, 0));
        write(second, small, Offset(x - b.width / 2, a.height));
        continue;
      }
      final aside = look.reach * 1.25 + 8;
      var beside = math.max(0.0, p.y! - a.height / 2);
      if (beside + height > plot.bottom + 2) beside = plot.bottom + 2 - height;
      final middle = clampDouble(
        p.left - width / 2,
        plot.left,
        math.max(plot.left, plot.right - width),
      );
      Rect? room;
      var least = double.infinity;
      for (final (x, y) in [
        (p.left + aside, beside),
        (p.left - aside - width, beside),
        for (final slide in const [0.0, -0.25, 0.25])
          for (final y in [p.y! - aside - height, p.y! + aside])
            // Never past its mark, even against the edge.
            (clampDouble(middle + slide * width, p.left - width, p.left), y),
      ]) {
        final r = Rect.fromLTWH(x, y, width, height);
        if (r.left < plot.left || r.right > plot.right) continue;
        if (r.top < 0 || r.bottom > plot.bottom + 2) continue;
        if (bands.any((q) => q.left < r.right + 3 && q.right > r.left - 3)) {
          continue;
        }
        if (taken.any(r.inflate(2).overlaps)) continue;
        if (places.any(
          (q) =>
              q != p &&
              !q.isBand &&
              r.inflate(look.reach).contains(Offset(q.left, q.y!)),
        )) {
          continue;
        }
        // Where it hides the least of the curve.
        final hidden = _hidden(r);
        if (hidden < least - 0.05 || (hidden == 0 && least > 0)) {
          (room, least) = (r, hidden);
        }
        if (hidden == 0) break;
      }
      if (room == null) return false;
      taken.add(room);
      final y = room.top;
      // Against the mark, or centered above and below it.
      final side = room.right < p.left
          ? 1.0
          : room.left > p.left
          ? 0.0
          : 0.5;
      write(name, style, Offset(room.left + side * (width - a.width), y));
      write(
        second,
        small,
        Offset(room.left + side * (width - b.width), y + a.height),
      );
    }
    written.addAll(lines);
    return true;
  }

  /// The share of the curve that [r] would cover, among what is under it.
  double _hidden(Rect r) {
    double when(double x) =>
        series.start +
        (x - plot.left) / plot.width * (series.end - series.start);
    final a = series.nearest(when(r.left)), b = series.nearest(when(r.right));
    if (a == null || b == null) return 0;
    var under = 0, all = 0;
    for (var i = a; i <= b; i += 1 + (b - a) ~/ 200) {
      if (series.kind[i] == Kind.hidden) continue;
      all++;
      if (r.inflate(2).contains(Offset(r.center.dx, yOf(series.raw[i])))) {
        under++;
      }
    }
    return all == 0 ? 0 : under / all;
  }

  /// Writes a number on each fault. False when two of them collide.
  bool _number(Lettering ink, TextStyle strong) {
    if (places.length > 9) return false;
    final taken = <Rect>[];
    final lines = <Written>[];
    for (final (i, p) in places.indexed) {
      final style = strong.copyWith(color: look.wordOf(p.fault.reason));
      final a = ink.of('${i + 1}', style);
      final x = clampDouble(
        (p.left + p.right) / 2 - a.width / 2,
        0,
        math.max(0, size.width - a.width),
      );
      final off = look.reach * 1.25 + 3;
      final y = switch (p.y) {
        null => plot.top + 2,
        final m when m - off - a.height < 0 => m + off,
        final m => m - off - a.height,
      };
      final room = Rect.fromLTWH(x, y, a.width, a.height);
      if (taken.any(room.inflate(1).overlaps)) return false;
      taken.add(room);
      lines.add((
        words: a,
        halo: ink.of('${i + 1}', style, halo: look.behind),
        at: room.topLeft,
      ));
    }
    written.addAll(lines);
    return true;
  }

  void _writeTimes(Lettering ink, TextStyle small, bool utc, double y) {
    // The most that could ever fit, then fewer until they all do.
    var most = math.max(1, plot.width ~/ (small.fontSize! * 2.4));
    while (true) {
      final marks = timeMarks(series.start, series.end, most, utc: utc);
      final lines = <Written>[];
      var edge = -double.infinity;
      var fits = true;
      for (final (time, at) in marks.at) {
        final words = ink.of(labels.mark(time, marks.step), small);
        final x = xOf(at) - words.width / 2;
        if (x < 0 || x + words.width > size.width) continue;
        if (x < edge + small.fontSize!) {
          fits = false;
          break;
        }
        edge = x + words.width;
        lines.add((words: words, halo: null, at: Offset(x, y)));
      }
      if (fits) {
        written.addAll(lines);
        return;
      }
      if (most <= 1) return;
      most = math.min(most - 1, marks.at.length - 1);
      if (most < 1) return;
    }
  }

  /// The fault under a finger, if there is one close enough.
  Place? hit(Offset at, {double reach = 22}) {
    Place? best;
    var least = double.infinity;
    for (final p in places) {
      final double far;
      if (p.y case final y?) {
        far = (Offset((p.left + p.right) / 2, y) - at).distance;
      } else {
        if (at.dy < plot.top - 4 || at.dy > plot.bottom + 4) continue;
        // A band gives way to a mark that stands on it.
        far = at.dx < p.left
            ? p.left - at.dx
            : at.dx > p.right
            ? at.dx - p.right
            : reach * 0.6;
      }
      if (far <= reach && far < least) (best, least) = (p, far);
    }
    return best;
  }
}
