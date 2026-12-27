# Results

What was tried on `vouched` 0.3.0, how it was counted, and what went wrong. The figures in
brackets hold 90% of 2,000 draws: the same count, with the sensors drawn again at random.

## The words used here

- **Fault**: 1 to 3 values in a row that people marked or corrected, at least 5 times the
  usual noise away from their neighbours. Longer ones are counted apart.
- **Healthy value**: more than 3 values away from anything people marked, and from any gap.
- **3 standard deviations**: a value is left out beyond 3 standard deviations from the mean
  of the series.
- **Hampel**: the usual filter, with 3 neighbours on each side and a limit of 3.
- **Hampel, helped**: the same with a limit of 4, and the usual step of the signal as a
  floor. It is one more line of code. I chose both on the river and the orchard below.
- **Announced size**: `audit.sight.spike`, the size of a spike of one value that should be
  seen 9 times out of 10.

People's marks are the reference. They are not proof that a value was wrong.

## The trial on new data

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
| healthy values left out, `vouched` | 1.83% (0.50 to 3.55) | 1.99% (1.34 to 2.76) | not marked |
| healthy values left out, Hampel, helped | 0.53% (0.09 to 1.02) | 0.22% (0.11 to 0.37) | not marked |
| faults of one value, found by `vouched` | 13 of 21 | none marked | not marked |
| faults of one value, found by Hampel, helped | 13 of 21 | none marked | not marked |

**The announced size: passed on two sets of three.** Spikes of that size were added to
healthy values. In each of the 286 series where this could be done, at least 80% were seen.
The 13 others are flows of SKAB. In one, the spike check is off. In 12, too many values were
marked to leave a quiet place for a spike.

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
its first column, carbon monoxide:

```text
CO(GT)
9357 samples over 390 days, 81.8% good
81.8% of the time was really measured

Found
  may mean "nothing": 1683
  spike: 21

Without what was found
  mean: 2.14 instead of -34.2
  lowest: 0.1 instead of -200
```

Further down, it asks: "-200 appears 1683 times, far from every other value. Is it a code
for "nothing", the end of the scale, or a real value?"

| Mean of the column | As it is | `vouched` | -200 left out by hand |
|---|---:|---:|---:|
| carbon monoxide, mg/m³ | -34.21 | 2.14 | 2.15 |
| nitrogen oxides, ppb | 168.6 | 245.8 | 246.9 |
| nitrogen dioxide, µg/m³ | 58.1 | 113.0 | 113.1 |
| temperature, °C | 9.78 | 18.31 | 18.32 |
| relative humidity, % | 39.49 | 49.21 | 49.23 |

### What changed since

The flow of SKAB is now read as it is. When more than one value in 20 would be marked, and
half of them are values the signal takes often, the usual change from one value to the next
becomes the smallest noise allowed. It has to stay within what the other values cover, or
frequent faults would hide themselves.

SKAB then gives 0.20% of healthy values left out (0.11 to 0.31). The announced size is seen
91.2% of the time, now in 279 of its 280 series, and half of it 38% of the time. The other
two sets do not change.

These are no longer blind figures. All the sets of this page have now helped to choose the
rules, and the next trial will need new ones.

## The river and the orchard

These two helped to choose the rules from the start. Expect a little less from your own
sensors.

- **River**: the water of the Logan River in Utah, 5 quantities at 5 places, every 15
  minutes from 2020 to 2024. 25 series, 4.4 million values, 2,765 of them in faults.
- **Orchard**: the soil of a pecan orchard in Texas, every 5 minutes from 2021 to 2023.
  60 series, 11.2 million values, 11,461 of them in faults. 77% of these come from one
  probe, and 39 series have none.

| River | no check | 3 standard deviations | Hampel | Hampel, helped | vouched | vouched, live |
|---|---:|---:|---:|---:|---:|---:|
| faults of one value, found | 0% | 3% | 69% | 61% (38 to 70) | 67% (49 to 75) | 66% |
| runs of 2 or 3, found whole | 0% | 5% | 29% | 26% (18 to 33) | 35% (27 to 45) | 35% |
| healthy values left out | 0% | 0.46% | 2.25% | 0.12% (0.06 to 0.18) | 0.29% (0.23 to 0.34) | 0.24% |
| 774 days with a fault: wrong or lost | 63% | 61% | 23% | 24% (19 to 28) | 20% (14 to 25) | 22% |
| 42,462 healthy days: changed or lost | 0% | 0.8% | 2.6% | 1.8% (0.8 to 2.9) | 2.2% (1.2 to 3.4) | 2.3% |

