import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vouched/vouched.dart';

import 'fault.dart';
import 'lettering.dart';
import 'labels.dart';
import 'live.dart';
import 'look.dart';
import 'painter.dart';
import 'plan.dart';
import 'series.dart';
import 'style.dart';

/// A signal with its faults named, and a mean without what is surely wrong.
///
/// ```dart
/// VouchedChart(Audit.of(samples, source: 'Greenhouse'), unit: '°C')
/// ```
///
/// Without any setting, it takes the colors and the font of your theme, light
/// or dark. A tap on a fault, or the arrow keys, tells why it is one.
class VouchedChart extends StatefulWidget {
  /// Shows a series already checked. [from] and [to] show a part of it: the
  /// mean is then the mean of that part.
  const VouchedChart(
    Audit this.audit, {
    super.key,
    this.title,
    this.unit = '',
    this.labels = const VouchedLabels.en(),
    this.style,
    this.height = 340,
    this.hide = const {},
    this.from,
    this.to,
    this.utc = false,
    this.onSelected,
  }) : gate = null,
       window = null;

  /// Follows a sensor. [window] is the time kept in view: by default, what 240
  /// samples take.
  const VouchedChart.live(
    LiveGate this.gate, {
    super.key,
    this.title,
    this.unit = '',
    this.labels = const VouchedLabels.en(),
    this.style,
    this.height = 340,
    this.hide = const {},
    this.window,
    this.utc = false,
    this.onSelected,
  }) : audit = null,
       from = null,
       to = null;

  /// The series, unless the chart is live.
  final Audit? audit;

  /// The sensor, when the chart is live.
  final LiveGate? gate;

  /// What stands at the top. By default, the name of the sensor.
  final String? title;

  /// The unit of the values.
  final String unit;

  /// The words, the numbers and the dates.
  final VouchedLabels labels;

  /// What you want to change in the look.
  final VouchedStyle? style;

  /// The height of the drawing, without the title and the panel.
  final double height;

  /// The parts you do not want.
  final Set<VouchedPart> hide;

  /// The part of the series to show.
  final DateTime? from, to;

  /// The time kept in view, live. The gate must remember as much: see
  /// [LiveGate.keep].
  final Duration? window;

  /// Whether times are written in UTC. By default, they follow the device.
  final bool utc;

  /// Called with the fault just chosen, or with null when none is chosen any
  /// more. Live, it is the fault as it was at that moment: it may still grow.
  final ValueChanged<Fault?>? onSelected;

  @override
  State<VouchedChart> createState() => _VouchedChartState();
}

