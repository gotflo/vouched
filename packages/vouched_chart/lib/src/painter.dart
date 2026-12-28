import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:vouched/vouched.dart' show Reason;

import 'lettering.dart';
import 'look.dart';
import 'plan.dart';
import 'series.dart';
import 'style.dart';

/// Draws a [Plan].
final class PlanPainter extends CustomPainter {
  /// Draws [plan].
  const PlanPainter(this.plan);

  /// What to draw.
  final Plan plan;

  @override
  void paint(Canvas canvas, Size size) {
    final look = plan.look, plot = plan.plot;
    final rule = Paint()
      ..color = look.rule
      ..strokeWidth = 1;
    for (final y in plan.grid) {
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), rule);
    }
    for (final p in plan.places) {
      if (p.isBand) _band(canvas, p);
    }
    _curve(canvas);
    _marks(canvas);
    if (plan.ribbon case final y?) {
      paintRibbon(canvas, plan.series, look, plan.xOf, y, 8);
    }
    for (final w in plan.written) {
      w.halo?.paint(canvas, w.at);
    }
    for (final w in plan.written) {
      w.words.paint(canvas, w.at);
    }
  }

  void _band(Canvas canvas, Place p) {
    final look = plan.look, plot = plan.plot;
    final color = look.shapeOf(p.fault.reason);
    final box = RRect.fromLTRBR(
      p.left,
      plot.top,
      p.right,
      plot.bottom,
      const Radius.circular(6),
    );
    if (look.band != VouchedBand.outlined) {
      canvas.drawRRect(
        box,
        Paint()
          ..color = color.withValues(
            alpha: look.band == VouchedBand.filled ? 0.16 : 0.05,
          ),
      );
    }
    if (look.band == VouchedBand.outlined) {
      canvas.drawRRect(
        box,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    if (look.band == VouchedBand.hatched) {
      final lines = Path();
      for (var x = p.left - plot.height; x < p.right; x += 9) {
        lines
          ..moveTo(x, plot.bottom)
          ..lineTo(x + plot.height, plot.top);
      }
      canvas
        ..save()
        ..clipRRect(box)
        ..drawPath(
          lines,
          Paint()
            ..color = color.withValues(alpha: 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        )
        ..restore();
    }
  }

  void _curve(Canvas canvas) {
    final look = plan.look, plot = plan.plot, s = plan.series;
    final lines = [for (var i = 0; i < Kind.hidden; i++) Path()];
    final fill = Path();
    final dots = look.trace == VouchedTrace.dots;
    final cells = <int>{};

    // One column of pixels holds four points at most: where the line enters,
    // its lowest, its highest, and where it leaves.
    var kind = Kind.hidden;
    var opened = 0.0, x = 0.0;
    var column = -1 << 30;
    var enter = 0.0, low = 0.0, high = 0.0, leave = 0.0;
    var lowFirst = true, alone = true;
    void flush() {
      if (kind == Kind.hidden) return;
      final path = lines[kind], area = kind == Kind.good ? fill : null;
      for (final y in [
        if (lowFirst) ...[low, high] else ...[high, low],
        leave,
      ]) {
        if (y == enter && low == high) continue;
        path.lineTo(x, y);
        area?.lineTo(x, y);
      }
    }

    void close() {
      flush();
      if (kind == Kind.hidden) return;
      // A sample alone is still a dot.
      if (alone) lines[kind].lineTo(x + 0.01, leave);
      if (kind == Kind.good) {
        fill
          ..lineTo(x, plot.bottom)
          ..lineTo(opened, plot.bottom)
          ..close();
      }
      kind = Kind.hidden;
    }

    for (var i = 0; i < s.us.length; i++) {
      final k = s.kind[i];
      if (k == Kind.hidden ||
          s.us[i] > s.end ||
          // On the edge, it would look like the value of the edge.
          (k == Kind.stuck && plan.beyond(s.raw[i]) != 0)) {
        close();
        continue;
      }
      final px = plan.xOf(s.us[i]), y = plan.yOf(s.raw[i]);
      if (dots && k != Kind.stuck) {
        // On the same pixels, one dot is enough.
        final cell = (px * 2).round() * 65536 + (y * 2).round();
        if (cells.add(cell * 4 + k)) {
          lines[k]
            ..moveTo(px, y)
            ..lineTo(px + 0.01, y);
        }
        continue;
      }
      if (k != kind || s.cut[i]) {
        // The line goes on when only the verdict is missing.
        final from =
            !s.cut[i] &&
                kind != Kind.hidden &&
                kind != Kind.stuck &&
                k != Kind.stuck
            ? Offset(x, leave)
            : null;
        close();
        kind = k;
        opened = x = px;
        column = px.floor();
        enter = low = high = leave = y;
        alone = from == null;
        lines[k].moveTo(from?.dx ?? px, from?.dy ?? y);
        if (from != null) lines[k].lineTo(px, y);
        if (k == Kind.good) fill.moveTo(px, y);
        continue;
      }
      alone = false;
      if (px.floor() == column) {
        if (y < high) {
          high = y;
          lowFirst = true;
        }
        if (y > low) {
          low = y;
          lowFirst = false;
        }
        leave = y;
        x = px;
        continue;
      }
      flush();
      x = px;
      column = px.floor();
      enter = low = high = leave = y;
      lines[k].lineTo(px, y);
      if (k == Kind.good) fill.lineTo(px, y);
    }
    close();

    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(
          plot.left - look.lineWidth,
          0,
          plot.right + look.lineWidth,
          plot.bottom,
        ),
      );
    if (look.trace == VouchedTrace.area) {
      canvas.drawPath(fill, Paint()..color = look.line.withValues(alpha: 0.14));
    }
    Paint pen(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final width = look.lineWidth + (dots ? 1 : 0);
    canvas
      ..drawPath(
        lines[Kind.learning],
        pen(look.line.withValues(alpha: 0.45), width),
      )
      ..drawPath(lines[Kind.good], pen(look.line, width))
      ..drawPath(
        lines[Kind.stuck],
        pen(look.shapeOf(Reason.stuck), look.lineWidth + 0.8),
      )
      ..drawPath(_dashed(lines[Kind.pending]), pen(look.soft, look.lineWidth))
      ..restore();
  }

  static Path _dashed(Path path) {
    final out = Path();
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        out.addPath(m.extractPath(d, math.min(d + 2, m.length)), Offset.zero);
      }
    }
    return out;
  }

  void _marks(Canvas canvas) {
    final look = plan.look, r = plan.reach;
    final edge = Paint()
      ..color = look.behind
      ..style = PaintingStyle.stroke
      ..strokeWidth = plan.naming == Naming.counted ? 1 : 2
      ..strokeJoin = StrokeJoin.round;
    final drawn = <int>{};
    for (final p in plan.places) {
      final y = p.y;
      if (y == null) continue;
      // Hundreds of marks at the same place look like one.
      if (!drawn.add((p.left / 2).round() * 65536 + (y / 2).round())) continue;
      final shape = markPath(look.marker, Offset(p.left, y), r, p.beyond);
      canvas
        ..drawPath(shape, Paint()..color = look.shapeOf(p.fault.reason))
        ..drawPath(shape, edge);
      // Hollow when the value still counts in the mean.
      if (!p.fault.leftOut) {
        final heart = Offset(p.left, y + r * 0.13 * p.beyond);
        canvas.drawPath(
          markPath(look.marker, heart, r * 0.45, p.beyond),
          Paint()..color = look.behind,
        );
      }
    }
  }

  @override
  bool shouldRepaint(PlanPainter old) => old.plan != plan;
}