| Orchard | no check | 3 standard deviations | Hampel | Hampel, helped | vouched | vouched, live |
|---|---:|---:|---:|---:|---:|---:|
| faults of one value, found | 0% | 0% | 89% | 86% (47 to 89) | 90% (47 to 93) | 85% |
| runs of 2 or 3, found whole | 0% | 0% | 50% | 49% (15 to 51) | 74% (13 to 77) | 64% |
| healthy values left out | 0% | 0.40% | 6.24% | 0.43% (0.22 to 0.71) | 0.66% (0.34 to 1.08) | 0.73% |
| 469 days with a fault: wrong or lost | 82% | 82% | 40% | 35% (31 to 43) | 35% (29 to 60) | 37% |
| 36,094 healthy days: changed or lost | 0% | 0.7% | 11.6% | 2.0% (1.0 to 3.2) | 2.6% (1.5 to 4.0) | 2.6% |

A day is wrong when its highest value, its lowest or its mean moves by more than a tenth of
a usual day's range. It is lost when half of its values are gone.

As a filter, `vouched` does about as well as the helped Hampel. It leaves out more healthy
values, and most of the other gaps are smaller than their margins.

### Let a filter clean alone, or look first?

Days with a fault are rare. So a filter that runs alone puts a few days right and spoils
more of them:

| Days left wrong by faults of 1 to 3 values | River | Orchard |
|---|---:|---:|
| no check | 484 | 385 |
| `vouched` alone | 1,099 | 1,084 |
| `vouched`, once a person has corrected the days of its list | 62 | 82 |
| the same, if this person only judges the values marked | 111 | 114 |
| no filter, as many days chosen by their largest step | 171 | 106 |
| no filter, as many days chosen by their farthest values | 138 | 155 |
| Hampel, helped, once its own list is read | 94 | 73 |

The list takes 14 days a year for one river sensor, and 19 for one in the orchard. The two
rules without a filter take one line of code each. The first sorts the days by their largest
change between two values, the second by the distance between their extreme values and the
next ones.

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

| Signal | Size | 3 standard deviations | Hampel | Hampel, helped | vouched |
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
  of the time. The 300 is doubted as a possible code, with a question.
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
of files with the columns `time,value,fault`: your own, or oddwater and SKAB once written
that way.

The trial on new data was run once, with a tool of its own and the code of that day. The
last command counts the same things. It draws its places on its own, so its shares can differ
by a point.

## Where the data come from

- River: Kahrizi, E., Horsburgh, J. S. (2026). *Developing Testing Datasets for
  Benchmarking Automated QC Algorithm Performance*. HydroShare, CC BY 4.0.
  <https://doi.org/10.4211/hs.61a71043bc5240bea4baf3ec18872e9d>
- Orchard: Jin, L., Darrouzet-Nardi, A. (2026). *Drylands critical zone project: Soil sensor
  data in an irrigated pecan orchard of western Texas 2021-2023*. HydroShare,
  CC BY 4.0. <https://doi.org/10.4211/hs.760ee7dd79ec4d819fc106aed1e79f0a>
- oddwater: Talagala, P. D., Hyndman, R. J., Leigh, C., Mengersen, K., Smith-Miles, K.
  (2019). *A feature-based framework for detecting technical outliers in water-quality data
  from in situ sensors*. <https://arxiv.org/abs/1902.06351>
- SKAB: Katser, I. D., Kozitsin, V. O. (2020). *Skoltech Anomaly Benchmark*. Kaggle.
  <https://doi.org/10.34740/KAGGLE/DSV/1693952>
- Air Quality: De Vito, S. (2008). *Air Quality*. UCI Machine Learning Repository.
  <https://doi.org/10.24432/C59K5F>

The authors of these data have no part in this package, and none of their files is in it.
