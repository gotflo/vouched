import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// A middle taken many times over a few values, with no allocation.
final class Middle {
  final _held = Float64List(32);
  int _n = 0;

  void clear() => _n = 0;

  void add(double v) {
    if (v.isNaN) return;
    var j = _n++;
    while (j > 0 && _held[j - 1] > v) {
      _held[j] = _held[j - 1];
      j--;
    }
    _held[j] = v;
  }

  double get value =>
      _n == 0 ? double.nan : (_held[(_n - 1) ~/ 2] + _held[_n ~/ 2]) / 2;
}

/// The place [k] of a list of [n] values. Past an end, the series is folded.
int folded(int k, int n) => k < 0
    ? -k
    : k >= n
    ? 2 * n - 2 - k
    : k;

double medianOf(Iterable<double> v) {
  final s = [
    for (final x in v)
      if (!x.isNaN) x,
  ]..sort();
  return s.isEmpty
      ? double.nan
      : (s[(s.length - 1) ~/ 2] + s[s.length ~/ 2]) / 2;
}

/// The runs of true values. With their [place], a missing sample cuts a run.
Iterable<(int, int)> runsOf(List<bool> v, [List<int>? place]) sync* {
  var from = 0;
  for (var i = 0; i < v.length; i++) {
    if (!v[i]) continue;
    if (i == 0 || !v[i - 1]) from = i;
    final next = i + 1;
    if (next < v.length &&
        v[next] &&
        (place == null || place[next] == place[i] + 1)) {
      continue;
    }
    yield (from, next);
    from = next;
  }
}

/// What people decided of each value, and how far it stands from the middle of
/// its neighbours, in usual noise. In [long] are the values taken out or
/// corrected in runs of more than 3.
typedef Truth = ({
  List<bool> fault,
  List<bool> long,
  List<bool> healthy,
  Float64List far,
  double noise,
});

abstract class Series {
  Series(this.name, this.allTimes, this.all)
    : place = [
        for (var i = 0; i < all.length; i++)
          if (all[i].isFinite) i,
      ] {
    x = Float64List.fromList([for (final i in place) all[i]]);
  }

  final String name;

  /// Every sample, NaN when missing.
  final List<int> allTimes;
  final Float64List all;

  /// Where the finite values are, and these values.
  final List<int> place;
  late final Float64List x;

  /// The day of a value, in UTC.
  int day(int k) => allTimes[place[k]] ~/ 86400000000;

  /// What people took out or corrected, and what stays unsure.
  (List<List<bool>> taken, List<bool> unsure) corrections(double noise);

  /// Whether people said anything against this sample.
  bool isDoubted(int i);

  Truth truth() {
    final n = x.length;
    final middle = Middle();
    final off = Float64List(n);
    for (var k = 0; k < n; k++) {
      middle.clear();
      for (var j = k - 3; j <= k + 3; j++) {
        if (j != k) middle.add(x[folded(j, n)]);
      }
      off[k] = (x[k] - middle.value).abs();
    }
    final tiny = x.fold(0.0, (a, v) => math.max(a, v.abs())) * 1e-12;
    final noise = medianOf(off.where((d) => d > tiny));
    final far = Float64List(all.length);
    for (final (k, i) in place.indexed) {
      far[i] = noise.isNaN ? 0 : off[k] / noise;
    }
    final (taken, unsure) = corrections(noise);
    final fault = List.filled(all.length, false);
    final long = List.filled(all.length, false);
    for (final t in taken) {
      for (final (from, to) in runsOf(t)) {
        (to - from > 3 ? long : fault).fillRange(from, to, true);
      }
    }
    for (final (from, to) in runsOf(fault).toList()) {
      if (far.sublist(from, to).reduce(math.max) < 5) {
        fault.fillRange(from, to, false);
      }
    }
    final near = List.filled(all.length, false);
    for (var i = 0; i < all.length; i++) {
      if (!all[i].isNaN && !fault[i] && !taken.any((t) => t[i])) continue;
      near.fillRange(math.max(0, i - 3), math.min(all.length, i + 4), true);
    }
    return (
      fault: [for (final i in place) fault[i]],
      long: [for (final i in place) long[i] && !fault[i]],
      healthy: [for (final i in place) !near[i] && !unsure[i]],
      far: Float64List.fromList([for (final i in place) far[i]]),
      noise: noise,
    );
  }
}

