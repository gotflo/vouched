// The pictures of the README. Every verdict and figure comes from a real run, on
// a simulated greenhouse and on two weeks of the river described in
// tool/field.dart. Run from this folder, with the path of Results, then open each
// page of build/pictures in a browser without a window:
//   msedge --headless --force-device-scale-factor=2 --window-size=1000,W
//     --screenshot=doc/images/NAME.png build/pictures/NAME.html
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:vouched/vouched.dart';

const _step = Duration(minutes: 5);
final _start = DateTime(2026, 5, 4);

/// Three days of a greenhouse, with one fault of each kind.
List<Sample> _greenhouse() {
  final chance = math.Random(5);
  final v = [
    for (var i = 0; i < 864; i++)
      21.5 -
          3.2 * math.cos(2 * math.pi * (i / 288 - 0.12)) +
          (chance.nextDouble() - 0.5) * 0.5,
  ];
  v[130] = 33.6;
  v.fillRange(330, 402, v[330]);
  v[420] = -999;
  return [
    for (var i = 0; i < v.length; i++)
      if (i < 610 || i >= 670)
        (_start.add(_step * i), double.parse(v[i].toStringAsFixed(1))),
  ];
}

String _page(int height, String style, String body) =>
    '''
<!doctype html><meta charset="utf-8"><style>
@font-face { font-family: P; src: url(../../../../google_fonts/Poppins-Regular.ttf); }
@font-face { font-family: P; font-weight: 600; src: url(../../../../google_fonts/Poppins-SemiBold.ttf); }
* { margin: 0; box-sizing: border-box; }
body { width: 1000px; height: ${height}px; overflow: hidden; font: 19px/1.4 P; }
$style</style>$body''';

class _Words {
  const _Words({
    required this.title,
    required this.note,
    required this.spike,
    required this.stuck,
    required this.code,
    required this.gap,
    required this.day,
    required this.all,
    required this.kept,
    required this.number,
  });
  final String title, note, spike, stuck, code, gap, day, all, kept;
  final String Function(double) number;
}

final _english = _Words(
  title: 'What these readings are worth',
  note: 'Temperature of a greenhouse, simulated signal',
  spike: 'Spike',
  stuck: 'Stuck value',
  code: 'Placeholder code',
  gap: 'Gap',
  day: 'Day',
  all: 'Mean, no check',
  kept: 'Mean, checked',
  number: (v) => v.toStringAsFixed(1),
);

final _french = _Words(
  title: 'Ce que valent ces mesures',
  note: 'Température d\'une serre, signal simulé',
  spike: 'Saut',
  stuck: 'Valeur figée',
  code: 'Code de panne',
  gap: 'Trou',
  day: 'Jour',
  all: 'Moyenne brute',
  kept: 'Moyenne vérifiée',
  number: (v) => v.toStringAsFixed(1).replaceAll('.', ','),
);

