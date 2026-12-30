# vouched_chart

[![tests](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=tests)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![pub points](https://img.shields.io/pub/points/vouched_chart?label=pub%20points)](https://pub.dev/packages/vouched_chart/score)
[![pub](https://img.shields.io/pub/v/vouched_chart?label=pub&color=blue)](https://pub.dev/packages/vouched_chart)

A Flutter chart that shows what a sensor really measured.

Most charts draw a glitch, a frozen sensor and a `-999` like any other value, and
join the two sides of a gap with a line. This one names each fault and tells you
why. What is surely wrong is left out of the mean. What is only doubtful still
counts, and the chart says so.

It is a time series line chart for sensors and connected devices (Internet of
Things, IoT), live or on past data, for a monitoring dashboard for example. It
takes any number that comes with a time. The outlier and anomaly detection comes
from [`vouched`](https://pub.dev/packages/vouched), which learns from your data
what is normal.

[Lire en français](https://github.com/gotflo/vouched/blob/main/packages/vouched_chart/README.fr.md)

![Three simulated days of a greenhouse. A spike, a value stuck for 5.8 hours, a gap of 5.2 hours and a -999 code are named on the curve. The mean is 22.2 degrees, doubtful values included, the raw one 19.7.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/chart.png)

## Platforms

| | Android | iOS | macOS | Web | Linux | Windows |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| Supported | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Start

```shell
flutter pub add vouched_chart
```

```dart
import 'package:vouched_chart/vouched_chart.dart';

// Once, outside of build. Samples are (DateTime, double?).
final audit = Audit.of(samples, source: 'Greenhouse');

// Then, anywhere in your page.
VouchedChart(audit, unit: '°C')
```

There is nothing to set. The chart takes the colors and the font of your theme,
light or dark.

If your app uses `material_ui`, the Material package for Flutter 3.47 and later,
put its `MaterialUiCompatibilityBridge` around the chart. Without it, the chart
does not see your theme. This bridge is temporary, and Flutter marks it as
deprecated.

- Tap a fault, or use the arrow keys, to know why it is one. A tap elsewhere, or
  the mouse, reads a value and its time.
- Full mark: the value was left out of the mean. Hollow mark: it still counts.
- The scale follows the good values. A triangle marks a fault too far away to fit.

If your sensor is often wrong, `Audit.of(samples, leaveOut: LeaveOut.marked)`
keeps every fault out of the mean.

## With a real armband

Fourteen minutes of a real heart rate, from an optical armband. Three times it had no reading and
sent 0, for two minutes in all.

![A real heart rate over 14 minutes. Three stretches at 0 are named out of range on the curve, the longest one lasts 1.5 minutes. The mean is 64 bpm, the raw one 55.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/heart_rate.png)

A plain mean gives 55 bpm. The chart gives 64, and a chest strap worn at the same time gives 65
over the same seconds. You only have to say what is possible for a heart:

```dart
Audit.of(samples, source: 'Heart rate', min: 20, max: 250)
```

The recording and the code are in the [example of vouched](https://github.com/gotflo/vouched/blob/main/packages/vouched/example/heart_rate.dart).

## Live

```dart
final gate = LiveGate(gate: Gate(min: 20, max: 250)); // one per sensor
gate.follow(sensor); // a Stream<Sample>, or gate.add(time, value)

VouchedChart.live(gate, unit: 'bpm', window: const Duration(minutes: 2))
```

The first 60 samples are paler: the gate is still learning. The last three are
dashed: a spike only shows once the signal has come back. Call `gate.dispose()`
in the `dispose` of your page.

Three settings of `LiveGate` are worth knowing:

- `silentAfter`: a sensor that stops then shows as a gap that grows. Without it,
  the chart waits.
- `keep`: how many readings are remembered, 20,000 by default. The window cannot
  look further back.
- `follow(sensor, onError: ...)`: an error of the stream comes to you. The chart
  goes on with what follows.

## Make it yours

```dart
VouchedChart(
  audit,
  labels: const VouchedLabels.en(spike: 'Glitch'),
  hide: const {VouchedPart.grid, VouchedPart.ribbon},
  style: const VouchedStyle(
    line: Colors.teal,
    trace: VouchedTrace.area,
    marker: VouchedMarker.diamond,
    band: VouchedBand.hatched,
  ),
)
```

| To change | Use |
|---|---|
| Colors of the signal, the text, the card and each fault | `VouchedStyle` |
| Font, size, line, corners, space around | `VouchedStyle` |
| Line, dots or area. Disc, diamond or square. Filled, hatched or outlined | `trace`, `marker`, `band` |
| The names of the faults | `VouchedLabels.en(spike: 'Glitch')` |
| Any other word | Extend `VouchedEnglish` or `VouchedFrench` |
| Another language | Extend `VouchedLabels` |
| What is shown | `hide` |
| The part of the series in view, with its own mean | `from`, `to` |
| What happens when a fault is chosen | `onSelected` |

The words are in English. `VouchedLabels.fr()` puts them in French.

To give the same look to every chart, put the style in your theme:
`ThemeData(extensions: const [VouchedStyle(line: Colors.teal)])`. With
`material_ui`, the theme cannot carry it: give the same `style` to each chart.

A color too close to the background is made a little stronger, just enough to be
read. `keepReadable: false` turns that off.

## In a list

```dart
VouchedRibbon(audit, title: 'Greenhouse', unit: '°C')
```

One thin band for a whole signal, with the share of good values and the mean.
`VouchedRibbon.live(gate)` follows a sensor and gives its last good value.

![The same chart on a phone in dark colors, with numbers and a list instead of names, and two ribbons.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/phone.png)

## For everyone

- When names do not fit, numbers and a list take over. Past nine faults, or when
  they are too close, the list counts them by kind, and each tap goes to the next
  one.
- A screen reader says how many faults of each kind there are, then goes through
  them one by one, with the reason for each. Tried with TalkBack, the
  screen reader of Android.
- The text follows the size set on the device, and nothing is animated when it
  asks for less motion.

## Known limits

- One signal per chart, and no zoom with two fingers: give `from` and `to`.
- A long series is prepared on the main thread. A million samples work, with a
  pause at the first display.
- The chart and the ribbon cannot stand directly inside an `IntrinsicHeight`, an
  `IntrinsicWidth` or an `AlertDialog`. A `Dialog` is fine.
- It takes 30 samples to learn what is normal. With fewer, it only refuses an
  empty or infinite value, a code you gave, a value outside your limits, or a
  time that goes back.
- It has not been tried on an iPhone yet.
- It says what `vouched` found, no more. A fault that looks like a normal value is
  not seen.

## License

BSD 3-Clause.