/// The shape of a mark around [at]. Past the scale, a triangle points to where
/// the value really is, whatever the [marker].
Path markPath(VouchedMarker marker, Offset at, double r, [int beyond = 0]) =>
    switch (marker) {
      _ when beyond != 0 =>
        Path()..addPolygon([
          at.translate(0, -r * 1.2 * beyond),
          at.translate(r * 1.25, r * beyond),
          at.translate(-r * 1.25, r * beyond),
        ], true),
      VouchedMarker.circle =>
        Path()..addOval(Rect.fromCircle(center: at, radius: r)),
      VouchedMarker.square =>
        Path()..addRect(Rect.fromCircle(center: at, radius: r)),
      VouchedMarker.diamond =>
        Path()..addPolygon([
          at.translate(0, -r * 1.25),
          at.translate(r * 1.25, 0),
          at.translate(0, r * 1.25),
          at.translate(-r * 1.25, 0),
        ], true),
    };

/// The whole signal at a glance: the line where it is good, each fault in its
/// color.
void paintRibbon(
  Canvas canvas,
  Series s,
  Look look,
  double Function(num us) xOf,
  double y,
  double thick,
) {
  if (s.isEmpty) return;
  void bar(double a, double b, Color color) => canvas.drawRect(
    Rect.fromLTRB(a, y - thick / 2, b, y + thick / 2),
    Paint()..color = color,
  );
  var measured = 0.0;
  for (final (from, to) in s.stretches) {
    if (to < s.start || from > s.end) continue;
    final a = xOf(math.max(from, s.start));
    final b = math.max(xOf(math.min(to, s.end)), a + 1);
    bar(a, b, look.line);
    measured += b - a;
  }
  // A short fault must be seen, but many of them must not fill the band: made
  // wider, they take a tenth of it at most.
  final least = math.min(3.0, 0.1 * measured / math.max(1, s.faults.length));
  for (final f in s.faults) {
    final from = f.at.microsecondsSinceEpoch;
    final to = f.reason == Reason.timeBackwards
        ? from
        : f.to.microsecondsSinceEpoch;
    if (to < s.start || from > s.end) continue;
    final a = xOf(math.max(from, s.start));
    final color = look.shapeOf(f.reason);
    bar(
      a,
      math.max(xOf(math.min(to, s.end)), a + least),
      f.isGap ? Color.lerp(look.behind, color, 0.45)! : color,
    );
  }
}