String _chart(Audit audit, List<Sample> samples, _Words w) {
  const left = 62.0, right = 960.0, top = 190.0, bottom = 500.0;
  const low = 14.0, high = 35.0;
  double x(DateTime t) =>
      left +
      (right - left) *
          t.difference(_start).inSeconds /
          (3 * Duration.secondsPerDay);
  double y(double v) => bottom - (bottom - top) * (v - low) / (high - low);
  String f(double v) => v.toStringAsFixed(1);

  final b = StringBuffer();
  void text(
    double at,
    double line,
    String s,
    String kind, [
    String a = 'middle',
  ]) => b.write(
    '<text x="${f(at)}" y="${f(line)}" class="$kind" text-anchor="$a">$s</text>',
  );

  for (final v in [15.0, 20.0, 25.0, 30.0]) {
    b.write('<path class="grid" d="M$left ${f(y(v))}H$right"/>');
    text(left - 12, y(v) + 6, '${v.toInt()}°', 'axis', 'end');
  }
  for (var d = 0; d < 3; d++) {
    text(
      x(_start.add(Duration(hours: 24 * d + 12))),
      bottom + 34,
      '${w.day} ${d + 1}',
      'axis',
    );
  }

  // A band for what lasts, under the line, with its name above.
  for (final e in audit.episodes) {
    if (!e.isGap && e.reason != Reason.stuck) continue;
    final kind = e.isGap ? 'gap' : 'stuck';
    b.write(
      '<rect class="$kind" x="${f(x(e.from))}" y="$top" '
      'width="${f(x(e.to) - x(e.from))}" height="${bottom - top}" rx="6"/>',
    );
    final middle = (x(e.from) + x(e.to)) / 2;
    text(middle, top - 36, e.isGap ? w.gap : w.stuck, 'name $kind');
    text(middle, top - 12, '${(e.length.inMinutes / 60).round()} h', 'axis');
  }

  // The line, broken wherever a value is refused or missing.
  var pen = false;
  final line = StringBuffer(), frozen = StringBuffer();
  var stuckPen = false;
  DateTime? last;
  for (final r in audit.readings) {
    final cut = last != null && r.time.difference(last) > _step * 2;
    last = r.time;
    final at = '${f(x(r.time))} ${f(y(r.raw ?? 0))}';
    if (r.isGood) {
      line.write('${pen && !cut ? 'L' : 'M'}$at');
    } else if (r.reasons.contains(Reason.stuck)) {
      frozen.write('${stuckPen ? 'L' : 'M'}$at');
      stuckPen = true;
    }
    pen = r.isGood;
  }
  b
    ..write('<path class="line" d="$line"/>')
    ..write('<path class="frozen" d="$frozen"/>');

  for (final r in audit.readings) {
    if (r.reasons.contains(Reason.spike)) {
      b.write(
        '<circle class="bad" cx="${f(x(r.time))}" cy="${f(y(r.raw!))}" r="7"/>',
      );
      text(x(r.time) + 18, y(r.raw!) + 1, w.spike, 'name bad', 'start');
      text(
        x(r.time) + 18,
        y(r.raw!) + 25,
        '${w.number(r.raw!)}°',
        'axis',
        'start',
      );
    } else if (r.reasons.contains(Reason.placeholder)) {
      // Far below the frame: it sits on the edge, with its value written.
      b.write('<circle class="bad" cx="${f(x(r.time))}" cy="$bottom" r="7"/>');
      text(x(r.time) + 18, bottom - 25, w.code, 'name bad', 'start');
      text(x(r.time) + 18, bottom + 6, '${r.raw!.toInt()}', 'axis', 'start');
    }
  }

  final heard = [for (final (_, v) in samples) v!];
  final all = heard.reduce((a, b) => a + b) / heard.length;
  final kept = audit.summary().mean.value!;
  return _page(
    560,
    '''
body { background: #fff; color: #1b1330; }
h1 { position: absolute; left: 40px; top: 30px; font: 600 31px/1.2 P; }
p { position: absolute; left: 40px; top: 74px; color: #5d5675; }
dl { position: absolute; right: 40px; top: 28px; display: flex; gap: 34px; text-align: right; }
dt { color: #5d5675; font-size: 17px; }
dd { font: 600 31px/1.2 P; }
.no { color: #a23e36; } .yes { color: #6d28d9; }
svg { position: absolute; inset: 0; font: 17px P; }
.grid { stroke: #e9e5f3; } .axis { fill: #5d5675; }
.name { font-weight: 600; font-size: 19px; }
.line { fill: none; stroke: #7c3aed; stroke-width: 2.6; stroke-linejoin: round; }
.frozen { fill: none; stroke: #8f6215; stroke-width: 3; }
rect.stuck { fill: #f8efdc; } text.stuck { fill: #7a5310; }
rect.gap { fill: #efedf5; } text.gap { fill: #4a4362; }
circle.bad { fill: #a23e36; stroke: #fff; stroke-width: 2; } text.bad { fill: #a23e36; }''',
    '<h1>${w.title}</h1><p>${w.note}</p>'
        '<dl><div><dt>${w.all}</dt><dd class="no">${w.number(all)}°</dd></div>'
        '<div><dt>${w.kept}</dt><dd class="yes">${w.number(kept)}°</dd></div></dl>'
        '<svg width="1000" height="560">$b</svg>',
  );
}

