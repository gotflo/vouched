import 'dart:convert';
import 'dart:io';

import 'package:vouched/src/cli/command.dart';
import 'package:vouched/src/cli/table.dart';

Future<void> main(List<String> args) async {
  try {
    exitCode = await _run(Options.parse(args));
  } on TableException catch (e) {
    stderr.writeln(e);
    exitCode = 2;
  } on FileSystemException catch (e) {
    stderr.writeln('${e.path}: ${e.osError?.message ?? e.message}');
    exitCode = 2;
  } on Object catch (e) {
    // Whatever happens, a script gets a line and a code, not a stack.
    stderr.writeln('This file could not be read: $e');
    exitCode = 2;
  }
}

Future<int> _run(Options o) async {
  if (o.showVersion) {
    stdout.writeln('vouched $version');
    return 0;
  }
  final file = o.file;
  if (o.help || file == null) {
    (o.help ? stdout : stderr).writeln(usage);
    return o.help ? 0 : 2;
  }
  final out = o.flags == null ? null : File(o.flags!);
  if (out != null && out.existsSync()) {
    throw TableException('${out.path} already exists. Nothing was written.');
  }
  final bytes = file == '-'
      ? [for (final part in await stdin.toList()) ...part]
      : await File(file).readAsBytes();
  final report = Report.of(decode(bytes), o);
  if (out != null) {
    final sink = out.openWrite();
    report.flags.forEach(sink.writeln);
    await sink.close();
  }
  stdout.writeln(o.json ? report.toJson() : report);
  return report.exitCode;
}

/// What Windows-1252 puts from 0x80 to 0x9F, where Latin-1 has nothing to show.
const _windows = [
  0x20AC, 0x81, 0x201A, 0x192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x2C6, 0x2030, 0x160, 0x2039, 0x152, 0x8D, 0x17D, 0x8F,
  0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0x2DC, 0x2122, 0x161, 0x203A, 0x153, 0x9D, 0x17E, 0x178,
];

/// Text in UTF-8, in UTF-16, or in Windows-1252, as older spreadsheets write.
String decode(List<int> bytes) {
  if (bytes.length >= 2) {
    final little = bytes[0] == 0xFF && bytes[1] == 0xFE;
    if (little || bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          little ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1],
      ]);
    }
  }
  // The same, without its mark: every other byte of plain text is zero.
  final some = bytes.take(400).toList();
  for (final odd in [1, 0]) {
    final zeros = [
      for (var i = odd; i < some.length; i += 2)
        if (some[i] == 0) i,
    ].length;
    if (zeros > 0.4 * some.length) {
      return decode([
        if (odd == 1) ...[0xFF, 0xFE] else ...[0xFE, 0xFF],
        ...bytes,
      ]);
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes([
      for (final b in bytes) b >= 0x80 && b < 0xA0 ? _windows[b - 0x80] : b,
    ]);
  }
}
