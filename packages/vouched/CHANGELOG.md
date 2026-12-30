## 0.4.3

The code does not change. The README shows a real recording: 14 minutes of heart rate from an
optical armband that sent 0 three times, for two minutes in all, with a chest strap worn at the
same time. The recording and the code are in the examples.

## 0.4.2

The code does not change. The package has moved to its own repository,
https://github.com/gotflo/vouched, and the links lead there. The table of platforms is shorter,
and the README says what has not been tried yet.

One line of the README was wrong, and is corrected: a real value that always comes back the same,
far from the others, can be taken for an error code. It is left out, and `vouched` asks.

## 0.4.1

Fixed: a lone value far too large, such as 2147483647 among temperatures, was not marked. It
went into the mean, and hid the plain spikes. Such a value is now marked, and hides nothing.

This took a value about a billion times larger than the smallest step of the sensor: from 10
million for steps of 0.01. The same value seen three times or more was already refused, as a
code.

Fixed: a mean stayed good when one doubtful value, far away, had moved it. It is now suspect
as soon as doubtful values move it by more than a fifth of the standard deviation of the
others. The verdict of each reading does not change.

Fixed: `Audit.of` ignored `min`, `max` and `placeholders` when it was also given `rules`, and did
not say so. They are now added to these rules.

Corrected in the documentation:

- the live example, which did not compile with a stream of plain numbers;
- how to add a code to the ones already learned;
- the speed, about 400,000 readings per second and not half a million;
- the faults found in the new river, 63% against 73% for the usual Hampel filter, which the README
  and the results did not give;
- how long a live gate takes to learn a new noise or a new rhythm.

## 0.4.0

What is only doubtful now stays in the results, marked. Only what is surely wrong is left
out. Where faults are rare, 0.3.0 left alone spoiled more days than it repaired.

| Days with a wrong result | River | Orchard | New river |
|---|---:|---:|---:|
| no check | 484 | 385 | 4,832 |
| 0.3.0, or `LeaveOut.marked` | 1,099 | 1,084 | 3,789 |
| 0.4.0 | 410 | 386 | 4,741 |

The new river, 154 sensors never used before, was opened once the rules were frozen: see
`doc/results.md`. Some of its sensors fail often. `rules.questions` asks about most of them, and
`LeaveOut.marked` is the answer that does better there.

**To change in your code**: a suspect value now counts in the mean, the highest and the lowest
value. For the behaviour of 0.3.0, use `leaveOut: LeaveOut.marked`, or `--leave-out marked` on
the command line.

New:

- `LeaveOut` says what leaves the results: `nothing`, `sure` (the default) or `marked`.
- A spike is surely wrong when it stands far beyond its limit, away from the values before and
  after it, and comes back at once. It is then `refused`: its value is `null`, and `raw` keeps
  it.
- Large spikes that keep coming back on the same side may be real, such as a door that opens or
  a sprint, or come from a sensor that gets dirty. They are kept, and `rules.questions` asks.
- When the list to review is too long to read, the report sends you to that question first.
- A mean, a highest or a lowest value that rests on a doubt is `suspect`.
- The report says what was kept and what was left out.

Fixed:

- Spike rules set by hand with fewer than 3 neighbours on a side could crash.
- Values near the largest number a computer holds could leave an infinity in the JSON, or spoil
  the mean.

## 0.3.0

On the river and the orchard of the README, from 0.2.0 to 0.3.0:

| | River | Orchard |
|---|---:|---:|
| faulty values left out | 53% to 57% | 73% to 84% |
| runs of 2 or 3, left out whole | 27% to 35% | 47% to 74% |
| days with a fault, wrong or lost | 22% to 20% | 41% to 35% |
| healthy values left out | 0.26% to 0.29% | 0.58% to 0.66% |
| healthy days, changed or lost | 1.9% to 2.2% | 2.2% to 2.6% |

It was also tried on three sets never used before: see `doc/results.md`.

Rules saved by 0.2.0 are still read.

New:

- `audit.sight` says how large a spike must be, and how long a freeze or a silence must last,
  to be seen in this signal.
- `audit.toReview()` lists the periods, usually days, whose highest value, lowest or mean
  depends on a marked value.
- `audit.excursions` lists the stays far from the usual level that are too long to be
  spikes. Their values are kept.
- Two or three wrong values in a row are judged together. They used to hide one another.
  `SpikeRule.longest: 1` goes back to one at a time.
- A code that no list knows, such as -200, is doubted when it keeps coming back from far
  away.
- `rules.questions` now asks about a signal marked too often, sharp peaks, jumps away from a
  resting value, dates far from the others, and short events of the same size.
- The command reads the files of Campbell Scientific loggers. It stops when several sensors
  share one column, and `--only sensor=A` then reads one of them.

Fixed:

- Three equal faults on a steady signal, such as the 85 of a DS18B20 thermometer, blinded
  the spike check.
- A flow that keeps landing on the same whole numbers was marked as full of spikes.
- A live gate could forget how long a value may last before it is called stuck.
- `Rules.fromJson` and `copyWith` accepted rules that make no sense. They now throw.
- The command lost the titles of a file with one comma too many, characters such as
  œ or € in older Windows files, and hours written 18.30.00.
- The report of 3 million samples took 1.4 GB of memory, and now takes 0.6 GB. It takes
  longer: 10 s instead of 7 on my computer, because of the new checks.
- Two days touched alike could change places in the list to review, from one machine to
  another.

## 0.2.0

Measured on two public sets of real sensors, whose faults people had marked by hand
(see the README), from 0.1.0 to 0.2.0:

| | River | Orchard |
|---|---:|---:|
| days with a fault, wrong result | 24% to 22% | 49% to 39% |
| good values left out | 0.50% to 0.26% | 0.80% to 0.58% |
| large faults found | 67% to 76% | 91% to 93% |
| small faults found | 16% to 24% | 38% to 63% |
| healthy days, result changed | 1.2% to 1.9% | 1.7% to 2.0% |

These days are counted another way in 0.3.0, so the two tables do not match line by line.

What it costs: on simulated rain, 0.59% of good values are left out instead of 0.27%, and
on a simulated temperature, 42% of the small jumps are found instead of 53%.

Fixed:

- A value alone between two silences was called good without being checked. It is now held
  against what came before: the longer the silence, the larger the jump must be.
- `summary`, `report`, `toJson` and the command failed when the last sample was dated before
  the first one, after a clock had been set back. `windows` lost samples without a word.

Changed, so verdicts can differ from 0.1.0:

- The smallest jump that shows follows the usual step of the signal.
- The slope drawn by the neighbours is taken out when it hides jumps.
- The limit learned for spikes stops at 5 deviations instead of 10.

New:

- `audit.impact()` tells what the faults would have changed to the mean, the highest and the
  lowest value. The report and its JSON say it too.
- `tool/field.dart` works out the figures on real sensors again.

Rules saved by 0.1.0 can still be read. Rules saved by 0.2.0 should not be read by 0.1.0,
which would ignore the slope.

## 0.1.0

First version.

- `Audit` checks a whole series and learns its settings from it.
- `Gate` does the same on a live stream.
- `Rules` can be kept as JSON, read back and completed.
- `Summary` gives a mean, a minimum and a maximum with their coverage, or no
  value at all when too little was measured.
- `methods` lists every calculation with its source or its stated choice.
- `vouched`, the command, reads a CSV file without being told its format, and asks
  when the file does not tell.
