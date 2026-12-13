// Prüft die Frage vor dem Teilen: bei nur Videos gar keine Frage, sonst Vorschau, Wahl und Merken.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pictscher/api.dart';
import 'package:pictscher/galerie/eintrag.dart';
import 'package:pictscher/galerie/teilen.dart';
import 'package:pictscher/speicher.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Öffnet die Frage über einen Knopf und merkt sich die Antwort.
Future<List<bool?>> _knopf(WidgetTester tester, Api api, List<Eintrag> eintraege) async {
  final antworten = <bool?>[];
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (c) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => antworten.add(await teilenWahl(c, api, eintraege)),
            child: const Text('los'),
          ),
        ),
      ),
    ),
  ));
  return antworten;
}

/// Tippt auf «los» und wartet, bis die Vorschau (oder ihr Fehlen) da ist und das Fenster ruht.
/// Die Vorschau rechnet in einem eigenen Isolate, darum läuft dazwischen echte Zeit.
Future<void> _oeffnen(WidgetTester tester) async {
  await tester.tap(find.text('los'));
  await tester.pump(const Duration(milliseconds: 300));
  bool fertig() => find.byType(Image).evaluate().isNotEmpty || find.text('Keine Vorschau möglich.').evaluate().isNotEmpty;
  for (var i = 0; i < 50 && !fertig(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  late Api api;
  late Directory ordner;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api = Api(await Speicher.laden());
    ordner = await Directory.systemTemp.createTemp('teilen_test');
  });

  tearDown(() async {
    try {
      await ordner.delete(recursive: true);
    } on FileSystemException {
      // Windows gibt die Datei manchmal erst etwas später frei; liegt im Temp-Ordner
    }
  });

  testWidgets('nur Videos: keine Frage, gleich das Original', (tester) async {
    final antworten = await _knopf(tester, api, [Eintrag(datei: File('${ordner.path}/clip.mp4'))]);
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    expect(find.text('Optimiert'), findsNothing);
    expect(antworten, [false]);
  });

  testWidgets('Foto: Vorschau, Optimiert wählen, beim nächsten Mal vorgewählt', (tester) async {
    // Handy hochkant
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final foto = File('${ordner.path}/foto.jpg');
    final bild = img.Image(width: 60, height: 40);
    for (final p in bild) {
      p.setRgb(30 + p.x, 30 + p.y, 40);
    }
    await tester.runAsync(() => foto.writeAsBytes(img.encodeJpg(bild)));
    final eintraege = [Eintrag(datei: foto), Eintrag(datei: File('${ordner.path}/clip.mp4'))];
    final antworten = await _knopf(tester, api, eintraege);

    await _oeffnen(tester);
    expect(find.text('Wie soll das Foto rausgehen?'), findsOneWidget);
    expect(find.text('Das Video geht immer im Original.'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('Optimiert'));
    await tester.pumpAndSettle();
    expect(find.textContaining('automatisch verbessert'), findsOneWidget);
    await tester.tap(find.text('Teilen'));
    await tester.pumpAndSettle();
    expect(antworten, [true]);
    expect(api.speicher.teilenOptimiert, isTrue);

    // Nochmals öffnen: Optimiert ist schon gewählt; Abbrechen gibt null
    await _oeffnen(tester);
    final knopf = tester.widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>));
    expect(knopf.selected, {true});
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(antworten, [true, null]);
  });

  testWidgets('Handy quer: alles erreichbar, nichts läuft über', (tester) async {
    tester.view.physicalSize = const Size(2340, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final antworten = await _knopf(tester, api, [Eintrag(datei: File('${ordner.path}/fehlt.jpg'))]);
    await _oeffnen(tester);
    expect(find.text('Keine Vorschau möglich.'), findsOneWidget);
    await tester.ensureVisible(find.text('Teilen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Teilen'));
    await tester.pumpAndSettle();
    expect(antworten, [false]);
  });
}
