// Draws the pictures of the README, on simulated data:
//   flutter test --update-goldens tool/pictures_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vouched_chart/vouched_chart.dart';

import '../test/signals.dart';

void main() {
  setUpAll(() async {
    final font = FontLoader('Poppins');
    for (final file in Directory('../../google_fonts').listSync()) {
      if (file is! File || !file.path.endsWith('.ttf')) continue;
      font.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await font.load();
  });

  Future<void> draw(
    WidgetTester t,
    String name,
    Size size,
    Widget child, {
    bool dark = false,
  }) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = size * 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'Poppins',
          scaffoldBackgroundColor: Color(dark ? 0xFF0F0A1C : 0xFFF2F5F6),
          brightness: dark ? Brightness.dark : Brightness.light,
          extensions: [
            VouchedStyle(
              background: Color(dark ? 0xFF17102A : 0xFFFFFFFF),
              text: Color(dark ? 0xFFEFEAFC : 0xFF1B1330),
              line: Color(dark ? 0xFF8B5CF6 : 0xFF7C3AED),
            ),
          ],
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: child,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../doc/images/$name.png'),
    );
  }

  final greenhouseAudit = Audit.of(greenhouse(), source: 'Greenhouse');

  testWidgets('the chart, in English', (t) async {
    await draw(
      t,
      'chart',
      const Size(960, 540),
      VouchedChart(greenhouseAudit, unit: '°C', utc: true),
    );
  });

  testWidgets('the chart, in French', (t) async {
    await draw(
      t,
      'chart_fr',
      const Size(960, 540),
      VouchedChart(
        greenhouseAudit,
        title: 'Serre',
        unit: '°C',
        labels: const VouchedLabels.fr(),
        utc: true,
      ),
    );
  });

  testWidgets('on a phone, in the dark', (t) async {
    await draw(
      t,
      'phone',
      const Size(390, 832),
      dark: true,
      Column(
        spacing: 12,
        children: [
          VouchedChart(greenhouseAudit, unit: '°C', utc: true, height: 280),
          VouchedRibbon(greenhouseAudit, unit: '°C'),
          VouchedRibbon(
            Audit.of(long(20000, faults: 60), source: 'Flow'),
            unit: 'L/min',
          ),
        ],
      ),
    );
  });
}
