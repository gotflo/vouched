# vouched

[![tests](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=tests)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![npm](https://img.shields.io/npm/v/%40gotflo%2Fvouched?label=npm)](https://www.npmjs.com/package/@gotflo/vouched)
[![types](https://img.shields.io/npm/types/%40gotflo%2Fvouched)](https://www.npmjs.com/package/@gotflo/vouched)

**Catches bad sensor readings before they reach your averages, your charts and your alerts.**

A sensor jumps, freezes, goes silent, or writes -127 when its probe comes loose. One value
like that is enough to spoil an average, set a false record or trigger an alert for nothing.
`vouched` learns what is normal for each sensor. It leaves out what is surely wrong and
keeps what is only doubtful, with a mark. Each time, it gives the reason. There is usually
nothing to set.

Use it for outlier detection, anomaly detection and quality control on time series from sensors
and connected devices (Internet of Things, IoT): temperature, humidity, pressure, air and water
quality, energy. Your code can take the readings from a file or a database, or live from
Bluetooth or MQTT. All `vouched` needs is each reading and its time.

It works in Node and in the browser, on past data or live. It has no dependencies and never
uses the network, so the readings stay where they are.

[En français](https://github.com/gotflo/vouched/blob/main/packages/vouched_js/README.fr.md)

## Platforms

| | Node 20 and later | Chrome | Firefox | Safari |
|---|:---:|:---:|:---:|:---:|
| Supported | ✅ | ✅ | ✅ | ✅ |

## Start

```shell
npm install @gotflo/vouched
```

```js
import { audit } from '@gotflo/vouched';

// samples: pairs [time, value], with null for a missing value
const result = audit(samples, { source: 'thermometer' });
console.log(result.report());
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
```

This is the start of the report. The rest says where to look first, how small a fault can be
seen in this signal, and why each setting was chosen. The samples are in
[the example](https://github.com/gotflo/vouched/blob/main/packages/vouched_js/example/thermometer.mjs).

A time is a `Date`, milliseconds since 1970, or an ISO string. A missing value is `null`.
For long series, give the columns: `audit({ times, values })`.

Give the samples in the order they were read, oldest or newest first. A time that goes back is
refused, so sort the result of a query before you check it.

## In your code

**Each value has a verdict.** What is surely wrong is refused: its value is `null`, never zero.
What is only doubtful is suspect: it keeps its number, and counts in the mean, except a repeated
time. What the sensor said stays in `raw`. With `leaveOut: 'marked'`, the doubtful values are
left out too. With `'nothing'`, every value stays but a known code, one outside your range, or
a time that goes back.

```js
const r = result.at(30);
r.raw;     // 37.2
r.quality; // 'refused'
r.reasons; // ['spike']
```

**The mean says what it stands on.** Each value counts for the time it covers, and a gap
counts for nothing. With less than half of the time measured, there is no mean. When doubtful
values hold more than a twentieth of it, or clearly move the mean, the mean is suspect too.

```js
const { mean, coverage } = result.summary();
mean.value; // 20.44
coverage;   // 0.82
```

`result.windows(3_600_000)` does the same for each hour.

**It says how small a fault it can see**, in the unit of your signal. So you know what a
clean report is worth.

```js
result.sight.spike; // 0.883: a spike of this size is seen 9 times out of 10
```

**Where to look first.** `result.toReview()` gives the periods, usually days, whose mean,
highest or lowest value depends on a marked value.

**The same checks, live.** A gate learns as the values come in. Use one per sensor.

```js
import { Gate } from '@gotflo/vouched';

const gate = new Gate({ source: 'boiler', min: 0, max: 110 });

// client: an MQTT client, for instance
client.on('message', (topic, message) => {
  for (const r of gate.add(Date.now(), parseFloat(message))) {
    if (r.value !== null) save(r.time, r.value, r.quality);
  }
});
```

Each verdict comes three readings late, since a spike only shows once the signal has come
back. `gate.tick(Date.now())` hands over the last ones when the sensor goes silent. For an
async stream, write `for await (const r of gate.follow(stream))`.

**Questions, when the data cannot tell.** `result.rules.questions` holds what only you can
answer: is -200 a code from the manufacturer? Are these peaks faults, or a door that opens?

**What was learned can be kept.** `result.rules` is plain JSON. Save it, add what you know,
and give it back.

```js
import { adjustRules, Gate } from '@gotflo/vouched';

const rules = adjustRules(result.rules, { min: -20, max: 50 });
const gate = new Gate({ rules });
```

The types for TypeScript are in the package, with a line on each function.

## Tried on real sensors

It is the code of the [Dart package](https://pub.dev/packages/vouched), compiled to
JavaScript. It was tried on 85 sensors in a river and an orchard, 15.5 million readings, then on
154 sensors of another river, whose data I opened only once the rules were frozen. People had
marked the faults.

With nothing to set, it marks 6 to 9 times fewer healthy values than the Hampel filter with its
usual settings. It finds about as many faults of one value in the first two sets, which helped to
choose its rules, and fewer in the new river: 63% against 73%. Tuned by hand on the first two, the
Hampel filter does about as well as `vouched` on all three.

Each day is compared with what it would be without the faults. It is wrong when its mean, its
highest or its lowest value is off by more than a tenth of a usual day's range, or when half of
its values are gone. Only faults of 1 to 3 values count here.

| Days with a wrong result | River | Orchard | New river |
|---|---:|---:|---:|
| no check | 484 | 385 | 4,832 |
| Hampel filter, usual settings | 1,280 | 4,359 | 4,674 |
| `vouched`, left alone | 410 | 386 | 4,741 |
| `vouched`, with `leaveOut: 'marked'` | 1,099 | 1,084 | 3,789 |
| `vouched`, once a person has corrected the days it lists, without a mistake | 62 | 82 | 952 |

When large spikes keep coming back on the same side, it asks if they are real, or if the sensor
is often wrong. In the new river, it asked about 40 sensors, and all 18 turbidity probes were
among them. Answer "often wrong" for these 40 alone, with `leaveOut: 'marked'`, and 3,860 wrong
days are left instead of 4,741. I counted this afterwards. Only someone who knows the sensor
can answer: on the older sets, the same answer would have added 145 wrong days.

The filter of [SaQC](https://git.ufz.de/rdm-software/saqc), a Python package, does as well as
`vouched` left alone on the first two sets once tuned by hand on them, and better in the new
river.

These figures were measured with version 0.4.0. The full results, good and bad, are on
[their page](https://github.com/gotflo/vouched/blob/main/packages/vouched/doc/results.md).
Each version is compared with the Dart package, value by value, before it goes out.

**Tell it what is possible, and the 0 of a lost signal stays out of the mean.** Here are 14 minutes
of a real heart rate, from an optical armband. Three times it had no reading and sent 0, for two
minutes in all. A plain mean gives 54.9 bpm. With `min: 20, max: 250`, `vouched` gives 63.8, and a
chest strap worn at the same time gives 64.8 over the same seconds. With nothing set, `vouched`
keeps the zeros and asks what they mean.

![A real heart rate over 14 minutes. Three stretches at 0 are named out of range on the curve, the longest one lasts 1.5 minutes. The mean is 64 bpm, the raw one 55.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/heart_rate.png)

The picture is drawn by [vouched_chart](https://pub.dev/packages/vouched_chart), for Flutter. The
[code](https://github.com/gotflo/vouched/blob/main/packages/vouched_js/example/heart_rate.mjs) and the
[recording](https://github.com/gotflo/vouched/blob/main/packages/vouched/example/heart_rate.csv) are in the repository.

## Good to know

- It marks and explains. It does not smooth the signal or fill the gaps.
- It needs 30 readings to learn from a file, and 60 before it judges live.
- One sensor alone cannot show a slow drift or a steady error.
- Rare events of a single reading look like faults. If your sensor is there to see them, such
  as shocks, rain or a door that opens, use `leaveOut: 'nothing'`.
- It has not been tried in Firefox or Safari yet.
- It is not made for medical or safety decisions.
- It weighs less than 70 KB compressed. On my computer, it checks more than 50,000 readings
  per second after the fact, and more than 25,000 live.

Does it get your sensor wrong? [Tell me](https://github.com/gotflo/vouched/issues), with a
few lines of the file if you can.

## License

BSD 3-Clause. The compiled code includes parts of the Dart libraries, under the same kind of
license: see `LICENSE-dart`.
