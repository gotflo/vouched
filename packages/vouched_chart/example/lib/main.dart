import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vouched_chart/vouched_chart.dart';

void main() => runApp(const Example());

/// Two simulated sensors in three views: after the fact, live, and in one band.
class Example extends StatefulWidget {
  /// The whole page.
  const Example({super.key});

  @override
  State<Example> createState() => _ExampleState();
}

class _ExampleState extends State<Example> {
  // Judge a series once, outside of build.
  final _greenhouse = Audit.of(greenhouse(), source: 'Greenhouse');

  // A live gate keeps its memory: create it once, and dispose of it.
  final _pulse = LiveGate(
    gate: Gate(source: 'Heart rate', min: 20, max: 250),
    silentAfter: const Duration(seconds: 3),
  );

  var _french = false, _dark = false;

  @override
  void initState() {
    super.initState();
    _pulse.follow(pulse());
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = _french
        ? const VouchedLabels.fr()
        : const VouchedLabels.en();
    return MaterialApp(
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: _dark ? Brightness.dark : Brightness.light,
        // One style for every chart of the application.
        extensions: const [VouchedStyle(marker: VouchedMarker.diamond)],
      ),
      home: Scaffold(
        appBar: AppBar(
          title: Text(_french ? 'Capteurs simulés' : 'Simulated sensors'),
          actions: [
            TextButton(
              onPressed: () => setState(() => _french = !_french),
              child: Text(_french ? 'English' : 'Français'),
            ),
            IconButton(
              tooltip: _french ? 'Clair ou sombre' : 'Light or dark',
              onPressed: () => setState(() => _dark = !_dark),
              icon: const Icon(Icons.contrast),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            VouchedChart(
              _greenhouse,
              title: _french ? 'Serre' : null,
              unit: '°C',
              labels: labels,
            ),
            const SizedBox(height: 12),
            VouchedChart.live(
              _pulse,
              title: _french ? 'Pouls' : null,
              unit: 'bpm',
              labels: labels,
              height: 260,
              // This chart only: it wins over the style of the theme.
              style: const VouchedStyle(trace: VouchedTrace.area),
            ),
            const SizedBox(height: 12),
            VouchedRibbon(
              _greenhouse,
              title: _french ? 'Serre, en une bande' : 'Greenhouse, in a band',
              unit: '°C',
              labels: labels,
            ),
          ],
        ),
      ),
    );
  }
}

/// Three days, one value every 10 minutes. A spike, six hours stuck, five hours
/// of silence, and the code of an unplugged probe.
List<Sample> greenhouse() {
  final noise = math.Random(5);
  final start = DateTime(2026, 5, 4);
  final degrees = [
    for (var i = 0; i < 432; i++)
      (219 -
                  40 * math.cos(i / 144 * 2 * math.pi) +
                  (noise.nextDouble() - 0.5) * 6)
              .round() /
          10,
  ];
  return [
    for (var i = 0; i < 432; i++)
      if (i < 300 || i >= 330)
        (
          start.add(Duration(minutes: 10 * i)),
          switch (i) {
            96 => 34.6,
            >= 230 && < 266 => 25.0,
            390 => -999.0,
            _ => degrees[i],
          },
        ),
  ];
}

/// A pulse that rises and falls, five values a second. Now and then the sensor
/// slips, freezes, or stops for a while.
Stream<Sample> pulse() async* {
  final noise = math.Random(2);
  final start = DateTime.now();
  var frozen = 0.0;
  for (var i = 0; ; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final part = i % 400;
    if (part >= 330 && part < 360) continue;
    final beat = (95 + 25 * math.sin(i / 60) + 3 * noise.nextDouble())
        .roundToDouble();
    if (part == 220) frozen = beat;
    final value = switch (part) {
      150 => 214.0,
      >= 220 && < 260 => frozen,
      _ => beat,
    };
    yield (start.add(Duration(milliseconds: 200 * i)), value);
  }
}
