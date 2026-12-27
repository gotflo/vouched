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
| Spike | Distance from the median of 3 neighbours on each side, in robust deviations (Hampel, 1974; Pearson, 2002). The limit is 1.5 times what 99% of samples do, between 3 and 10. If sharp peaks are the signal, the check turns itself off and says so |
| Stuck value | A run of equal values longer than chance allows (one in a million), and than 3 times the longest usual run. Rain that rests at 0, or a level that keeps coming back, is not stuck |
| Gap | 2.5 usual intervals, or more if the rhythm is irregular |
| Placeholder | A known code such as -999, far from everything else. A code that could be real, such as 999, is only doubted |
| Time | Repeated, or going back |
| Range | Only what you declare |

The figures in that table are choices, not laws. `methods` lists each of them with
its source, or says that the choice is ours.

## What it finds, measured

Simulated signals, 60,000 samples each, with about 300 jumps at known places. The size
of a jump is counted in local noise. In each cell: the share of jumps found, then
the share of healthy samples flagged by mistake.

| Simulated signal | Jump | vouched | Hampel, usual settings | 3 standard deviations |
|---|---:|---:|---:|---:|
| heart rate, 1 per second | 8 | 81%, 0.00% | 98%, 3.83% | 0%, 0.00% |
| heart rate, 1 per second | 20 | 100%, 0.00% | 100%, 3.83% | 0%, 0.00% |
| temperature, 1 per minute | 8 | 53%, 0.02% | 55%, 24.33% | 0%, 0.00% |
| temperature, 1 per minute | 20 | 100%, 0.02% | 100%, 24.33% | 0%, 0.00% |
| vibration, 100 per second | 8 | 62%, 0.02% | 89%, 4.79% | 100%, 0.11% |
| vibration, 100 per second | 20 | 99%, 0.02% | 100%, 4.79% | 100%, 0.00% |
| ECG, 130 per second | 8 | 32%, 0.08% | 46%, 2.15% | 2%, 2.47% |
| ECG, 130 per second | 20 | 62%, 0.06% | 83%, 2.15% | 2%, 2.46% |
| rain, every 5 minutes | 8 | 93%, 0.27% | 98%, 1.13% | 100%, 2.27% |
| rain, every 5 minutes | 20 | 98%, 0.26% | 100%, 1.13% | 100%, 0.00% |
| power, every 10 seconds | 8 | 61%, 0.04% | 86%, 4.92% | 0%, 0.26% |
| power, every 10 seconds | 20 | 91%, 0.04% | 92%, 4.92% | 0%, 0.26% |

The usual Hampel filter finds more of the small jumps, and flags up to one
healthy value in four. Here, false alarms come first. If your signal is pure
noise around a fixed level, the plain rule of 3 standard deviations does better.
`dart run tool/measure.dart` prints this table again.

On one real recording of 11 minutes from two body sensors, it found the cadence
of each signal by itself (130, 55 and 50 samples per second), and flagged at most
0.3% of the samples. Nobody labelled that recording, so this says that it stays
quiet, not that each flag is right.

Compiled, on one computer, an audit checks 0.5 to 0.9 million samples per second,
and a gate that keeps learning 0.2 to 0.3 million.

## What it does not do

- It repairs nothing: no smoothing, no filling in.
- It does not see a slow drift, or a sensor that is wrong in a steady way. One
  sensor alone cannot tell.
- It misses jumps close to the size of the noise, and four large jumps in ten in
  an ECG, whose own peaks look the same.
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

It is young: apart from that recording, all the tests use simulated signals. If it
is wrong about your sensor, the report and a few lines of the file are the best
bug report.

## Licence

BSD 3-Clause. The app in the same repository has its own licence.