/// Two weeks of conductivity where technicians replaced two values, 7.77 and 11.6,
/// and nothing else.
List<Sample> _river(String results) {
  final from = DateTime.utc(2023, 12, 27), to = DateTime.utc(2024, 1, 10);
  final samples = <Sample>[];
  for (final year in [2023, 2024]) {
    final file = Directory(
      '$results/SpCond_LR_WaterLab_AA_$year',
    ).listSync().whereType<File>().firstWhere((f) => f.path.contains('File_2'));
    final lines = file
        .readAsLinesSync(encoding: latin1)
        .skipWhile((l) => !l.contains('QC0'))
        .skip(1);
    for (final l in lines) {
      final c = l.split(',');
      final t = DateTime.parse('${c[0]}Z');
      if (t.isBefore(from) || !t.isBefore(to)) continue;
      samples.add((t, double.tryParse(c[1])));
    }
  }
  return samples;
}

typedef _RiverWords = ({
  String title,
  String note,
  String all,
  String kept,
  String spike,
  String both,
  List<String> days,
  String Function(double) number,
});

String _riverChart(Audit audit, _RiverWords w) {
  const left = 62.0, right = 960.0, top = 128.0, bottom = 300.0, high = 420.0;
  final start = audit[0].time;
  double x(DateTime t) =>
      left +
      (right - left) *
          t.difference(start).inMinutes /
          (14 * Duration.minutesPerDay);
  double y(double v) => bottom - (bottom - top) * v / high;
  String f(double v) => v.toStringAsFixed(1);

  final b = StringBuffer();
  void text(double at, double line, String s, String kind, String a) => b.write(
    '<text x="${f(at)}" y="${f(line)}" class="$kind" text-anchor="$a">$s</text>',
  );
  for (final v in [0.0, 200.0, 400.0]) {
    b.write('<path class="grid" d="M$left ${f(y(v))}H$right"/>');
    text(left - 12, y(v) + 6, '${v.toInt()}', 'axis', 'end');
  }
  for (final (i, d) in w.days.indexed) {
    final at = x(start.add(Duration(days: 1 + 4 * i)));
    text(at, bottom + 34, d, 'axis', 'middle');
  }
  final line = StringBuffer();
  var pen = false;
  for (final r in audit.readings) {
    if (r.isGood) {
      line.write('${pen ? 'L' : 'M'}${f(x(r.time))} ${f(y(r.raw!))}');
    }
    pen = r.isGood;
  }
  b.write('<path class="line" d="$line"/>');
  final out = [
    for (final r in audit.readings)
      if (!r.isGood) r,
  ];
  for (final r in out) {
    b.write(
      '<circle class="bad" cx="${f(x(r.time))}" cy="${f(y(r.raw!))}" r="7"/>',
    );
  }
  final near = x(out.first.time) - 18;
  text(near, y(85), w.spike, 'name bad', 'end');
  final values = [for (final r in out) w.number(r.raw!)];
  text(near, y(24), values.join(w.both), 'axis', 'end');

  final change = audit.impact();
  final all = change.before.min.value!, kept = change.after.min.value!;
  return _page(
    355,
    '''
body { background: #fff; color: #1b1330; }
h1 { position: absolute; left: 40px; top: 24px; font: 600 28px/1.2 P; }
p { position: absolute; left: 40px; top: 64px; color: #5d5675; font-size: 17px; }
dl { position: absolute; right: 40px; top: 24px; display: flex; gap: 34px; text-align: right; }
dt { color: #5d5675; font-size: 17px; }
dd { font: 600 31px/1.2 P; }
.no { color: #a23e36; } .yes { color: #6d28d9; }
svg { position: absolute; inset: 0; font: 17px P; }
.grid { stroke: #e9e5f3; } .axis { fill: #5d5675; }
.name { font-weight: 600; font-size: 19px; }
.line { fill: none; stroke: #7c3aed; stroke-width: 2.6; stroke-linejoin: round; }
circle.bad { fill: #a23e36; stroke: #fff; stroke-width: 2; } text.bad { fill: #a23e36; }''',
    '<h1>${w.title}</h1><p>${w.note}</p>'
        '<dl><div><dt>${w.all}</dt><dd class="no">${w.number(all)}</dd></div>'
        '<div><dt>${w.kept}</dt><dd class="yes">${w.number(kept)}</dd></div></dl>'
        '<svg width="1000" height="355">$b</svg>',
  );
}

