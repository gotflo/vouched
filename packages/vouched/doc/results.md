# Results

What was tried on `vouched`, how it was counted, and what went wrong. The figures in
brackets hold 90% of 2,000 draws: the same count, with the sensors drawn again at random.

## The words used here

- **Fault**: 1 to 3 values in a row that people marked or corrected, at least 5 times the
  usual noise away from their neighbours. Longer ones are counted apart.
- **Healthy value**: more than 3 values away from anything people marked, and from any gap.
- **vouched, all marks**: all that it marks is left out, as 0.3.0 did and as `LeaveOut.marked`
  still does.
- **vouched, left alone**: only what it leaves out by itself since 0.4.0, which is much less.
- **Wrong day**: its highest value, its lowest or its mean is off by more than a tenth of a
  usual day's range, against the same day without its faults. **Lost day**: half of its values
  are gone.
- **SaQC**: System for automated Quality Control (SaQC) 2.10.1, a quality control package in
  Python. Its filter `flagUniLOF` is used with its default settings, then tuned on the older
  sets (`n=4, thresh=15`).
- **3 standard deviations**: a value is left out beyond 3 standard deviations from the mean
  of the series.
- **Hampel**: the usual filter, with 3 neighbours on each side and a limit of 3.
- **Hampel, helped**: the same with a limit of 4, and the usual step of the signal as a
  floor. It is one more line of code. I chose both on the river and the orchard below.
- **Announced size**: `audit.sight.spike`, the size of a spike of one value that should be
  seen 9 times out of 10.

People's marks are the reference. They are not proof that a value was wrong.

## The first trial, on three new sets

The pass marks were written and the code frozen before the files were opened. Each set was
measured once.

- **oddwater**: level, conductivity and turbidity of two Australian rivers, 6 series;
- **SKAB**: a small water loop in a laboratory, one reading per second, 280 series;
- **Air Quality**: a gas analyser in an Italian city, one reading per hour, 13 series.
  Nobody marked its faults, but the file holds -200 when a value is missing.

| | oddwater | SKAB | Air Quality |
|---|---:|---:|---:|
| added spikes of the announced size, seen | 90.1% (89.6 to 90.5) | 91.3% (91.0 to 91.6) | 89.8% (88.7 to 91.0) |
| added spikes of half that size, seen | 80.3% | 41.4% | 65.6% |
| healthy values left out, `vouched`, all marks | 1.83% (0.50 to 3.55) | 1.99% (1.34 to 2.76) | not marked |
| healthy values left out, Hampel, helped | 0.53% (0.09 to 1.02) | 0.22% (0.11 to 0.37) | not marked |
| faults of one value, found by `vouched`, all marks | 13 of 21 | none marked | not marked |
| faults of one value, found by Hampel, helped | 13 of 21 | none marked | not marked |

**The announced size: passed on two sets of three.** Spikes of that size were added to
healthy values. In each of the 286 series where this could be done, at least 80% were seen.
The 13 others are flows of SKAB. In one, the spike check is off. In 12, too many values were
marked to leave 30 quiet places for a spike.

On oddwater, the size is right, but it is not a sharp limit: half of it is already seen 8
times out of 10, and twice the size is still missed 1 time in 20.

**Healthy values: failed.** In oddwater, two thirds of the values left out come from one
water level that stayed the same for 6 days, then for 10. People had not marked it. In
SKAB, nine in ten come from a flow that keeps landing on the same whole numbers.

**The list: failed.** `toReview()` held 13 of the 17 days with a wrong result. Sorting the
days by their largest step finds 13 as well, for as many days to look at.

**The -200 code: passed.** It was doubted in all 13 columns. This line was not blind: I knew
from its description that the set uses -200, and had improved that check just before.

**Real faults: no answer.** 21 are too few.

### Air Quality

```shell
vouched AirQualityUCI.csv
```

The file is given as it was downloaded, with no option. This is the start of the report on
its first column, carbon monoxide, with 0.4.0:

```text
CO(GT)
9357 samples over 390 days, 81.8% good
82% of the time was really measured

Found
  may mean "nothing": 1683, left out
  spike: 21, kept

Without what was left out
  mean: 2.15 instead of -34.2
  lowest: 0.1 instead of -200
```