class _VouchedChartState extends State<VouchedChart>
    with AutomaticKeepAliveClientMixin {
  final _ink = Lettering(), _front = Lettering();
  Series? _series;
  Summary? _summary;
  double? _raw;
  Plan? _plan;
  Object? _planKey;
  (double, double)? _scale;
  Fault? _chosen;

  /// Whether a screen reader reads the panel by itself. Not after a step, since
  /// the chart has just said the same thing. For five seconds, since a slow phone
  /// may be late, and in the same words: a fault that grows, live, is read once.
  bool _aloud = true;
  String? _told;
  Timer? _hush;
  double? _pointer;
  bool _focused = false, _listed = false;

  /// In a list, what was chosen is still there when one scrolls back.
  @override
  bool get wantKeepAlive => _chosen != null;

  @override
  void initState() {
    super.initState();
    widget.gate?.addListener(_heard);
    PaintingBinding.instance.systemFonts.addListener(_fontsCame);
  }

  @override
  void didUpdateWidget(VouchedChart old) {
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
      _series = _summary = _raw = _scale = _pointer = null;
    }
    if (old.gate != widget.gate) _lose();
  }

  @override
  void dispose() {
    _hush?.cancel();
    widget.gate?.removeListener(_heard);
    PaintingBinding.instance.systemFonts.removeListener(_fontsCame);
    _ink.forget();
    _front.forget();
    super.dispose();
  }

  void _heard() => setState(() => _series = null);

  void _fontsCame() => setState(() {
    _ink.forget();
    _front.forget();
    _planKey = null;
  });

  void _choose(Fault? fault, {bool aloud = true}) {
    if (fault == _chosen) return;
    setState(() {
      _chosen = fault;
      _aloud = aloud;
      _told = null;
      _pointer = null;
    });
    _hush?.cancel();
    if (aloud && fault != null) {
      _hush = Timer(
        const Duration(seconds: 5),
        () => setState(() => _aloud = false),
      );
    }
    updateKeepAlive();
    widget.onSelected?.call(fault);
  }

  /// The chosen fault as it is now: live, it may have grown since. In another
  /// series, it may not be there any more.
  void _renew(Series series) {
    if (_chosen == null) return;
    for (final f in series.faults) {
      if (f != _chosen) continue;
      _chosen = f;
      return;
    }
    // Live, what has just left the window can still be read.
    if (widget.gate == null) _lose();
  }

  void _lose() {
    if (_chosen == null) return;
    _chosen = null;
    // Not now: the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      updateKeepAlive();
      widget.onSelected?.call(null);
    });
  }

  /// The next fault, or the one before. Null at the end.
  Fault? _beside(int by) {
    final faults = _plan?.places ?? const [];
    if (faults.isEmpty) return null;
    final now = faults.indexWhere((p) => p.fault == _chosen);
    var next = now < 0 ? (by > 0 ? 0 : faults.length - 1) : now + by;
    // Two faults of the same kind at the same instant are one step.
    while (next >= 0 && next < faults.length && faults[next].fault == _chosen) {
      next += by;
    }
    return next >= 0 && next < faults.length ? faults[next].fault : null;
  }

  /// Before the first fault comes the tally. With a single one, there would be
  /// nowhere to go, and a screen reader would lose its slider.
  void _step(int by) {
    final next = _beside(by);
    if (next != null || by < 0) _choose(next, aloud: false);
  }

  Series _read() {
    if (_series case final s?) return s;
    if (widget.audit case final audit?) {
      final shown = partOf(audit, widget.from, widget.to);
      _summary = shown.summary;
      _raw = shown.raw;
      _renew(shown.series);
      return _series = shown.series;
    }
    final series = liveSeries(widget.gate!, widget.window);
    _renew(series);
    // In a long silence, nothing is left to choose a scale from.
    if (_scale != null &&
        !series.isEmpty &&
        series.stretches.last.$2 < series.start) {
      return _series = series;
    }
    final (low, high) = Plan.limitsOf(series);
    // A scale that breathes with each sample tires the eye. It grows at once,
    // and shrinks only when the signal fills too little of it.
    if (_scale case (
      final a,
      final b,
    ) when low >= a && high <= b && high - low > 0.6 * (b - a)) {
      return _series = series;
    }
    _scale = (low, high);
    return _series = series;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final series = _read();
    final look = Look.of(context, widget.style);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.hasBoundedWidth ? box.maxWidth : 600.0;
        final padding =
            look.padding ?? EdgeInsets.all((width * 0.03).clamp(14, 22));
        final inner = math.max(
          40.0,
          width - padding.horizontal - (look.border ? 2 : 0),
        );
        return Sheet(
          look: look,
          padding: padding,
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(look, series),
              const SizedBox(height: 10),
              if (series.isEmpty)
                SizedBox(
                  height: widget.height,
                  child: Center(
                    child: Text(
                      widget.labels.empty,
                      style: look.base.copyWith(color: look.soft),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else ...[
                _drawing(context, look, series, inner),
                if (_plan!.naming case Naming.numbered || Naming.counted)
                  _list(look)
                else if (_listed && widget.gate != null)
                  // Live, the list keeps its place between two faults.
                  const SizedBox(height: 48),
                if (!widget.hide.contains(VouchedPart.details))
                  _panel(look, series, inner, still),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Live, that the sensor says nothing any more, and for how long.
  String? _silence(Series series) {
    final long = widget.gate?.quietUntil == null ? null : series.silence;
    return long == null ? null : widget.labels.silent(widget.labels.span(long));
  }

  Widget _header(Look look, Series series) {
    final labels = widget.labels;
    final live = widget.gate != null;
    final title =
        widget.title ?? widget.audit?.source ?? widget.gate?.gate.source;
    String value(double v) =>
        labels.withUnit(labels.number(v, series.decimals), widget.unit);
    final subtitle = live
        ? (_silence(series) ??
              (series.rules.learned ? labels.following : labels.learning))
        : _summary == null
        ? null
        : labels.measured(labels.percent(_summary!.coverage));
    final number = live ? series.lastGood : _summary?.mean.value;
    final soft = look.base.copyWith(color: look.soft);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 24,
      runSpacing: 6,
      children: [
        if (title != null || subtitle != null)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null && title.isNotEmpty)
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: look.strong.copyWith(
                      fontSize: look.size * 1.3,
                      height: 1.25,
                    ),
                  ),
                ),
              if (subtitle != null) Text(subtitle, style: soft),
            ],
          ),
        if (!widget.hide.contains(VouchedPart.mean) && !series.isEmpty)
          MergeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  live ? labels.last : labels.meanOf(_summary?.mean.quality),
                  style: soft,
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 10,
                  children: [
                    Text(
                      number == null
                          ? (live ? labels.pending : labels.tooLittle)
                          : value(number),
                      style: look.strong.copyWith(
                        fontSize: look.size * (number == null ? 1.15 : 1.75),
                        height: 1.2,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (_raw case final v? when !live)
                      Text(labels.everything(value(v)), style: soft),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _drawing(
    BuildContext context,
    Look look,
    Series series,
    double width,
  ) {
    final size = Size(width, widget.height);
    final scaler = MediaQuery.textScalerOf(context);
    final key = (
      series, look, widget.labels, widget.unit, size, scaler, widget.utc, //
      _scale, Object.hashAllUnordered(widget.hide),
    );
    if (key != _planKey) {
      _planKey = key;
      _plan = Plan.of(
        series,
        look: look,
        labels: widget.labels,
        unit: widget.unit,
        hide: widget.hide,
        size: size,
        scaler: scaler,
        ink: _ink,
        utc: widget.utc,
        scale: _scale,
        steady: widget.gate != null,
      );
    }
    final plan = _plan!;
    final details = !widget.hide.contains(VouchedPart.details);
    Place? chosen;
    for (final p in plan.places) {
      if (p.fault == _chosen) chosen = p;
    }
    void point(double? x) {
      if (details && x != _pointer) setState(() => _pointer = x);
    }

    final title =
        widget.title ?? widget.audit?.source ?? widget.gate?.gate.source;
    // A screen reader goes from fault to fault, as on a slider. Android says the
    // value first, so the reason is in the value and the label stays short.
    final before = _beside(-1), after = _beside(1);
    String? said(Fault? f) {
      if (f == null) return null;
      final (title, text) = _wordsOf(f, series);
      return '$title. $text';
    }

    final steps = plan.places.isNotEmpty;
    String sum(String name) =>
        widget.labels.summary(name, series.tally, judged: series.rules.learned);
    return Semantics(
      container: true,
      image: !steps,
      slider: steps,
      label: steps ? title ?? '' : sum(title ?? ''),
      value: steps ? said(chosen?.fault) ?? sum('') : null,
      increasedValue: said(after),
      decreasedValue: said(before) ?? (chosen == null ? null : sum('')),
      onIncrease: after == null ? null : () => _step(1),
      onDecrease: before == null && chosen == null ? null : () => _step(-1),
      child: FocusableActionDetector(
        enabled: plan.places.isNotEmpty,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        // With no fault to give up, Escape is left to the dialog around.
        shortcuts: {..._arrows, if (_chosen != null) ..._escape},
        actions: {
          _StepIntent: CallbackAction<_StepIntent>(
            onInvoke: (i) => i.by == 0 ? _choose(null) : _step(i.by),
          ),
        },
        child: MouseRegion(
          onHover: (e) => point(e.localPosition.dx),
          onExit: (_) => point(null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (tap) {
              final place = plan.hit(tap.localPosition);
              if (place != null) {
                _choose(place.fault == _chosen ? null : place.fault);
                return;
              }
              _choose(null);
              if (tap.kind != PointerDeviceKind.mouse) {
                point(_pointer == null ? tap.localPosition.dx : null);
              }
            },
            // A long press, so that a page can still be swiped or scrolled.
            onLongPressStart: (e) => point(e.localPosition.dx),
            onLongPressMoveUpdate: (e) => point(e.localPosition.dx),
            onLongPressEnd: (_) => point(null),
            child: RepaintBoundary(
              child: CustomPaint(
                size: size,
                painter: PlanPainter(plan),
                foregroundPainter: FrontPainter(
                  plan,
                  ink: _front,
                  scaler: scaler,
                  utc: widget.utc,
                  chosen: chosen,
                  pointer: _pointer,
                  focused: _focused,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The faults in a list, when their names do not fit on the curve.
  Widget _list(Look look) {
    _listed = true;
    final plan = _plan!, labels = widget.labels;
    final items = <Widget>[];
    if (plan.naming == Naming.numbered) {
      for (final (i, p) in plan.places.indexed) {
        items.add(
          _Item(
            look: look,
            reason: p.fault.reason,
            number: i + 1,
            text: labels.fault(p.fault.reason),
            chosen: p.fault == _chosen,
            onTap: () => _choose(p.fault == _chosen ? null : p.fault),
          ),
        );
      }
    } else {
      final kinds = <Reason?, List<Fault>>{};
      for (final p in plan.places) {
        (kinds[p.fault.reason] ??= []).add(p.fault);
      }
      for (final MapEntry(key: reason, value: faults) in kinds.entries) {
        items.add(
          _Item(
            look: look,
            reason: reason,
            text: labels.counted(labels.fault(reason), faults.length),
            chosen: _chosen != null && _chosen!.reason == reason,
            // Each tap goes to the next one.
            onTap: () => _choose(
              faults[(faults.indexWhere((f) => f == _chosen) + 1) %
                  faults.length],
            ),
          ),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(spacing: 18, children: items),
    );
  }

  /// A fault in words: what and when, then why.
  (String, String) _wordsOf(Fault f, Series series) {
    final from = widget.utc ? f.from.toUtc() : f.from.toLocal();
    final labels = widget.labels;
    return (
      '${labels.fault(f.reason)}, ${labels.moment(from)}',
      labels.explain(f, _plan!.valueText(f.reason, f.value), series.rules),
    );
  }

  Widget _panel(Look look, Series series, double width, bool still) {
    final labels = widget.labels, fault = _chosen;
    final (title, text) = fault != null
        ? _wordsOf(fault, series)
        : series.faults.isEmpty && widget.gate == null
        ? (series.rules.learned ? labels.allGood : labels.unchecked)
        : labels.invitation;
    final lines = width < 480 ? 4.2 : 2.8;
    final told = fault != null && _aloud ? _told ??= '$title\n$text' : null;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        constraints: BoxConstraints(
          minHeight:
              MediaQuery.textScalerOf(context).scale(look.size) * lines + 24,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: look.calm,
          borderRadius: BorderRadius.circular(math.max(0, look.radius - 6)),
        ),
        child: AnimatedSwitcher(
          duration: still ? Duration.zero : const Duration(milliseconds: 180),
          layoutBuilder: (now, before) => Stack(
            alignment: AlignmentDirectional.topStart,
            children: [
              // What leaves takes no room, and a screen reader is done with it.
              for (final b in before)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: ExcludeSemantics(child: b),
                ),
              ?now,
            ],
          ),
          child: Semantics(
            key: ValueKey(fault),
            liveRegion: told != null,
            label: told,
            excludeSemantics: told != null,
            container: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: look.strong),
                Text(text, style: look.base.copyWith(color: look.soft)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepIntent extends Intent {
  const _StepIntent(this.by);

  final int by;
}

const _arrows = {
  SingleActivator(LogicalKeyboardKey.arrowRight): _StepIntent(1),
  SingleActivator(LogicalKeyboardKey.arrowLeft): _StepIntent(-1),
};
const _escape = {SingleActivator(LogicalKeyboardKey.escape): _StepIntent(0)};

/// One line of the list: a disc of the color of the fault, and its name.
class _Item extends StatelessWidget {
  const _Item({
    required this.look,
    required this.reason,
    required this.text,
    required this.chosen,
    required this.onTap,
    this.number,
  });

  final Look look;
  final Reason? reason;
  final String text;
  final bool chosen;
  final VoidCallback onTap;
  final int? number;

  @override
  Widget build(BuildContext context) {
    final color = look.shapeOf(reason);
    final disc = MediaQuery.textScalerOf(context).scale(20);
    return Semantics(
      button: true,
      selected: chosen,
      label: number == null ? text : '$number, $text',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: number == null ? disc * 0.6 : disc,
                  height: number == null ? disc * 0.6 : disc,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  child: number == null
                      ? null
                      : Text(
                          '$number',
                          style: look.strong.copyWith(
                            color: look.over(color),
                            fontSize: 12,
                            height: 1,
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(text, style: chosen ? look.strong : look.base),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The surface that carries a chart or a ribbon.
class Sheet extends StatelessWidget {
  /// Puts [child] on a card.
  const Sheet({
    required this.look,
    required this.padding,
    required this.child,
    this.width,
    super.key,
  });

  /// The colors and the shapes.
  final Look look;

  /// The space around [child].
  final EdgeInsets padding;

  /// How wide it is.
  final double? width;

  /// What it carries.
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    padding: padding,
    decoration: BoxDecoration(
      color: look.background,
      border: look.border ? Border.all(color: look.rule) : null,
      borderRadius: BorderRadius.circular(look.radius),
    ),
    child: child,
  );
}

/// A series ready to be shown, and what it comes down to. `raw` is the mean
/// with the faults left in, or null when no number was left out.
typedef Shown = ({Series series, Summary? summary, double? raw});

/// A long series is read once, whatever the number of charts that show it.
final _whole = Expando<Shown>();

/// The part of [audit] from [from] to [to].
Shown partOf(Audit audit, DateTime? from, DateTime? to) {
  if (from == null && to == null) return _whole[audit] ??= _sumUp(audit);
  return _sumUp(audit, from, to);
}

Shown _sumUp(Audit audit, [DateTime? from, DateTime? to]) {
  final all = Series.of(
    from == null && to == null
        ? audit.readings
        : audit.readings.where(
            (r) =>
                (from == null || !r.time.isBefore(from)) &&
                (to == null || !r.time.isAfter(to)),
          ),
    rules: audit.rules,
    start: from,
    end: to,
  );
  if (all.isEmpty) return (series: all, summary: null, raw: null);
  DateTime when(int us) => DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true);
  // The last sample counts for its usual length, as in Audit.summary.
  final summary = from == null && to == null && all.stretches.length == 1
      ? audit.summary()
      : _ends(audit, from ?? when(all.start), to, when(all.end));
  // Only a number left out moves the mean: not a gap, a doubt, or an empty value.
  // One whose time goes back is in neither.
  bool moves(Fault f) =>
      f.leftOut &&
      f.reason != Reason.timeBackwards &&
      (f.value?.isFinite ?? false);
  if (summary == null || !all.faults.any(moves)) {
    return (series: all, summary: summary, raw: null);
  }
  // The same calculation, as if every value had been good: the two means differ
  // by the faults, and by nothing else.
  final raw = Summary.of(
    [
      for (final r in audit.readings)
        if (!r.reasons.contains(Reason.timeBackwards))
          Reading(
            time: r.time,
            value: (r.raw?.isFinite ?? false) ? r.raw : null,
          ),
    ],
    from: summary.from,
    to: summary.to,
    cadence: audit.rules.cadence,
    gap: audit.rules.gap,
    minCoverage: 0,
  );
  return (series: all, summary: summary, raw: raw.mean.value);
}

Summary? _ends(Audit audit, DateTime from, DateTime? to, DateTime last) {
  final end = to ?? last.add(audit.rules.cadence ?? const Duration(seconds: 1));
  return end.isAfter(from) ? audit.summary(from: from, to: end) : null;
}

/// What [gate] heard during the last [window].
Series liveSeries(LiveGate gate, Duration? window) {
  final readings = gate.readings, pending = gate.pending;
  final rules = gate.gate.rules;
  bool stray(Reading r) => r.reasons.contains(Reason.timeBackwards);

  // The present, on the clock of the sensor. A sample dated before it still has
  // to say whether it is a mistake, or a clock set again.
  DateTime? now;
  for (var i = readings.length; i > 0 && now == null; i--) {
    if (!stray(readings[i - 1])) now = readings[i - 1].time;
  }
  for (final (time, _) in pending) {
    if (now == null || !time.isBefore(now)) now = time;
  }
  if (now == null) return Series.of(const [], rules: rules);

  // Back from there, to [edge] or to the moment when the clock was set again.
  var first = readings.isEmpty ? pending.first.$1 : now;
  (int, {bool cut}) back(DateTime? edge) {
    var i = readings.length;
    for (; i > 0; i--) {
      final r = readings[i - 1];
      if (stray(r)) continue;
      if (r.time.isAfter(first)) break;
      if (edge != null && r.time.isBefore(edge)) return (i, cut: true);
      first = r.time;
    }
    return (i, cut: false);
  }

  var wide = window;
  if (wide == null) {
    var step = rules.cadence;
    if (step == null) {
      final count = readings.length - back(null).$1 + pending.length;
      step = count > 1 ? now.difference(first) ~/ (count - 1) : Duration.zero;
      first = readings.isEmpty ? pending.first.$1 : now;
    }
    wide = step * 240;
  }
  final last = gate.quietUntil ?? now;
  final edge = last.subtract(wide);
  var (i, :cut) = back(edge);
  var start = cut ? edge : first;
  var end = start.add(wide);
  if (i == 0 && !cut && gate.forgot) {
    // Its memory is shorter than the window: only what it knows is shown, not a
    // void that would look like a silence.
    i = readings.length - gate.keep;
    start = readings[i].time;
    end = last;
  }
  // The last value heard, however old: a silence starts there.
  if (i > 0 && i == readings.length) i--;
  // The whole of the fault that has already begun, to say how long it lasts.
  while (i > 0 &&
      i < readings.length &&
      readings[i].silence == null &&
      !readings[i].isGood &&
      _sameWhy(readings[i - 1], readings[i])) {
    i--;
  }
  return Series.of(
    readings.skip(i),
    rules: rules,
    pending: pending,
    start: start,
    end: end.isAfter(last) ? end : last,
    quietUntil: gate.quietUntil,
  );
}

bool _sameWhy(Reading a, Reading b) =>
    a.reasons.isNotEmpty &&
    b.reasons.isNotEmpty &&
    a.reasons.first == b.reasons.first;
