## 0.2.0

Measured on two public sets of real sensors, whose errors people had corrected by hand
(see the README), from 0.1.0 to 0.2.0:

| | River | Orchard |
|---|---:|---:|
| days with a fault, wrong result | 24% to 22% | 48% to 37% |
| good values left out | 0.50% to 0.26% | 0.80% to 0.58% |
| large faults found | 67% to 76% | 91% to 93% |
| small faults found | 16% to 24% | 38% to 63% |
| healthy days, result changed | 1.2% to 1.9% | 1.7% to 2.0% |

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