Further down, it asks: "-200 appears 1683 times, far from every other value. Is it a code
for "nothing", the end of the scale, or a real value?"

| Mean of the column | As it is | `vouched` | -200 left out by hand |
|---|---:|---:|---:|
| carbon monoxide, mg/m³ | -34.21 | 2.15 | 2.15 |
| nitrogen oxides, ppb | 168.6 | 246.9 | 246.9 |
| nitrogen dioxide, µg/m³ | 58.1 | 113.1 | 113.1 |
| temperature, °C | 9.78 | 18.32 | 18.32 |
| relative humidity, % | 39.49 | 49.23 | 49.23 |

Seven of the eight other columns agree as well. The last one, hydrocarbons, was measured 10% of
the time, too little for `summary()` to give a mean.

### What changed since

The flow of SKAB is no longer marked as full of spikes. When more than one value in 20 would be
marked, and half of them are values the signal takes often, the usual change from one value to
the next becomes the smallest noise allowed. It has to stay within what the other values cover,
or frequent faults would hide themselves.

SKAB then gives 0.20% of healthy values left out (0.11 to 0.31). The announced size is seen
91.2% of the time, now in 279 of its 280 series, and half of it 38% of the time. The other
two sets do not change.

These are no longer blind figures. These three sets, the river and the orchard have all helped
to choose the rules. The next trial, below, took a new set.

## The trial of 0.4.0 on a new river

The rule that decides what is surely wrong was chosen on the river, the orchard and oddwater. It
was then frozen, the pass marks were written, and a new set was opened and measured once: 154
sensors of the Cache la Poudre River in Colorado, 9 quantities, every 15 minutes in 2024 and 2025,
4.9 million values. Technicians had taken out 24,775 of them in runs of 1 to 3. In this section,
the margins of the counts of days hold 95% of 10,000 draws, as written before the trial.

| Pass mark | Result | |
|---|---|---|
| no more wrong days than with no check | 4,741 against 4,832: 91 fewer (56 to 131) | passed |
| less than 0.05% of healthy values left out | 0.0002% | passed |
| fewer wrong days than SaQC with its default settings | 4,741 against 4,239 | **failed** |
| as few as SaQC tuned on the older sets | 4,741 against 4,446 | **failed** |
| added spikes of the announced size seen 85% to 95% of the time | 92.7% (92.1 to 93.3) in 153 series, 72% in the worst | passed |

The reason for the two failures, looked for afterwards, is how often a sensor fails:

| Days with a wrong result | no check | `vouched`, left alone | `vouched`, all marks | SaQC, default | SaQC, tuned |
|---|---:|---:|---:|---:|---:|
| temperature, pH, oxygen, conductivity, depth, redox: 102 series | 634 | 592 | 610 | 994 | 592 |
| turbidity, chlorophyll, dissolved organic matter: 52 series | 4,198 | 4,149 | 3,179 | 3,245 | 3,854 |

The three quantities of the second line are read by optical sensors, which get dirty. When
faults come every few days, leaving out all that is marked repairs more days than it spoils.
When they are rare, it is the other way round. The technicians started from automatic marks, so
their choices look a little like those of a filter.

`vouched` asks about most of these sensors. When a value goes far on the same side again and
again, `rules.questions` asks if that is real or if the sensor is often wrong. The question was
already in the frozen code. What the answer brings was counted afterwards, and supposes that
each answer is right: it is not a result of the trial, and does not show that `vouched` beats
SaQC.

The question came up for 40 of the 154 sensors: all 18 for turbidity, 16 of the 17 for
chlorophyll, 2 for dissolved organic matter, 4 for conductivity, and none for the five other
quantities. These 40 hold 3,764 of the 4,741 wrong days that `vouched` leaves. With
`LeaveOut.marked` on all of them, 881 wrong days go away (554 to 1,254), and 3,860 are left. 34
sensors do better, 6 do worse.

Only somebody who knows the sensor can answer. On the river, the orchard and oddwater, the
question came up for 4 sensors, and the same answer would have added 145 wrong days.

`toReview()` gives 47 days a year for one sensor of the new river. Once a person has corrected
them, 952 wrong days are left. Sorting the days by their farthest values leaves 1,211 for as many
days to look at, and the list of the helped Hampel filter leaves 889.

