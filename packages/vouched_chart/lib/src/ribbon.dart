import 'package:flutter/material.dart';
import 'package:vouched/vouched.dart';

import 'chart.dart';
import 'labels.dart';
import 'live.dart';
import 'look.dart';
import 'painter.dart';
import 'series.dart';
import 'style.dart';

/// A whole signal in one thin band: the line color where it is good, and the
/// color of each fault. For a list of sensors.
///
/// ```dart
/// VouchedRibbon(audit, title: 'Greenhouse', unit: '°C')
/// ```
class VouchedRibbon extends StatefulWidget {
  /// Sums up a series already checked, or its part from [from] to [to].
  const VouchedRibbon(
    Audit this.audit, {
    super.key,
    this.title,
    this.unit = '',
    this.labels = const VouchedLabels.en(),
    this.style,
    this.hide = const {},
    this.from,
    this.to,
  }) : gate = null,
       window = null;

  /// Follows a sensor.
  const VouchedRibbon.live(
    LiveGate this.gate, {
    super.key,
    this.title,
    this.unit = '',
    this.labels = const VouchedLabels.en(),
    this.style,
    this.hide = const {},
    this.window,
  }) : audit = null,
       from = null,
       to = null;

  /// The series, unless the ribbon is live.
  final Audit? audit;

  /// The sensor, when the ribbon is live.
  final LiveGate? gate;

  /// The name on the left. By default, the name of the sensor.
  final String? title;

  /// The unit of the values.
  final String unit;

  /// The words and the numbers.
  final VouchedLabels labels;

  /// What you want to change in the look.
  final VouchedStyle? style;

  /// [VouchedPart.mean] takes the number away.
  final Set<VouchedPart> hide;

  /// The part of the series to sum up.
  final DateTime? from, to;

  /// The time kept in view, live.
  final Duration? window;

  @override
  State<VouchedRibbon> createState() => _VouchedRibbonState();
}

class _VouchedRibbonState extends State<VouchedRibbon> {
  Series? _series;
  Summary? _summary;

  @override
  void initState() {
    super.initState();
    widget.gate?.addListener(_heard);
  }

  @override
  void didUpdateWidget(VouchedRibbon old) {
    super.didUpdateWidget(old);
    if (old.gate != widget.gate) {
      old.gate?.removeListener(_heard);
      widget.gate?.addListener(_heard);
    }
    if (old.audit != widget.audit ||
        old.gate != widget.gate ||
        old.from != widget.from ||
        old.to != widget.to ||
        old.window != widget.window) {
      _series = _summary = null;
    }
  }

  @override
  void dispose() {
    widget.gate?.removeListener(_heard);
    super.dispose();
  }

  void _heard() => setState(() => _series = null);

  Series _read() {
    if (_series case final s?) return s;
    if (widget.audit case final audit?) {
      final shown = partOf(audit, widget.from, widget.to);
      _summary = shown.summary;
      return _series = shown.series;
    }
    return _series = liveSeries(widget.gate!, widget.window);
  }

  @override
  Widget build(BuildContext context) {
    final series = _read(), labels = widget.labels;
    final look = Look.of(context, widget.style);
    final title =
        widget.title ?? widget.audit?.source ?? widget.gate?.gate.source ?? '';
    final number = widget.gate == null ? _summary?.mean.value : series.lastGood;
    String value(double v) =>
        labels.withUnit(labels.number(v, series.decimals), widget.unit);
    final ribbon = Semantics(
      container: true,
      label: series.isEmpty
          ? null
          : labels.summary(title, series.tally, judged: series.rules.learned),
      child: Sheet(
        look: look,
        padding: look.padding ?? const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 24,
              runSpacing: 4,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title.isNotEmpty)
                      // Already said, before the faults.
                      ExcludeSemantics(
                        excluding: !series.isEmpty,
                        child: Text(title, style: look.strong),
                      ),
                    Text(
                      series.isEmpty
                          ? labels.empty
                          : widget.gate?.quietUntil != null &&
                                series.silence != null
                          ? labels.silent(labels.span(series.silence!))
                          : series.rules.learned
                          ? labels.good(labels.percent(series.goodShare))
                          : widget.gate == null
                          ? labels.unchecked.$1
                          : labels.learning,
                      style: look.base.copyWith(color: look.soft),
                    ),
                  ],
                ),
                if (number != null && !widget.hide.contains(VouchedPart.mean))
                  Text(
                    value(number),
                    semanticsLabel:
                        '${widget.gate == null ? labels.meanOf(_summary?.mean.quality) : labels.last}, ${value(number)}',
                    style: look.strong.copyWith(
                      fontSize: look.size * 1.15,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 10,
              child: CustomPaint(painter: _RibbonPainter(series, look)),
            ),
          ],
        ),
      ),
    );
    // In a row that sets no width, a usual one.
    return LayoutBuilder(
      builder: (context, box) =>
          box.hasBoundedWidth ? ribbon : SizedBox(width: 320, child: ribbon),
    );
  }
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter(this.series, this.look);

  final Series series;
  final Look look;

  @override
  void paint(Canvas canvas, Size size) {
    final span = series.end - series.start;
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5)),
    );
    paintRibbon(
      canvas,
      series,
      look,
      (us) => span == 0 ? 0 : size.width * (us - series.start) / span,
      size.height / 2,
      size.height,
    );
  }

  @override
  bool shouldRepaint(_RibbonPainter old) =>
      old.series != series || old.look != look;
}