/// The raw value and the one corrected by technicians, every 15 minutes, for five
/// years, five quantities and five places.
final class River extends Series {
  River(super.name, super.times, super.all, this.corrected, this.kind);

  final Float64List corrected;
  final List<int> kind;

  @override
  bool isDoubted(int i) => corrected[i].isNaN || kind[i] != 0;

  @override
  (List<List<bool>>, List<bool>) corrections(double noise) {
    final n = all.length;
    final gap = Float64List.fromList([
      for (var i = 0; i < n; i++) all[i] - corrected[i],
    ]);
    final middle = Middle();
    double around(int i) {
      middle.clear();
      for (var j = i - 5; j <= i + 5; j++) {
        middle.add(gap[folded(j, n)]);
      }
      return middle.value;
    }

    // A drift is corrected smoothly. A fault stands out from the corrections
    // around it.
    final out = [for (var i = 0; i < n; i++) (gap[i] - around(i)).abs()];
    const calibration = 2;
    final moved = [for (final d in out) d > 5 * noise];
    final removed = [
      for (var i = 0; i < n; i++) all[i].isFinite && corrected[i].isNaN,
    ];
    final unsure = [for (var i = 0; i < n; i++) out[i].isNaN || out[i] > noise];
    for (final t in [moved, removed]) {
      for (final (from, to) in runsOf(t).toList()) {
        if (!kind.sublist(from, to).contains(calibration)) continue;
        if (to - from > 3) continue;
        t.fillRange(from, to, false);
        unsure.fillRange(math.max(0, from - 3), math.min(n, to + 3), true);
      }
    }
    return ([moved, removed], unsure);
  }
}

Stream<Series> readRiver(Directory root) async* {
  final years = RegExp(r'^(.+)_(\d{4})$');
  final groups = <String, List<Directory>>{};
  for (final d in root.listSync().whereType<Directory>()) {
    final name = years.firstMatch(d.uri.pathSegments.lastWhere((p) => p != ''));
    if (name != null) (groups[name[1]!] ??= []).add(d);
  }
  if (groups.isEmpty) throw ArgumentError('No series in ${root.path}.');
  for (final name in groups.keys.toList()..sort()) {
    final times = <int>[], raw = <double>[], right = <double>[], kind = <int>[];
    for (final d in groups[name]!..sort((a, b) => a.path.compareTo(b.path))) {
      final file = d.listSync().whereType<File>().firstWhere(
        (f) => f.path.contains('File_2'),
      );
      // The file opens with the list of its labels.
      final lines = const LineSplitter()
          .convert(latin1.decode(file.readAsBytesSync()))
          .skipWhile((l) => !l.contains('QC0'))
          .skip(1);
      for (final l in lines) {
        final c = l.split(',');
        if (c.length < 5) continue;
        times.add(DateTime.parse('${c[0]}Z').microsecondsSinceEpoch);
        raw.add(double.tryParse(c[1]) ?? double.nan);
        right.add(double.tryParse(c[2]) ?? double.nan);
        kind.add((double.tryParse(c.last) ?? 0).toInt());
      }
    }
    yield River(
      name,
      times,
      Float64List.fromList(raw),
      Float64List.fromList(right),
      kind,
    );
  }
}

/// Soil sensors read every 5 minutes, where each value was approved or taken out
/// by hand.
final class Orchard extends Series {
  Orchard(super.name, super.times, super.all, this.flags);

  static const approved = 1, takenOut = -2;
  final List<int> flags;