| New river | no check | 3 standard deviations | Hampel | Hampel, helped | vouched, all marks | the same, live |
|---|---:|---:|---:|---:|---:|---:|
| faults of one value, found | 0% | 6% | 73% | 64% (60 to 67) | 63% (60 to 66) | 59% |
| runs of 2 or 3, found whole | 0% | 5% | 37% | 30% (23 to 38) | 30% (23 to 38) | 33% |
| healthy values left out | 0% | 0.34% | 2.66% | 0.26% (0.20 to 0.32) | 0.43% (0.38 to 0.48) | 0.39% |
| 6,660 days with a fault: wrong or lost | 73% | 71% | 42% | 40% (37 to 42) | 41% (38 to 44) | 42% |
| 32,863 healthy days: changed or lost | 0% | 1.4% | 5.7% | 3.2% (2.4 to 4.1) | 3.2% (2.4 to 4.0) | 3.1% |

So the usual Hampel finds more faults of one value here than `vouched` does. Of the real faults
at least as large as the announced size, `vouched` saw 79% (75 to 82) of 4,438: they are harder
to see than the spikes added.

As filters, the usual Hampel leaves 4,674 wrong days here. The helped Hampel leaves 3,684, fewer
than `vouched` with all its marks. Left alone, `vouched` changes 10 healthy days out of 32,863
here, 53 out of 42,462 in the river and 12 out of 36,094 in the orchard.

This set is now open as well: the next trial will need another one.

## The river and the orchard

These two helped to choose the rules from the start. Expect a little less from your own
sensors.

- **River**: the water of the Logan River in Utah, 5 quantities at 5 places, every 15
  minutes from 2020 to 2024. 25 series, 4.4 million values, 2,765 of them in faults.
- **Orchard**: the soil of a pecan orchard in Texas, every 5 minutes from 2021 to 2023.
  60 series, 11.2 million values, 11,461 of them in faults. 77% of these come from one
  probe, and 39 series have none.

| River | no check | 3 standard deviations | Hampel | Hampel, helped | vouched, all marks | the same, live |
|---|---:|---:|---:|---:|---:|---:|
| faults of one value, found | 0% | 3% | 69% | 61% (38 to 70) | 67% (49 to 75) | 66% |
| runs of 2 or 3, found whole | 0% | 5% | 29% | 26% (18 to 33) | 35% (27 to 45) | 35% |
| healthy values left out | 0% | 0.46% | 2.25% | 0.12% (0.06 to 0.18) | 0.29% (0.23 to 0.34) | 0.24% |
| 774 days with a fault: wrong or lost | 63% | 61% | 23% | 24% (19 to 28) | 20% (14 to 25) | 22% |
| 42,462 healthy days: changed or lost | 0% | 0.8% | 2.6% | 1.8% (0.8 to 2.9) | 2.2% (1.2 to 3.4) | 2.3% |

| Orchard | no check | 3 standard deviations | Hampel | Hampel, helped | vouched, all marks | the same, live |
|---|---:|---:|---:|---:|---:|---:|
| faults of one value, found | 0% | 0% | 89% | 86% (47 to 89) | 90% (47 to 93) | 85% |
| runs of 2 or 3, found whole | 0% | 0% | 50% | 49% (15 to 51) | 74% (13 to 77) | 64% |
| healthy values left out | 0% | 0.40% | 6.24% | 0.43% (0.22 to 0.71) | 0.66% (0.34 to 1.08) | 0.73% |
| 469 days with a fault: wrong or lost | 82% | 82% | 40% | 35% (31 to 43) | 35% (29 to 60) | 37% |
| 36,094 healthy days: changed or lost | 0% | 0.7% | 11.6% | 2.0% (1.0 to 3.2) | 2.6% (1.5 to 4.0) | 2.6% |

As a filter, `vouched` does about as well as the helped Hampel. It leaves out more healthy
values, and most of the other differences are smaller than their margins.

### Let a filter clean alone, or look first?

Days with a fault are rare. So a filter that takes out all it finds puts a few days right and
spoils more of them. That was the case of `vouched` up to 0.3.0. Since 0.4.0, it leaves out only
what is surely wrong, and keeps the rest, marked:

