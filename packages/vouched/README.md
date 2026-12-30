# vouched

[![tests](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=tests)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![pub points](https://img.shields.io/pub/points/vouched?label=pub%20points)](https://pub.dev/packages/vouched/score)
[![pub](https://img.shields.io/pub/v/vouched?label=pub&color=blue)](https://pub.dev/packages/vouched)

Catches bad sensor readings before they reach your averages, your charts and your alerts.

Sensors glitch, freeze, go silent, or write `-999` when someone unplugs them. One value like
that is enough to spoil an average, set a false record or trigger an alert for nothing.

`vouched` learns what is normal for each sensor from its own readings. It leaves out what is
surely wrong and keeps what is only doubtful, with a mark. Each time, it gives the reason.
There is usually nothing to set.

Use it for outlier detection, anomaly detection and quality control on time series from sensors
and connected devices (Internet of Things, IoT): temperature, humidity, pressure, air and water
quality, energy. Your code can take the readings from a file or a database, or live from
Bluetooth or MQTT. All `vouched` needs is each reading and its time.

[Lire en français](https://github.com/gotflo/vouched/blob/main/packages/vouched/README.fr.md)

![Three simulated days of a greenhouse: a spike, a value stuck for 6 hours, a gap of 5 hours and a -999 code, each one named. The mean is 20.3 degrees with no check, and 21.5 once checked.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/signal.png)

## What it changes

Here is a public file, the Air Quality set of the UCI Machine Learning Repository: about a
year in an Italian city, where a missing value is written -200. `vouched` was given the file,
with no option.

| Average over the year | The file as it is | With `vouched` | Codes left out by hand |
|---|---:|---:|---:|
| carbon monoxide, mg/m³ | -34.2 | 2.15 | 2.15 |
| temperature, °C | 9.8 | 18.3 | 18.3 |
| relative humidity, % | 39.5 | 49.2 | 49.2 |

It took -200 for a code in all 13 columns, left it out, and asked to confirm. The command and
its output are in [the results](https://github.com/gotflo/vouched/blob/main/packages/vouched/doc/results.md#air-quality).

## What it does for your app

| When your app | `vouched` |
|---|---|
| shows an average, a high or a low | leaves out what is surely wrong, says when the result rests on a doubt, and how much of the time was really measured |
| sends an alert | gives its verdict on a lone spike three readings later, so the alert can wait for it |
| draws a chart | gives each value a verdict, to show it or hide it, and the reason when it is marked |
| reads a sensor it knows nothing about | learns its rhythm, its noise and its resolution |
| stores files or sends them on | writes a quality flag next to each value |

It runs wherever Dart runs: a phone, a browser, a server. It has no dependencies and never
uses the network, so the readings stay where they are. On my computer, it checks about 400,000
readings per second on past data.

## Platforms

| | Android | iOS | macOS | Web | Linux | Windows |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| Supported | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Start

```shell
dart pub add vouched
```

```dart
import 'package:vouched/vouched.dart';

// samples: pairs (DateTime, double?) in the order they were read, null for a missing value
final audit = Audit.of(samples, source: 'thermometer');
print(audit.report());
```

```text
thermometer
100 samples over 2 h, 98% good
81.7% of the time was really measured

Found
  gap: 1, 21 min in all
  placeholder code: 1
  spike: 1, left out

Without what was left out
  mean: 20.4 instead of 19.1
  highest: 23.1 instead of 37.2
  lowest: 18 instead of -127

Look here first: what changes if the marked values are wrong
  2026-03-01T08:30:00.000Z  mean: 19.6 instead of 21.3, highest: 19.9 instead of 37.2

What it can see here
  a spike of 0.883 or more, 9 times out of 10
  two or three wrong values in a row, from 2.95
  a value stuck for 6 samples
  a gap of more than 2.5 min
  never a slow drift, nor a steady error
```

The rest of the report lists the settings. Each one says whether it was declared, learned
or off, and why. The samples are in
[the example](https://github.com/gotflo/vouched/blob/main/packages/vouched/example/vouched_example.dart).
With a CSV file, [one command](#on-a-file) does the same.

## In your code

**Each value has a verdict.** What is surely wrong is refused: its value is `null`, never
zero. What is only doubtful is suspect: it keeps its number, and counts in the mean, except a
repeated time. What the sensor said stays in `raw`.

```dart
final r = audit[30];
r.raw;     // 37.2
r.quality; // Quality.refused
r.reasons; // [Reason.spike]
```

You have the last word: `LeaveOut.marked` leaves out the doubtful values too, and
`LeaveOut.nothing` keeps every value but a known code, one outside your range, or a time that
goes back.

**The mean says what it stands on.** Each value counts for the time it covers, and a gap
counts for nothing. With less than half of the time measured, there is no mean. When doubtful
values hold more than a twentieth of it, or clearly move the mean, the mean is suspect too.

```dart
final s = audit.summary();
s.mean.value; // 20.44
s.coverage;   // 0.82
```

`audit.windows(const Duration(days: 1))` gives each day its mean, its highest and lowest
value, and the share of time measured.

**It says how small a fault it can see**, in the unit of your signal. So you know what a
clean report is worth.

```dart
audit.sight.spike; // 0.883: a spike of this size is seen 9 times out of 10
audit.sight.stuck; // 6 equal samples in a row
```

**Where to look first.** `audit.toReview()` gives the periods, usually days, whose mean,
highest or lowest value depends on a marked value. `audit.excursions` gives the stays far
from the usual level that are too long to be spikes: a sensor out of the water, or a real
event. Those values are kept, because one sensor alone cannot tell which.

**The same checks, live.** A gate learns as the values come in.

```dart
Gate(source: 'strap', min: 20, max: 250).bind(stream).listen(print);
```

Each verdict comes three readings late, since a spike only shows once the signal has come
back. Use one gate per sensor. With `flushAfter`, the last values come out even if the
sensor stops.

**Questions, when the data cannot tell.** `audit.rules.questions` holds what only you can
answer: is -200 a code from the manufacturer? Are these short peaks a fault, or a door that
opens? Add what you know with `copyWith`, and save the rules with `toJson`.

```dart
final rules = audit.rules.copyWith(
  max: 50,
  placeholders: {...audit.rules.placeholders, -200},
);
```

## On a file

```shell
dart pub global activate vouched
vouched data.csv
```

Without Dart, a container image does the same:

```shell
docker run --rm -v "${PWD}:/data:ro" ghcr.io/gotflo/vouched data.csv
```

To write a file with `--flags`, take `:ro` out. On Linux, add `--user "$(id -u)"` too.

![The report of the command on the same simulated greenhouse: what it found, where to look first, and what it can see.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/report.png)

The command finds the separator, the decimal sign and the time column by itself. If
03/04/2026 or 00:12 can be read two ways, it stops and names the option to add.

| Option | What it does |
|---|---|
| `--range 20:250` | The range that is physically possible |
| `--only sensor=A` | Reads only the lines where this column is exactly this word |
| `--nothing -200` | A value that means "nothing" for this sensor |
| `--leave-out marked` | Leaves out the doubtful values too |
| `--flags out.csv` | Writes each value with its flag and its reason in a new file. A refused value is left empty |
| `--json` | Prints the report for a program |
| `--good 95` | Exits with 1 under 95% of good values |

`vouched --help` lists the others. The quality flags are those of Quality Assurance/Quality
Control of Real-Time Oceanographic Data (QARTOD), the American manuals for ocean data:
1 good, 2 not checked, 3 suspect, 4 bad, 9 missing.

## Tried on real sensors

85 sensors in a river and in the soil of an orchard, 15.5 million readings. Then 154 sensors of
another river, 4.9 million readings, which I opened only once the rules were frozen. People had
marked the faults, and a healthy value stands away from all of them. `vouched` was compared with
two common filters: a limit of 3 standard deviations around the mean of the series, and
the Hampel filter, which compares each value with the median of its neighbours.

| | 3 standard deviations | Hampel filter | vouched |
|---|---:|---:|---:|
| faults of one value found, river | 3% | 69% | 67% |
| faults of one value found, orchard | 0% | 89% | 90% |
| faults of one value found, new river | 6% | 73% | 63% |
| healthy values marked, river | 0.46% | 2.25% | 0.29% |
| healthy values marked, orchard | 0.40% | 6.24% | 0.66% |
| healthy values marked, new river | 0.34% | 2.66% | 0.43% |

With nothing to set, it marks 6 to 9 times fewer healthy values than the Hampel filter with its
usual settings. It finds about as many faults in the first two sets, which helped to choose its
rules, and fewer in the new river. Tuned by hand on the first two, the Hampel filter does about
as well as `vouched` on all three. Live, `vouched` finds 66%, 85% and 59% of these faults.

What matters in the end is the result of the day: its mean, its highest and its lowest value.
Each day is compared with what it would be without the faults. It is wrong when one of the three
is off by more than a tenth of a usual day's range, or when half of its values are gone. Only faults of 1 to 3 values count here.

| Days with a wrong result | River | Orchard | New river |
|---|---:|---:|---:|
| no check | 484 | 385 | 4,832 |
| Hampel filter, usual settings | 1,280 | 4,359 | 4,674 |
| `vouched`, left alone | 410 | 386 | 4,741 |
| `vouched`, with `LeaveOut.marked` | 1,099 | 1,084 | 3,789 |
| `vouched`, once a person has corrected the days it lists | 62 | 82 | 952 |

Left alone, `vouched` leaves out only what is surely wrong, and touches less than 1 healthy day
in 500. That suits sensors whose faults are rare. The filter of
[SaQC](https://git.ufz.de/rdm-software/saqc), a Python package, does as well on the first two
sets once tuned by hand on them, and better in the new river.

**It asks when large spikes keep coming back on the same side.** Are they real, or is the
sensor often wrong, such as one that gets dirty? In the new river, it asked about 40 sensors
out of 154: all 18 turbidity probes were among them, and no thermometer. Answer "often wrong"
for these 40 alone, with `LeaveOut.marked`, and 3,860 wrong days are left instead of 4,741. I
counted this afterwards. Only someone who knows the sensor can answer: on the older sets, the
same answer would have added 145 wrong days.

**A list to check.** `toReview()` lists the days whose result may be wrong: 14 a year for one
river sensor, 19 in the orchard, 47 in the new river. The last line of the table supposes a
person who makes no mistake. With the list of the Hampel filter tuned by hand, 94, 73 and 889
wrong days would be left.

**It finds the codes.** In the river, 8,630 readings were 7999, and people
had marked every one. `vouched` took them all for a code. In the six sets it was tried on,
it took nothing else for a code, except the -200 above. A real value that always comes back the
same, far from the others, can still be taken for one: it is left out, and `vouched` asks.

![Two weeks of the conductivity of the river. Two values fall to 7.8 and 11.6 microsiemens per centimetre among values near 390. The lowest value is 7.8 with no check, and 380 once checked.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/river.png)

In these two weeks, technicians had corrected two values. `vouched` marks the same two and
no other.

**Tell it what is possible, and the 0 of a lost signal stays out of the mean.** Here are 14 minutes
of a real heart rate, from an optical armband. Three times it had no reading and sent 0, for two
minutes in all. A plain mean gives 54.9 bpm. With `min: 20, max: 250`, `vouched` gives 63.8, and a
chest strap worn at the same time gives 64.8 over the same seconds. With nothing set, `vouched`
keeps the zeros and asks what they mean.

![A real heart rate over 14 minutes. Three stretches at 0 are named out of range on the curve, the longest one lasts 1.5 minutes. The mean is 64 bpm, the raw one 55.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/heart_rate.png)

The picture is drawn by [vouched_chart](https://pub.dev/packages/vouched_chart), for Flutter. The recording and the code are in
[the example](https://github.com/gotflo/vouched/blob/main/packages/vouched/example/heart_rate.dart).

**It knows how far it sees.** For each signal, it announces the size of the spike it sees 9
times out of 10, or says that it does not look for spikes. I tested this
once on three public sets never used before, by adding spikes of that size: 90% to 91% were
seen, in 286 series. On the new river: 93%, in 153 series. Real faults are harder to see: 79%
of those at least that large were seen there.

[All the results](https://github.com/gotflo/vouched/blob/main/packages/vouched/doc/results.md)
are published, the good ones and the others, with their margins, the method and the source of
the data.

## How it decides

| Check | A value is marked when |
|---|---|
| Spike | it stands too far from the median of its 3 neighbours on each side (Hampel filter). The limit follows the noise of the signal |
| Spikes in a row | two or three values leave together, 4 times further than one alone would have to |
| Stuck | it repeats longer than chance allows, and 3 times longer than the longest usual run |
| Gap | nothing came for 2.5 usual intervals, or more if the rhythm is irregular |
| Placeholder | it is a known code such as -999, or an extreme value that keeps coming back from far away |
| Time | its time repeats or goes back |
| Range | it is outside what you declared |

**What is left out**, unless you choose otherwise: a known code or a value that looks like one,
a value outside your range, a time that goes back, and a spike that is surely wrong. Such a spike stands 5 times
beyond its limit, far from every value around it, comes back at once, and does not repeat
often. The rest stays in the results, marked.

For the first five checks, `methods` gives the source of the rule, or says that the figure is
my choice.

## Good to know

- It marks and explains. It does not smooth the signal or fill the gaps.
- On the new sets I tried, it marked up to 2% of the healthy values. Nearly all of them
  stay in the results, and `toReview()` shows the periods where it matters.
- Rare events of a single reading look like faults. If your sensor is there to see them, such
  as shocks, rain or a door that opens, use `LeaveOut.nothing`. Those that come back at least 3
  times, and more than once in 2,000 readings, are kept, and it asks.
- Five wrong values in a row or more are not seen as a spike, and of four, some are missed. When
  they go very far, `audit.excursions` lists them.
- One sensor alone cannot show a slow drift. Compare it with another one for that.
- It needs 30 readings to learn from a file, and 60 before it judges live.
- It has not been tried on an iPhone yet.
- It is not made for medical or safety decisions.

A sensor it reads badly? Open an issue with the report. A few lines of the file help too,
without names or places.

## License

BSD 3-Clause.
