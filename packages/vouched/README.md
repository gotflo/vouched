# vouched

Catches bad sensor readings before they reach your averages, your charts and your alerts.

Sensors glitch, freeze, go silent, or write `-999` when someone unplugs them. One value like
that is enough to spoil an average, set a false record or trigger an alert for nothing.

`vouched` learns what is normal for each sensor from its own readings. It marks what does
not fit, gives the reason, and works out the mean without those values. There is usually
nothing to set. It works on data you already have, or live in your app.

[Lire en français](https://github.com/gotflo/vouched/blob/main/packages/vouched/README.fr.md)

![Three simulated days of a greenhouse: a spike, a value stuck for 6 hours, a gap of 5 hours and a -999 code, each one named. The mean of everything is 20.3 degrees, the mean of good values 21.9.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/signal.png)

## What it changes

Here is a public file, the Air Quality set of the UCI Machine Learning Repository: about a
year in an Italian city, where a missing value is written -200. `vouched` was given the file,
with no option.

| Average over the year | The file as it is | With `vouched` | Codes left out by hand |
|---|---:|---:|---:|
| carbon monoxide, mg/m³ | -34.2 | 2.14 | 2.15 |
| temperature, °C | 9.8 | 18.3 | 18.3 |
| relative humidity, % | 39.5 | 49.2 | 49.2 |

It found the code in all 13 columns, and asked whether it was right. The command and its
output are in [the results](https://github.com/gotflo/vouched/blob/main/packages/vouched/doc/results.md#air-quality).

## What it does for your app

| When your app | `vouched` |
|---|---|
| shows an average or a record | works it out without what it marked, and says how much of the time was really measured |
| sends an alert | marks a lone spike three readings later, so the alert can wait for the verdict |
| draws a chart | gives each value a verdict, to show it or hide it, and the reason when it is marked |
| reads a sensor it knows nothing about | learns its rhythm, its noise and its resolution |
| stores files or sends them on | writes a quality flag next to each value |

It runs wherever Dart runs: a phone, a browser, a server. It has no dependency and never
uses the network, so the readings stay where they are. On my computer, an audit checks about
half a million readings per second.

## Start

```dart
import 'package:vouched/vouched.dart';

final audit = Audit.of(samples, source: 'thermometer'); // (DateTime, double?)
print(audit.report());
```

```text
thermometer
100 samples over 2 h, 98% good
81.7% of the time was really measured

Found
  gap: 1, 21 min in all
  placeholder code: 1
  spike: 1

Without what was found
  mean: 20.4 instead of 19.1
  highest: 23.1 instead of 37.2
  lowest: 18 instead of -127

Look here first
  2026-03-01T08:30:00.000Z  mean: 19.6 instead of 21.3, highest: 19.9 instead of 37.2

What it can see here
  a spike of 0.883 or more, 9 times out of 10
  two or three wrong values in a row, from 2.95
  a value stuck for 6 samples
  a gap of more than 2.5 min
  never a slow drift, nor a steady error
```

The rest of the report lists the settings. Each one says whether it was declared, learned
or left off, and why.

## In your code

**Each value has a verdict.** A refused value is `null`, never zero. A suspect one keeps its
number, and stays out of the mean. What the sensor said stays in `raw`.

```dart
final r = audit[30];
r.raw;     // 37.2
r.quality; // Quality.suspect
r.reasons; // [Reason.spike]
```

**The mean says what it stands on.** Each value counts for the time it covers, and a gap
counts for nothing. With less than half of the time measured, there is no mean.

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
event. Those values are kept, because
one sensor alone cannot tell which.

**The same checks, live.** A gate learns as the values come in.

```dart
stream.transform(Gate(source: 'strap', min: 20, max: 250)).listen(print);
```

Each verdict comes three readings late, since a spike only shows once the signal has come
back. Use one gate per sensor. With `flushAfter`, the last values come out even if the
sensor stops.

**Questions, when the data cannot tell.** `audit.rules.questions` holds what only you can
answer: is -200 a code from the manufacturer? Was the clock set? Add what you know with
`copyWith`, and save the rules with `toJson`.

```dart
final rules = audit.rules.copyWith(min: -20, max: 50);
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

To write a file with `--flags`, take `:ro` out.

![The report of the command on the same simulated greenhouse: what it found, where to look first, and what it can see.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/report.png)

The command finds the separator, the decimal sign and the column of time by itself. If
03/04/2026 or 00:12 can be read two ways, it stops and names the option to add.

| Option | What it does |
|---|---|
| `--range 20:250` | The range that is physically possible |
| `--only sensor=A` | Reads only the lines where this column says this word |
| `--nothing -200` | A value that means "nothing" for this sensor |
| `--flags out.csv` | Writes every value with its flag and its reason in a new file |
| `--json` | Prints the report for a program |
| `--good 95` | Exits with 1 under 95% of good values |

`vouched --help` lists the others. The flags follow QARTOD (Quality Assurance/Quality
Control of Real-Time Oceanographic Data), the American manuals for ocean data: 1 good,
2 not checked, 3 suspect, 4 bad, 9 missing.

## Tried on real sensors

85 sensors in a river and in the soil of an orchard, 15.5 million readings. People had
marked the faults by hand. `vouched` was compared with two common filters: a limit of 3
standard deviations around the mean of the series, and the Hampel filter, which compares
each value with the median of its neighbours.

| | 3 standard deviations | Hampel filter | vouched |
|---|---:|---:|---:|
| faults of one value found, river | 3% | 69% | 67% |
| faults of one value found, orchard | 0% | 89% | 90% |
| healthy values left out, river | 0.46% | 2.25% | 0.29% |
| healthy values left out, orchard | 0.40% | 6.24% | 0.66% |

It finds about as many faults as the Hampel filter with its usual settings, and leaves out 8
to 9 times fewer healthy values. Tuned by hand on these sensors, the Hampel filter does
about as well. `vouched` gets there with nothing to set. Live, it finds
66% of the faults of one value in the river, and 85% in the orchard.

What matters in the end is the result of the day: its mean, its highest and its lowest value.
On the days with a fault, it was off by more than a tenth of a usual day's range 63% of the
time in the river with no check. With `vouched`, it was off or missing 20% of the time. In
the orchard: 82%, then 35%.

**A short list to read.** `toReview()` gives 14 days a year for one river sensor, and 19 in the
orchard. If a person corrects those days without a mistake, the days left wrong by short
faults fall from 484 to 62 in the river, and from 385 to 82 in the orchard.

**It finds codes without making them up.** In the river, 8,630 readings were 7999, and people
had marked every one. `vouched` took them all for a code. In the five sets it was tried on,
it took nothing else for a code, except the -200 above.

![Two weeks of the conductivity of the river. Two values fall to 7.8 and 11.6 microsiemens per centimetre among values near 390. The lowest value is 7.8 with no check, and 380 once checked.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/river.png)

In these two weeks, technicians had corrected two values. `vouched` marks the same two and
no other.

**It knows how far it sees.** For each signal, it announces the size of the spike it sees 9
times out of 10, or says that it does not look for spikes. The river and the orchard had
helped to choose the rules, so I tested this once on three public sets never used before. I
added spikes of that size: 90% to 91% were seen, in 286 series.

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

`methods` gives the source of each rule, or says that the figure is my choice.

## Good to know

- It marks and explains. It does not smooth the signal or fill the gaps.
- On the new sets I tried, it left out up to 2% of the healthy values. They are not erased:
  they stay in `raw`, and `toReview()` shows the periods where it matters.
- Signals made of sharp peaks, such as rain or an electrocardiogram, are the hardest for it.
  Look at the list before you trust a highest value.
- Beyond three wrong values in a row, it no longer sees a spike. `audit.excursions` lists the
  largest of these stays.
- One sensor alone cannot show a slow drift. Compare it with another one for that.
- It needs 30 readings to learn from a file, and 60 before it judges live.
- It is not made for medical or safety decisions.

A sensor it reads badly? Open an issue with the report. A few lines of the file help too,
without names or places.

## Licence

BSD 3-Clause.