| Days left wrong by faults of 1 to 3 values, or by the filter | River | Orchard |
|---|---:|---:|
| no check | 484 | 385 |
| 3 standard deviations | 794 | 629 |
| Hampel | 1,280 | 4,359 |
| Hampel, helped | 948 | 885 |
| `vouched` 0.3.0, or 0.4.0 with `LeaveOut.marked` | 1,099 | 1,084 |
| `vouched` 0.4.0 | 410 | 386 |
| `vouched` 0.4.0, live | 421 | 377 |
| `vouched`, once a person has corrected the days of its list | 62 | 82 |
| the same, if this person only judges the values marked | 111 | 114 |
| no filter, as many days chosen by their largest step | 171 | 106 |
| no filter, as many days chosen by their farthest values | 138 | 155 |
| Hampel, helped, once its own list is read | 94 | 73 |

Left alone, 0.4.0 takes out 8% (4 to 16) of the faulty values in the river, and less than 1% in
the orchard. In the river, that is 74 wrong days fewer than with no check (33 to 123, in 95% of
the draws), from 17 of the 25 sensors. In the orchard, that is one day more. The rest of what it
marks waits for a person.

SaQC was given the same sensors. Its filter `flagUniLOF` left 1,799 and 827 days wrong with its
default settings, and 406 and 375 once tuned on these very sensors (`n=4, thresh=15`). So a
good filter, tuned with care, does as well here, and better on the new river above.

The list takes 14 days a year for one river sensor, and 19 for one in the orchard. The two
rules without a filter take one line of code each. The first sorts the days by their largest
change between two values, the second by the distance between their extreme values and the
fourth ones.

The person is supposed to be always right, which is the best case. And these are the short
faults only. Most of what people took out lasts longer: 189,546 values in the river and
422,563 in the orchard. `vouched` marks 11% and 3% of them. Its excursions hold 29% and
35%. Slow drifts go unseen.

### The other checks

| Share of the values that people had marked too | River | Orchard |
|---|---:|---:|
| among all values | 44.9% | 3.9% |
| among those called stuck | 85% (71 to 93) | 20% (0 to 60) |
| among those taken for a code | 100% of 8,630 | none found |
| excursions marked for half of their time or more | 73% of 342 | 29% of 454 |
| the same, for stays placed at random | 59% | 9% |

In the orchard, people had approved most of the values called stuck. Soil can be that
still. A sensor that rests twice at the very same value is taken for a calm one: later
freezes, if shorter, are not marked. `rules.questions` then asks about it, and
`copyWith(stuckAfter: 60)` settles it.

| Spikes, against the announced size | River | Orchard |
|---|---:|---:|
| added, of this size, seen | 91.7% (91.0 to 92.4) | 93.5% (92.8 to 94.3) |
| added, of half this size, seen | 41.4% | 37.3% |
| real faults of one value, of this size or more, seen | 90% (81 to 93) of 786 | 84% (38 to 91) of 1,124 |

Real faults are harder than added ones: they often come beside a gap, or as the level
changes.

## Simulated signals

Here the place of each fault is known. Each signal has 10 series of 6,000 samples, with 30
single spikes in each. The size of a spike is counted in local noise. Each cell gives the
share of spikes found, then the share of healthy values left out.

| Signal | Size | 3 standard deviations | Hampel | Hampel, helped | vouched, all marks |
|---|---:|---:|---:|---:|---:|
| heart rate, 1 per second | 8 | 0%, 0.00% | 98%, 3.83% | 78%, 0.00% | 99%, 0.00% |
| heart rate, 1 per second | 20 | 0%, 0.00% | 100%, 3.83% | 100%, 0.00% | 100%, 0.00% |
| temperature, 1 per minute | 8 | 0%, 0.00% | 55%, 24.33% | 8%, 0.00% | 42%, 0.00% |
| temperature, 1 per minute | 20 | 0%, 0.00% | 100%, 24.33% | 100%, 0.00% | 100%, 0.00% |
| vibration, 100 per second | 8 | 100%, 0.11% | 89%, 4.79% | 76%, 0.02% | 62%, 0.02% |
| vibration, 100 per second | 20 | 100%, 0.00% | 100%, 4.79% | 100%, 0.02% | 99%, 0.02% |
| electrocardiogram, 130 per second | 8 | 2%, 2.47% | 46%, 2.15% | 37%, 0.02% | 40%, 0.10% |
| electrocardiogram, 130 per second | 20 | 2%, 2.46% | 83%, 2.15% | 70%, 0.02% | 71%, 0.09% |
| rain, every 5 minutes | 8 | 100%, 2.27% | 98%, 1.13% | 95%, 0.00% | 95%, 0.59% |
| rain, every 5 minutes | 20 | 100%, 0.00% | 100%, 1.13% | 100%, 0.00% | 100%, 0.59% |
| power, every 10 seconds | 8 | 0%, 0.26% | 86%, 4.92% | 77%, 0.04% | 75%, 0.10% |
| power, every 10 seconds | 20 | 0%, 0.26% | 92%, 4.92% | 92%, 0.04% | 92%, 0.10% |

