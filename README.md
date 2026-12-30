# vouched

[![tests](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=tests)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![pub](https://img.shields.io/pub/v/vouched?label=vouched&color=blue)](https://pub.dev/packages/vouched)
[![pub](https://img.shields.io/pub/v/vouched_chart?label=vouched_chart&color=blue)](https://pub.dev/packages/vouched_chart)
[![npm](https://img.shields.io/npm/v/%40gotflo%2Fvouched?label=npm)](https://www.npmjs.com/package/@gotflo/vouched)

Catches bad sensor readings before they reach your averages, your charts and your alerts.

It learns what is normal for each sensor, leaves out what is surely wrong, keeps what is only
doubtful with a mark, and gives the reason each time.

Use it for outlier detection, anomaly detection and quality control on time series from sensors
and connected devices (Internet of Things, IoT): temperature, humidity, pressure, air and water
quality, energy. Your code can take the readings from a file or a database, or live from
Bluetooth or MQTT. All `vouched` needs is each reading and its time.

**[Try it in your browser](https://gotflo.github.io/vouched/)** with a file of your own, or with the
example. Your file is read on your computer and is not sent anywhere.

[Lire en français](README.fr.md)

![Three simulated days of a greenhouse: a spike, a stuck value, a gap and a -999 code, each one named by vouched.](packages/vouched/doc/images/signal.png)

## The packages

| Package | For | Install |
|---|---|---|
| [`vouched`](packages/vouched/README.md) | Dart and Flutter | `dart pub add vouched` |
| The `vouched` command | CSV files, with no code to write | `dart pub global activate vouched` |
| [`vouched_chart`](packages/vouched_chart/README.md) | Flutter, to see each fault named on a chart | `flutter pub add vouched_chart` |
| [`@gotflo/vouched`](packages/vouched_js/README.md) | JavaScript and TypeScript, in Node and in the browser | `npm install @gotflo/vouched` |

The JavaScript package is compiled from the Dart code, then compared with it value by value.
The command also comes as a [container image](https://github.com/users/gotflo/packages/container/package/vouched).

## How well it works

On 15.5 million real readings, it finds about as many single faults as the Hampel filter with
its usual settings, and marks 8 to 9 times fewer healthy values, with nothing to set.

Those readings helped to choose its rules, and a Hampel filter tuned by hand on them does about
as well. In a river kept aside, it finds fewer (63% against 73%) and marks 6 times fewer healthy
values. [The results page](packages/vouched/doc/results.md) says how each number was measured.

In 14 minutes of a real heart rate, an optical armband had no reading three times and sent 0, for
two minutes in all. A plain mean gives 55 bpm. With `min: 20, max: 250`, `vouched` gives 64, and a
chest strap worn at the same time gives 65 over the same seconds.

![A real heart rate over 14 minutes. Three stretches at 0 are named out of range on the curve, the longest one lasts 1.5 minutes. The mean is 64 bpm, the raw one 55.](packages/vouched_chart/doc/images/heart_rate.png)

[The recording and the code](packages/vouched/example/heart_rate.dart) are in the examples.

## Work on the code

| Command | What it does |
|---|---|
| `cd packages/vouched && dart pub get && dart test` | Tests `vouched` |
| `cd packages/vouched_chart && flutter pub get && flutter test` | Tests the chart |
| `cd packages/vouched_js && npm run build && npm test` | Compiles the JavaScript package (it takes Dart too) and tests it |
| `cd demo && npm run build && npm test` | Builds the demo page in `demo/dist` and tests it, once the JavaScript package is compiled |

Does it get your sensor wrong? [Open an issue](https://github.com/gotflo/vouched/issues) with the
report, and a few lines of the file if you can, without names or places.

## Good to know

- It marks and explains. It does not smooth the signal or fill the gaps.
- One sensor alone cannot show a slow drift or a steady error.
- It has not been tried yet on an iPhone, nor in Firefox or Safari.
- It is not made for medical or safety decisions.

## License

BSD 3-Clause. The Poppins font, used to draw the pictures, is under the
[SIL Open Font License](google_fonts/OFL.txt).
