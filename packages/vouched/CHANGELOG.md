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
