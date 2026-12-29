import 'dart:ui' show lerpDouble;

import 'material.dart';

/// How the signal is drawn.
enum VouchedTrace {
  /// A line.
  line,

  /// One dot per sample.
  dots,

  /// A line over a light fill.
  area,
}

/// The mark on a fault that lasts one sample or so.
enum VouchedMarker {
  /// A disc.
  circle,

  /// A square standing on its corner.
  diamond,

  /// A square.
  square,
}

/// How a fault that lasts is shown.
enum VouchedBand {
  /// A light fill.
  filled,

  /// Slanted lines, which survive a black and white print.
  hatched,

  /// Only the edge.
  outlined,
}

/// A part of the chart that can be hidden.
enum VouchedPart {
  /// The number at the top, and the words above it.
  mean,

  /// The horizontal lines.
  grid,

  /// The values on the left and the times below.
  axes,

  /// The names of the faults, on the curve or in a list.
  labels,

  /// The band under the curve that sums up the whole signal.
  ribbon,

  /// The panel that explains the selected fault, and the pointer.
  details,
}

/// The look of the chart. Whatever you leave out comes from your theme, or keeps
/// its usual value.
///
/// Give it to one chart, or to all of them at once:
///
/// ```dart
/// ThemeData(extensions: const [VouchedStyle(line: Colors.teal)])
/// ```
///
/// In an app that uses `material_ui`, the theme cannot carry it: give it to each
/// chart.
@immutable
class VouchedStyle extends ThemeExtension<VouchedStyle> {
  /// Sets what you want to change.
  const VouchedStyle({
    this.background,
    this.text,
    this.line,
    this.spike,
    this.stuck,
    this.gap,
    this.placeholder,
    this.keepReadable,
    this.fontFamily,
    this.fontSize,
    this.lineWidth,
    this.trace,
    this.marker,
    this.band,
    this.radius,
    this.padding,
    this.border,
  });

  /// Behind everything. Transparent is fine: the contrast is then checked
  /// against the `scaffoldBackgroundColor` of your theme.
  final Color? background;

  /// The words and the numbers.
  final Color? text;

  /// The signal.
  final Color? line;

  /// Spikes, and values out of range.
  final Color? spike;

  /// Stuck values.
  final Color? stuck;

  /// Gaps, missing values, and times that make no sense.
  final Color? gap;

  /// Codes that mean "nothing", and infinite values.
  final Color? placeholder;

  /// Whether a color too close to the background is made a little stronger,
  /// just enough to be read. On unless you say no.
  final bool? keepReadable;

  /// The font. It must be part of your application.
  final String? fontFamily;

  /// The size of the text, 14 by default. It follows the setting of the phone.
  final double? fontSize;

  /// The width of the line, 2.4 by default.
  final double? lineWidth;

  /// How the signal is drawn.
  final VouchedTrace? trace;

  /// The mark on a short fault.
  final VouchedMarker? marker;

  /// The look of a long fault.
  final VouchedBand? band;

  /// The corners of the card, 18 by default.
  final double? radius;

  /// The space around the content.
  final EdgeInsets? padding;

  /// Whether a thin line surrounds the card. On unless you say no.
  final bool? border;

  /// This style, with what [other] sets on top.
  VouchedStyle merge(VouchedStyle? other) => other == null
      ? this
      : copyWith(
          background: other.background,
          text: other.text,
          line: other.line,
          spike: other.spike,
          stuck: other.stuck,
          gap: other.gap,
          placeholder: other.placeholder,
          keepReadable: other.keepReadable,
          fontFamily: other.fontFamily,
          fontSize: other.fontSize,
          lineWidth: other.lineWidth,
          trace: other.trace,
          marker: other.marker,
          band: other.band,
          radius: other.radius,
          padding: other.padding,
          border: other.border,
        );

  @override
  VouchedStyle copyWith({
    Color? background,
    Color? text,
    Color? line,
    Color? spike,
    Color? stuck,
    Color? gap,
    Color? placeholder,
    bool? keepReadable,
    String? fontFamily,
    double? fontSize,
    double? lineWidth,
    VouchedTrace? trace,
    VouchedMarker? marker,
    VouchedBand? band,
    double? radius,
    EdgeInsets? padding,
    bool? border,
  }) => VouchedStyle(
    background: background ?? this.background,
    text: text ?? this.text,
    line: line ?? this.line,
    spike: spike ?? this.spike,
    stuck: stuck ?? this.stuck,
    gap: gap ?? this.gap,
    placeholder: placeholder ?? this.placeholder,
    keepReadable: keepReadable ?? this.keepReadable,
    fontFamily: fontFamily ?? this.fontFamily,
    fontSize: fontSize ?? this.fontSize,
    lineWidth: lineWidth ?? this.lineWidth,
    trace: trace ?? this.trace,
    marker: marker ?? this.marker,
    band: band ?? this.band,
    radius: radius ?? this.radius,
    padding: padding ?? this.padding,
    border: border ?? this.border,
  );

  @override
  VouchedStyle lerp(VouchedStyle? other, double t) {
    if (other == null) return this;
    final late = t < 0.5 ? this : other;
    return VouchedStyle(
      background: Color.lerp(background, other.background, t),
      text: Color.lerp(text, other.text, t),
      line: Color.lerp(line, other.line, t),
      spike: Color.lerp(spike, other.spike, t),
      stuck: Color.lerp(stuck, other.stuck, t),
      gap: Color.lerp(gap, other.gap, t),
      placeholder: Color.lerp(placeholder, other.placeholder, t),
      keepReadable: late.keepReadable,
      fontFamily: late.fontFamily,
      fontSize: lerpDouble(fontSize, other.fontSize, t),
      lineWidth: lerpDouble(lineWidth, other.lineWidth, t),
      trace: late.trace,
      marker: late.marker,
      band: late.band,
      radius: lerpDouble(radius, other.radius, t),
      padding: EdgeInsets.lerp(padding, other.padding, t),
      border: late.border,
    );
  }

  List<Object?> get _all => [
    background, text, line, spike, stuck, gap, placeholder, keepReadable, //
    fontFamily, fontSize, lineWidth, trace, marker, band, radius, padding,
    border,
  ];

  @override
  bool operator ==(Object other) {
    if (other is! VouchedStyle) return false;
    final a = _all, b = other._all;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_all);
}