/// What the pointer shows, and the ring around the chosen fault.
final class FrontPainter extends CustomPainter {
  /// Draws over [plan].
  const FrontPainter(
    this.plan, {
    required this.ink,
    required this.scaler,
    required this.utc,
    this.chosen,
    this.pointer,
    this.focused = false,
  });

  /// The chart below.
  final Plan plan;

  /// The words.
  final Lettering ink;

  /// The size the phone asks for.
  final TextScaler scaler;

  /// Whether times are shown in UTC.
  final bool utc;

  /// The chosen fault.
  final Place? chosen;

  /// Where the pointer stands, across.
  final double? pointer;

  /// Whether the keyboard acts on the chart.
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final look = plan.look, plot = plan.plot;
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(4),
          const Radius.circular(10),
        ),
        Paint()
          ..color = look.text
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    if (chosen case final p?) {
      final ring = Paint()
        ..color = look.shapeOf(p.fault.reason)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      if (p.y case final y?) {
        canvas.drawCircle(Offset(p.left, y), plan.reach * 1.25 + 3, ring);
      } else {
        canvas.drawRRect(
          RRect.fromLTRBR(
            p.left - 1,
            plot.top - 1,
            p.right + 1,
            plot.bottom + 1,
            const Radius.circular(7),
          ),
          ring,
        );
      }
    }
    if (pointer case final x?) _point(canvas, size, x);
  }

  void _point(Canvas canvas, Size size, double x) {
    final look = plan.look, plot = plan.plot, s = plan.series;
    if (x < plot.left || x > plot.right || s.isEmpty) return;
    final said = read(x);
    if (said == null) return;
    canvas.drawLine(
      Offset(said.x, plot.top),
      Offset(said.x, plot.bottom),
      Paint()
        ..color = look.soft
        ..strokeWidth = 1,
    );
    TextStyle on(TextStyle style) => style.copyWith(
      color: look.behind,
      fontSize: scaler.scale(look.small.fontSize!),
      height: 1.35,
      fontFeatures: look.small.fontFeatures,
    );
    ink
      ..begin()
      ..direction = plan.labels.direction;
    final lines = [
      for (final (i, t) in said.lines.indexed)
        if (t.isNotEmpty) ink.of(t, on(i == 0 ? look.strong : look.base)),
    ];
    var width = 22.0, height = 14.0;
    for (final l in lines) {
      width = math.max(width, l.width + 22);
      height += l.height;
    }
    ink.tidy();
    final right = said.x + 12 + width <= size.width;
    final left = right ? said.x + 12 : math.max(0.0, said.x - 12 - width);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 0, width, height),
        const Radius.circular(12),
      ),
      Paint()..color = look.text,
    );
    var y = 7.0;
    for (final l in lines) {
      l.paint(canvas, Offset(left + 11, y));
      y += l.height;
    }
  }

  /// What stands under [x]: its place, and up to three lines.
  ({double x, List<String> lines})? read(double x) {
    final s = plan.series, plot = plan.plot, labels = plan.labels;
    final at = s.start + (x - plot.left) / plot.width * (s.end - s.start);
    DateTime when(int us) {
      final t = DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);
      return utc ? t : t.toLocal();
    }

    for (final p in plan.places) {
      if (!p.fault.isGap) continue;
      if (x > p.left && x < p.right) {
        return (
          x: x,
          lines: [labels.fault(null), labels.moment(_round(when(at.round())))],
        );
      }
    }
    final i = s.nearest(at);
    if (i == null) return null;
    final why = s.why[i], v = s.raw[i];
    final value = plan.valueText(why, v);
    final verdict = switch (why) {
      final r? => labels.fault(r),
      null when s.kind[i] == Kind.pending => labels.pending,
      null => labels.goodValue,
    };
    return (
      x: plan.xOf(s.us[i]).clamp(plot.left, plot.right),
      lines: [
        if (value.isNotEmpty) value,
        labels.moment(when(s.us[i])),
        verdict,
      ],
    );
  }

  /// Inside a gap there is no sample to name: the minute is enough.
  static DateTime _round(DateTime t) => t.subtract(
    Duration(
      seconds: t.second,
      milliseconds: t.millisecond,
      microseconds: t.microsecond,
    ),
  );

  @override
  bool shouldRepaint(FrontPainter old) =>
      old.plan != plan ||
      old.chosen != chosen ||
      old.pointer != pointer ||
      old.focused != focused;
}
