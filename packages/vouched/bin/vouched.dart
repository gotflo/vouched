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

/// Text in UTF-8, in UTF-16, or in the old Windows encoding.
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
    return latin1.decode(bytes);
  }
}