The usual Hampel filter finds more small spikes, and leaves out up to one healthy value in four.
On the vibration, plain noise around a fixed level, the simple rule of 3 standard
deviations finds more small spikes than any other.

### What it does not see, or sees wrongly

These cases are simulated too:

- **Four wrong values in a row or more.** With faults 40 times the noise, runs of 1, 2 and 3
  were all marked, 72 of 72 each. Runs of 4, 5 and 6 were not marked at all.
- **A signal that rests, with frequent faults.** A humidity rests at 57 or 58, and falls to
  0 to 3 now and then. One fall in 100 values: all are marked after the fact, and few live.
  One in 50: none after the fact. The report says that it does not look for spikes, and
  asks. A range settles it.
- **A machine with two speeds.** A fan runs at 1500 turns a minute, and slows to 300 for 6%
  of the time. The 300 is taken for a possible code, and left out until you say that it is real.
- **An oven whose door opens.** The short falls are marked as spikes, with a question.

## Do it again

```shell
git clone https://github.com/gotflo/vouched
cd vouched/packages/vouched
dart run tool/measure.dart
dart run tool/field.dart river path/to/Results
dart run tool/field.dart orchard path/to/folder
dart run tool/field.dart marked path/to/folder
```

The first command gives the simulated signals, and needs nothing else. The next two give the
river and the orchard, from the files at the addresses below. The last one reads any folder
of files with the columns `time,value,fault`: your own, or oddwater, SKAB and the new river
once written that way. The figures of SaQC come from a Python script that is not in the package.

The first trial was run once, with a tool of its own and the code of that day. The
last command counts the same things. It draws its places on its own, so its shares can differ
by a point.

## Where the data come from

- River: Kahrizi, E., Horsburgh, J. S. (2026). *Developing Testing Datasets for
  Benchmarking Automated QC Algorithm Performance*. HydroShare, CC BY 4.0.
  <https://doi.org/10.4211/hs.61a71043bc5240bea4baf3ec18872e9d>
- New river: Struthers, S., Willi, K., De La Torre, J., Ross, M. R. (2026). *CSU ROSS
  High-Frequency Water Quality Sensor Dataset*. HydroShare, CC BY 4.0.
  <https://doi.org/10.4211/hs.151d11da30f143319ffe64f9d51ecaf8>
- Orchard: Jin, L., Darrouzet-Nardi, A. (2026). *Drylands critical zone project: Soil sensor
  data in an irrigated pecan orchard of western Texas 2021-2023*. HydroShare,
  CC BY 4.0. <https://doi.org/10.4211/hs.760ee7dd79ec4d819fc106aed1e79f0a>
- oddwater: Talagala, P. D., Hyndman, R. J., Leigh, C., Mengersen, K., Smith-Miles, K.
  (2019). *A feature-based framework for detecting technical outliers in water-quality data
  from in situ sensors*. <https://arxiv.org/abs/1902.06351>
- SKAB: Katser, I. D., Kozitsin, V. O. (2020). *Skoltech Anomaly Benchmark*. Kaggle.
  <https://doi.org/10.34740/KAGGLE/DSV/1693952>
- SaQC: Schmidt, L., and others (2023). *System for automated Quality Control (SaQC) to enable
  traceable and reproducible data streams in environmental science*. Environmental Modelling &
  Software, 169, 105809. <https://doi.org/10.1016/j.envsoft.2023.105809>
- Air Quality: De Vito, S. (2008). *Air Quality*. UCI Machine Learning Repository.
  <https://doi.org/10.24432/C59K5F>

The authors of these data have no part in this package, and none of their files is in it.