Future<void> main(List<String> args) async {
  final folder = Directory('build/pictures')..createSync(recursive: true);
  final samples = _greenhouse();
  final audit = Audit.of(samples);
  File(
    '${folder.path}/signal.html',
  ).writeAsStringSync(_chart(audit, samples, _english));
  File(
    '${folder.path}/signal_fr.html',
  ).writeAsStringSync(_chart(audit, samples, _french));

  if (args case [final results]) {
    final river = Audit.of(_river(results));
    const note = 'Kahrizi, Horsburgh, 2026, CC BY 4.0';
    File('${folder.path}/river.html').writeAsStringSync(
      _riverChart(river, (
        title: 'Two real weeks in a river',
        note: 'Conductivity of the water, µS/cm. $note',
        all: 'Lowest, no check',
        kept: 'Lowest, checked',
        spike: 'Spike, 2 values',
        both: ' and ',
        days: ['Dec 28', 'Jan 1', 'Jan 5', 'Jan 9'],
        number: (v) => v.toStringAsFixed(v < 100 ? 1 : 0),
      )),
    );
    File('${folder.path}/river_fr.html').writeAsStringSync(
      _riverChart(river, (
        title: 'Deux vraies semaines dans une rivière',
        note: 'Conductivité de l\'eau, µS/cm. $note',
        all: 'Minimum brut',
        kept: 'Minimum vérifié',
        spike: 'Saut, 2 valeurs',
        both: ' et ',
        days: ['28 déc.', '1er janv.', '5 janv.', '9 janv.'],
        number: (v) => v.toStringAsFixed(v < 100 ? 1 : 0).replaceAll('.', ','),
      )),
    );
  }

  final csv = File('${folder.path}/greenhouse.csv')
    ..writeAsStringSync(
      [
        'time,temperature',
        for (final (t, v) in samples)
          '${t.toIso8601String().substring(0, 19)},$v',
      ].join('\n'),
    );
  final run = await Process.run(Platform.resolvedExecutable, [
    'run',
    'bin/vouched.dart',
    csv.path,
  ]);
  final said = const HtmlEscape().convert('${run.stdout}'.trim());
  final shown = said.replaceAllMapped(
    RegExp(
      '^(Found|Without what was left out|Look here first.*|'
      r'What it can see here|Settings|Where|temperature)$',
      multiLine: true,
    ),
    (m) => '<b>${m[0]}</b>',
  );
  // A line too long for the page goes on under its own text.
  final lines = [
    for (final l in LineSplitter.split(shown))
      l.isEmpty
          ? '<br>'
          : '<div${l.startsWith(' ') ? ' class="in"' : ''}>${l.trim()}</div>',
  ];
  final page = _page(
    // Down to the settings, which nobody needs to see here.
    815,
    '''
body { background: #17102a; color: #e9e4f7; padding: 34px 40px; font: 17px/1.45 "Cascadia Mono", Consolas, monospace; }
.in { padding-left: 5ch; text-indent: -3ch; }
b { color: #c4b0ff; } i { color: #5fd6ea; font-style: normal; }''',
    '<div><i>vouched greenhouse.csv</i></div><br>${lines.join()}',
  );
  File('${folder.path}/report.html').writeAsStringSync(page);
  stdout.write(run.stdout);
}