  @override
  bool isDoubted(int i) => flags[i] == takenOut;

  @override
  (List<List<bool>>, List<bool>) corrections(double noise) => (
    [
      [
        for (var i = 0; i < flags.length; i++)
          all[i].isFinite && flags[i] == takenOut,
      ],
    ],
    [for (final f in flags) f != approved],
  );
}

Stream<Series> readOrchard(Directory root) async* {
  for (final site in ['coarse', 'fine']) {
    final file = root.listSync().whereType<File>().firstWhere(
      (f) => f.path.contains('pecan_${site}_qc.csv'),
    );
    // Some browsers unzip the file and leave its name as it was.
    final head = (await file.openRead(0, 2).first);
    final zipped = head[0] == 0x1f && head[1] == 0x8b;
    final bytes = zipped
        ? file.openRead().transform(gzip.decoder)
        : file.openRead();
    List<String>? titles;
    final times = <int>[];
    final columns = <(String, int, List<double>, List<int>)>[];
    final places = <int>[];
    await for (final l
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      final c = l.split(',');
      if (titles == null) {
        titles = c;
        for (final (i, t) in c.indexed) {
          // The eosfd instrument is left out: people approved almost none of it.
          if (!t.endsWith('_qcflag') || t.startsWith('eosfd')) continue;
          final name = t.substring(0, t.length - 7);
          places.add(c.indexOf(name));
          columns.add(('$site $name', i, [], []));
        }
        continue;
      }
      // One of the two files leaves the Z out.
      final said = c[0].endsWith('Z') ? c[0] : '${c[0]}Z';
      final t = DateTime.parse(said).microsecondsSinceEpoch;
      if (times.isNotEmpty && times.last == t) continue;
      times.add(t);
      for (final (k, (_, flag, values, flags)) in columns.indexed) {
        values.add(double.tryParse(c[places[k]]) ?? double.nan);
        flags.add(int.tryParse(c[flag]) ?? 0);
      }
    }
    for (final (name, _, values, flags) in columns) {
      yield Orchard(name, times, Float64List.fromList(values), flags);
    }
  }
}

/// Any series whose faults someone marked: `time,value,fault`, with a line of
/// titles. The fault is 0 or 1, or 2 when they only doubted or corrected it.
final class Marked extends Series {
  Marked(super.name, super.times, super.all, this.wrong, this.doubted);

  /// Taken out by people, or at least doubted or corrected.
  final List<bool> wrong, doubted;

  @override
  bool isDoubted(int i) => doubted[i];

  @override
  (List<List<bool>>, List<bool>) corrections(double noise) => (
    [
      [for (var i = 0; i < wrong.length; i++) all[i].isFinite && wrong[i]],
    ],
    doubted,
  );
}

Stream<Series> readMarked(Directory root) async* {
  final files = [
    for (final f in root.listSync().whereType<File>())
      if (f.path.endsWith('.csv')) f,
  ]..sort((a, b) => a.path.compareTo(b.path));
  if (files.isEmpty) throw ArgumentError('No CSV file in ${root.path}.');
  for (final file in files) {
    final times = <int>[], values = <double>[];
    final wrong = <bool>[], doubted = <bool>[];
    for (final l in file.readAsLinesSync().skip(1)) {
      final c = l.split(',');
      if (c.length < 3) continue;
      final t = DateTime.parse(c[0]);
      times.add(
        (t.isUtc ? t : DateTime.parse('${c[0]}Z')).microsecondsSinceEpoch,
      );
      values.add(double.tryParse(c[1]) ?? double.nan);
      wrong.add(c[2].trim() == '1');
      doubted.add(const {'1', '2'}.contains(c[2].trim()));
    }
    final name = file.uri.pathSegments.last;
    yield Marked(
      name.substring(0, name.length - 4),
      times,
      Float64List.fromList(values),
      wrong,
      doubted,
    );
  }
}
