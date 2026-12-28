import 'package:flutter/widgets.dart';

/// Measures and draws words, and remembers them: a chart that moves writes the
/// same ones at each frame.
final class Lettering {
  /// Which way the words are read.
  TextDirection direction = TextDirection.ltr;

  final _known = <(String, TextStyle, bool, TextDirection), TextPainter>{};
  final _used = <TextPainter>{};

  /// The words, measured. With [halo], only their outline in that color.
  TextPainter of(String text, TextStyle style, {Color? halo}) {
    final key = (
      text,
      halo == null ? style : style.copyWith(color: halo),
      halo != null,
      direction,
    );
    final p = _known[key] ??= TextPainter(
      text: TextSpan(
        text: text,
        style: halo == null ? style : _outlined(style, halo),
      ),
      textDirection: direction,
      maxLines: 1,
    )..layout();
    _used.add(p);
    return p;
  }

  /// To call before a drawing, never during one: what it asks for from here on
  /// is what is on the screen.
  void begin() => _used.clear();

  /// To call once a drawing is ready: past 600 words, those that it did not ask
  /// for go away.
  void tidy() {
    if (_known.length <= 600) return;
    _known.removeWhere((_, p) {
      if (_used.contains(p)) return false;
      p.dispose();
      return true;
    });
  }

  /// A color and an outline cannot live in one style: it is written again
  /// without the color.
  static TextStyle _outlined(TextStyle s, Color halo) => TextStyle(
    inherit: s.inherit,
    fontFamily: s.fontFamily,
    fontFamilyFallback: s.fontFamilyFallback,
    fontSize: s.fontSize,
    fontWeight: s.fontWeight,
    fontStyle: s.fontStyle,
    fontFeatures: s.fontFeatures,
    fontVariations: s.fontVariations,
    letterSpacing: s.letterSpacing,
    wordSpacing: s.wordSpacing,
    height: s.height,
    textBaseline: s.textBaseline,
    foreground: Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeJoin = StrokeJoin.round
      ..color = halo,
  );

  /// Starts again, when a font has just arrived for instance.
  void forget() {
    for (final p in _known.values) {
      p.dispose();
    }
    _known.clear();
    _used.clear();
  }
}
