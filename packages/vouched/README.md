# vouched

Sensor readings that say what they are worth.

A sensor glitches, freezes, falls silent, or writes `-999` when it is unplugged.
The average hides it all. `vouched` looks at the data, learns what is normal for
that sensor, then gives each value a verdict and a reason. There is nothing to
set.

It works with anything that measures over time: temperature, power, air quality,
vibration, heart rate, water level.

[Lire en français](https://github.com/gotflo/vouched/blob/main/packages/vouched/README.fr.md)

![Three simulated days of a greenhouse: a spike, a value stuck for 6 hours, a gap of 5 hours and a -999 code, each one named. The mean of everything is 20.3 degrees, the mean of good values 21.9.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/signal.png)

It was tried on 15.5 million real values, whose errors people had corrected by hand:
see [On real sensors](#on-real-sensors).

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
  mean: 20.6 instead of 19.3
  highest: 20.8 instead of 37.2
  lowest: 20.5 instead of -127

Settings
  range (off): not declared, and data alone cannot say what is physically possible
  placeholder (learned): -127 is a known code for "nothing", far from every other value
  cadence (learned): one sample every 60 s
  gap (learned): a gap starts beyond 2.5 min
  stuck (learned): the same value usually lasts 1 sample at most, so more than 5 is a stuck value
  spike (learned): 99% of samples stay within 1.35 deviations of their neighbours, so the limit is 3, and never less than 0.445 in the unit of the signal
```

Every setting says whether it was learned, given or left off, and why.

## What you get

**Each value, with its verdict.** A refused value is `null`, never zero, and
what the sensor said stays in `raw`.

```dart
final r = audit[30];
r.value;   // 37.2
r.quality; // Quality.suspect
r.reasons; // [Reason.spike]
```

**A mean that knows what it stands on.** Each value counts for the time it
covers, never for a gap. Below half of the window, there is no mean.

```dart
final s = audit.summary();
s.mean.value; // 20.65
s.coverage;   // 0.82
```

**What the faults would have changed.** The mean, the highest and the lowest value,
with every number the sensor gave and without what was found.

```dart
print(audit.impact());
// mean: 20.6 instead of 19.3
// highest: 20.8 instead of 37.2
// lowest: 20.5 instead of -127
```

**The same checks, live.** The gate learns on the way, and follows a signal that
changes. With the same rules, live and after the fact give the same verdicts. One
thing differs: a gate notices a stuck value once it has lasted, while an audit
marks it from the start.

```dart
stream.transform(Gate(source: 'strap', min: 20, max: 250)).listen(print);
```

A verdict comes three samples late: a spike only shows once the signal has come
back. If the sensor stops, `flushAfter` hands over the last ones. Use one gate per
sensor.

**A question when the data cannot tell.** `audit.rules.questions` holds what only
you can answer: is this lonely 0 a real zero, is this constant value a frozen
sensor, was the clock set?

**Rules you can keep.** Save what was learned, and add what only you know.

```dart
final rules = audit.rules.copyWith(min: -20, max: 50);
final json = jsonEncode(rules.toJson());
// Later: Gate.withRules(Rules.fromJson(jsonDecode(json)))
```

## The command

```shell
dart pub global activate vouched
vouched data.csv
```

Without Dart, a small container image does the same. It only sees the folder you
give it.

```shell
docker run --rm -v "$PWD:/data:ro" ghcr.io/gotflo/vouched data.csv
```

To write a file with `--flags`, leave `:ro` out and add `--user "$(id -u)"`.

![The report of the command on the same simulated greenhouse: what it found, what it learned, and where.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/report.png)

It finds the separator, the decimal comma, the thousands, the column of time and
its format on its own, then says on the first line what it understood and what it
left out. When 03/04/2026, 1.200 or 05:12 can be read two ways and nothing in the
file settles it, it stops and names the option to add.

| Option | What it does |
|---|---|
| `--range 20:250` | What is physically possible |
| `--time <title>` | The column of time, if it chose another one |
| `--day-first`, `--decimal ,`, `--clock mm:ss`, `--unit ms` | The answer to its questions |
| `--flags out.csv` | Every value, its flag and its reason |
| `--json` | The report, for a program |
| `--good 95` | Exit with 1 under 95% of good values, for a build |

`vouched --help` lists every option.

The flags are those of QARTOD, the reference for ocean data: 1 good, 2 not
checked, 3 suspect, 4 bad, 9 missing.

## How it decides

| Check | How the limit is learned |
|---|---|
| Spike | Distance from the median of 3 neighbours on each side, in robust deviations (Hampel, 1974; Pearson, 2002). If the signal slopes, the slope drawn by these neighbours is taken out first. The limit is 1.5 times what 99% of samples do, between 3 and 5. Fewer than 4 values between two silences are held against what came before: the longer the silence, the larger the jump must be. If sharp peaks are the signal, the check turns itself off and says so |
| Stuck value | A run of equal values longer than chance allows (one in a million), and than 3 times the longest usual run. Rain that rests at 0, or a level that keeps coming back, is not stuck |
| Gap | 2.5 usual intervals, or more if the rhythm is irregular |
| Placeholder | A known code such as -999, far from everything else. A code that could be real, such as 999, is only doubted |
| Time | Repeated, or going back |
| Range | Only what you declare |

The figures in that table are choices, not laws. `methods` lists each of them with
its source, or says that the choice is ours.

## On real sensors

Two public sets where people corrected the errors by hand, 85 series and 15.5 million
values in all:

- **river**: the water of the Logan River in Utah, 5 quantities at 5 places, every 15
  minutes from 2020 to 2024 (Kahrizi and Horsburgh, 2026);
- **orchard**: the soil of a pecan orchard in Texas, every 5 minutes from 2021 to
  2023 (Jin and Darrouzet-Nardi, 2026).

| River | no check | 3 deviations | Hampel | Hampel, helped | vouched |
|---|---:|---:|---:|---:|---:|
| days with a fault, wrong result | 63% | 60% | 23% | 24% | 22% |
| healthy days, result changed | 0% | 0.3% | 2.6% | 1.8% | 1.9% |
| good values left out | 0% | 0.46% | 2.25% | 0.12% | 0.26% |
| large faults found | 0% | 2% | 80% | 74% | 76% |
| small faults found | 0% | 9% | 25% | 17% | 24% |

| Orchard | no check | 3 deviations | Hampel | Hampel, helped | vouched |
|---|---:|---:|---:|---:|---:|
| days with a fault, wrong result | 82% | 82% | 36% | 31% | 37% |
| healthy days, result changed | 0% | 0.3% | 10.9% | 2.0% | 2.0% |
| good values left out | 0% | 0.40% | 6.24% | 0.43% | 0.58% |
| large faults found | 0% | 0% | 94% | 93% | 93% |
| small faults found | 0% | 0% | 69% | 63% | 63% |

- **3 deviations**: more than 3 standard deviations from the mean of the series.
- **Hampel**: the filter with its usual settings, 3 neighbours on each side and a limit
  of 3.
- **Hampel, helped**: the same, with a limit of 4 and the usual step of the series as a
  floor. It takes one more line, and the comparison would not be fair without it.

What this says:

- With no check, most days with a fault give a wrong result. With `vouched`, about one
  in five does in the river, and more than one in three in the orchard.
- The usual Hampel filter saves as many days, and throws away 9 to 11 times more good
  values.
- Helped, that filter does as well in the river and better in the orchard, and leaves
  out fewer good values in both. If jumps are all you look for, it is enough.
  `vouched` also sees stuck values, gaps and codes, says why, and works live.

![Two weeks of the conductivity of the river. Two values fall to 7.8 and 11.6 microsiemens per centimetre among values near 390. The lowest value is 7.8 with no check, and 380 once checked.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/river.png)

One example, from the river: technicians corrected two values in these two weeks.
`vouched` marks the same two, and no other.

How it was counted:

- A fault is 1 to 3 values in a row that people took out or corrected, at least 5
  times the usual noise away from their neighbours. It is large past 20 times.
- A result is wrong when the highest value, the lowest or the mean of the day is more
  than a tenth of a usual day's range away from what the day gives without its faults.
  The river has 774 days with a fault, and the orchard 454.
- Three faults in four of the orchard come from a single sensor.
- Both sets helped to choose the rules, so expect a little less from your own sensors.
- The reference is what people decided, which is not proof that each value was wrong.

`dart run tool/field.dart` works these figures out again from the public files.

## On simulated signals

Here the place of each fault is known. Each signal has 60,000 samples and about
300 jumps, whose size is counted in local noise. In each cell: the share of jumps found,
then the share of healthy samples flagged by mistake.

| Simulated signal | Jump | 3 deviations | Hampel | Hampel, helped | vouched |
|---|---:|---:|---:|---:|---:|
| heart rate, 1 per second | 8 | 0%, 0.00% | 98%, 3.83% | 78%, 0.00% | 98%, 0.00% |
| heart rate, 1 per second | 20 | 0%, 0.00% | 100%, 3.83% | 100%, 0.00% | 100%, 0.00% |
| temperature, 1 per minute | 8 | 0%, 0.00% | 55%, 24.33% | 8%, 0.00% | 42%, 0.00% |
| temperature, 1 per minute | 20 | 0%, 0.00% | 100%, 24.33% | 100%, 0.00% | 100%, 0.00% |
| vibration, 100 per second | 8 | 100%, 0.11% | 89%, 4.79% | 76%, 0.02% | 62%, 0.02% |
| vibration, 100 per second | 20 | 100%, 0.00% | 100%, 4.79% | 100%, 0.02% | 99%, 0.02% |
| ECG, 130 per second | 8 | 2%, 2.47% | 46%, 2.15% | 37%, 0.02% | 40%, 0.07% |
| ECG, 130 per second | 20 | 2%, 2.46% | 83%, 2.15% | 70%, 0.02% | 71%, 0.05% |
| rain, every 5 minutes | 8 | 100%, 2.27% | 98%, 1.13% | 95%, 0.00% | 95%, 0.59% |
| rain, every 5 minutes | 20 | 100%, 0.00% | 100%, 1.13% | 100%, 0.00% | 100%, 0.59% |
| power, every 10 seconds | 8 | 0%, 0.26% | 86%, 4.92% | 77%, 0.04% | 75%, 0.04% |
| power, every 10 seconds | 20 | 0%, 0.26% | 92%, 4.92% | 92%, 0.04% | 92%, 0.04% |

The usual Hampel filter finds more of the small jumps, and flags up to one
healthy value in four. Here, false alarms come first. If your signal is pure
noise around a fixed level, the plain rule of 3 standard deviations does better.
`dart run tool/measure.dart` prints this table again.

Compiled, on one computer, an audit checks 0.6 to 0.9 million samples per second,
and a gate that keeps learning 0.2 to 0.3 million.

## What it does not do

- It repairs nothing: no smoothing, no filling in.
- It does not see a slow drift, or a sensor that is wrong in a steady way. One
  sensor alone cannot tell.
- It misses jumps close to the size of the noise, and three large jumps in ten in
  an ECG, whose own peaks look the same.
- On a signal whose peaks last only a few samples, such as rain, some true peaks are
  left out.
  Look at `Where` in the report before trusting a highest value.
- A steady signal and a frozen sensor can look the same. A single long stay is
  marked as suspect when the usual noise vanishes, and suspect values are left
  out of the means. If your signal is that steady, raise `stuckAfter` in the rules.
- A sensor that dies on the value where its signal rests, such as 0 for rain, is
  never seen: that value may last as long as it likes.
- An audit needs 30 samples to learn, and a gate waits for 60. Before that,
  values are marked as not checked.
- A gate learns a new rhythm after 60 samples, and a new noise after about
  three thousand. Until then, some good values can be marked.
- It is not a medical device, and it says nothing about safety.

It is young. If it is wrong about your sensor, the report and a few lines of the
file are the best bug report.

## Sources

- Kahrizi, E., Horsburgh, J. S. (2026). *Developing Testing Datasets for
  Benchmarking Automated QC Algorithm Performance*. HydroShare, CC BY 4.0.
  <https://doi.org/10.4211/hs.61a71043bc5240bea4baf3ec18872e9d>
- Jin, L., Darrouzet-Nardi, A. (2026). *Drylands critical zone project: Soil sensor
  data in an irrigated pecan orchard of western Texas 2021-2023*. HydroShare,
  CC BY 4.0. <https://doi.org/10.4211/hs.760ee7dd79ec4d819fc106aed1e79f0a>

The sources of the calculations are in `methods`. The authors of these data have no
part in this package.

## Licence

BSD 3-Clause. The app in the same repository has its own licence.
