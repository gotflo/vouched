import 'package:flutter/material.dart';
import 'package:vouched/vouched.dart';

import 'style.dart';

/// How much two colors stand apart, from 1 to 21, as WCAG counts it.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

/// Makes [color] darker or lighter, just enough to stand out from [behind].
Color readable(Color color, Color behind, double least) {
  final toward = behind.computeLuminance() > 0.18 ? Colors.black : Colors.white;
  for (var k = 0; k < 20; k++) {
    final c = Color.lerp(color, toward, k / 20)!;
    if (contrast(c, behind) >= least) return c;
  }
  return toward;
}

/// Every choice made, from the style and the theme.
@immutable
final class Look {
  const Look._({
    required this.background,
    required this.behind,
    required this.text,
    required this.soft,
    required this.rule,
    required this.calm,
    required this.line,
    required this.shapes,
    required this.words,
    required this.base,
    required this.lineWidth,
    required this.trace,
    required this.marker,
    required this.band,
    required this.radius,
    required this.padding,
    required this.border,
  });

  /// Reads the theme, then the style of the theme, then [own].
  factory Look.of(BuildContext context, VouchedStyle? own) {
    final theme = Theme.of(context);
    final s = (theme.extension<VouchedStyle>() ?? const VouchedStyle()).merge(
      own,
    );
    final background = s.background ?? theme.colorScheme.surface;
    // Contrast is counted on what the eye sees, even through a clear card.
    final behind = Color.alphaBlend(
      background,
      theme.scaffoldBackgroundColor.withValues(alpha: 1),
    );
    final dark = behind.computeLuminance() <= 0.18;
    final fix = s.keepReadable ?? true;
    Color seen(Color c, double least) {
      final whole = Color.alphaBlend(c, behind);
      return fix ? readable(whole, behind, least) : whole;
    }

    final text = seen(s.text ?? theme.colorScheme.onSurface, 4.5);
    final faults = {
      Family.spike: s.spike ?? Color(dark ? 0xFFE8486A : 0xFFBE123C),
      Family.stuck: s.stuck ?? Color(dark ? 0xFFB98A1A : 0xFFB57A00),
      Family.gap: s.gap ?? Color(dark ? 0xFF8D86A8 : 0xFF6B6580),
      Family.placeholder:
          s.placeholder ?? Color(dark ? 0xFF1395B5 : 0xFF0086A8),
    };
    final plain = theme.textTheme.bodyMedium ?? const TextStyle();
    return Look._(
      background: background,
      behind: behind,
      text: text,
      soft: seen(Color.lerp(text, behind, 0.32)!, 4.5),
      rule: Color.lerp(behind, text, 0.13)!,
      calm: Color.lerp(behind, text, 0.05)!,
      line: seen(s.line ?? theme.colorScheme.primary, 3),
      shapes: {for (final e in faults.entries) e.key: seen(e.value, 3)},
      words: {for (final e in faults.entries) e.key: seen(e.value, 4.5)},
      base: plain.copyWith(
        color: text,
        fontFamily: s.fontFamily,
        fontSize: s.fontSize ?? 14,
        height: 1.4,
        letterSpacing: 0,
        fontWeight: FontWeight.w400,
      ),
      lineWidth: s.lineWidth ?? 2.4,
      trace: s.trace ?? VouchedTrace.line,
      marker: s.marker ?? VouchedMarker.circle,
      band: s.band ?? VouchedBand.filled,
      radius: s.radius ?? 18,
      padding: s.padding,
      border: s.border ?? true,
    );
  }

  /// The card, what the eye sees behind the words, the words, the quiet words,
  /// the thin lines, the panel, and the signal.
  final Color background, behind, text, soft, rule, calm, line;

  /// The colors of the faults, for shapes and for words.
  final Map<Family, Color> shapes, words;

  /// The text.
  final TextStyle base;

  /// See [VouchedStyle].
  final double lineWidth, radius;

  /// See [VouchedStyle].
  final VouchedTrace trace;

  /// See [VouchedStyle].
  final VouchedMarker marker;

  /// See [VouchedStyle].
  final VouchedBand band;

  /// See [VouchedStyle].
  final EdgeInsets? padding;

  /// See [VouchedStyle].
  final bool border;

  /// The size of the text.
  double get size => base.fontSize!;

  /// Half the width of a mark.
  double get reach => 4.5 + lineWidth * 0.8;

  /// The names of the faults, and the titles.
  TextStyle get strong => base.copyWith(fontWeight: FontWeight.w600);

  /// The axes and the values.
  TextStyle get small => base.copyWith(
    color: soft,
    fontSize: size > 12 ? size - 1 : 11,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// The color of the shape of a fault.
  Color shapeOf(Reason? reason) => shapes[familyOf(reason)]!;

  /// The color of its name, a little stronger when it must be.
  Color wordOf(Reason? reason) => words[familyOf(reason)]!;

  /// What is written on [color].
  Color over(Color color) =>
      contrast(Colors.white, color) >= 4.5 ||
          contrast(Colors.white, color) >= contrast(Colors.black, color)
      ? Colors.white
      : Colors.black;

  List<Object?> get _all => [
    background, behind, text, soft, line, ...shapes.values, ...words.values, //
    base, lineWidth, trace, marker, band, radius, padding, border,
  ];

  @override
  bool operator ==(Object other) {
    if (other is! Look) return false;
    final a = _all, b = other._all;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_all);
}

/// Four colors for ten reasons: the name tells the rest.
enum Family {
  /// Wrong values.
  spike,

  /// Values that no longer move.
  stuck,

  /// Nothing, or a time that makes no sense.
  gap,

  /// Codes.
  placeholder,
}

/// The family of a reason. Null is a gap.
Family familyOf(Reason? reason) => switch (reason) {
  Reason.spike || Reason.outOfRange => Family.spike,
  Reason.stuck => Family.stuck,
  Reason.placeholder ||
  Reason.maybePlaceholder ||
  Reason.notFinite => Family.placeholder,
  _ => Family.gap,
};
