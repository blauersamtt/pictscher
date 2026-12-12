// Prüft die Rechnungen des Bildeditors: Farbmatrix, Tonkurve, Geometrie, Rahmen, Verlauf und das Endbild.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:pictscher/editor/bausteine.dart';
import 'package:pictscher/editor/editor.dart';
import 'package:pictscher/editor/farbmatrix.dart';
import 'package:pictscher/editor/geometrie.dart';
import 'package:pictscher/editor/modell.dart';
import 'package:pictscher/editor/rendern.dart';

Matcher _nahe(Rect r, [double t = 1e-9]) => predicate<Rect>(
      (x) =>
          (x.left - r.left).abs() < t &&
          (x.top - r.top).abs() < t &&
          (x.right - r.right).abs() < t &&
          (x.bottom - r.bottom).abs() < t,
      'ungefähr $r',
    );

/// Kleines Testbild: links rot, rechts blau, als JPEG.
Uint8List _testJpeg(int w, int h, {int? ausrichtung, img.Color? farbe}) {
  final bild = img.Image(width: w, height: h);
  for (final p in bild) {
    if (farbe != null) {
      p.setRgb(farbe.r, farbe.g, farbe.b);
    } else {
      p.setRgb(p.x < w / 2 ? 220 : 20, 40, p.x < w / 2 ? 20 : 220);
    }
  }
  if (ausrichtung != null) bild.exif.imageIfd.orientation = ausrichtung;
  return img.encodeJpg(bild, quality: 95);
}

img.Image _lesen(Uint8List jpeg) => img.decodeJpg(jpeg)!;

void main() {
  group('Farbmatrix', () {
    test('Einheit ändert nichts, auch verkettet', () {
      expect(istEinheit(verketten(einheitsMatrix, einheitsMatrix)), isTrue);
      expect(farbeRechnen(einheitsMatrix, 10, 120, 250), [10, 120, 250, 255]);
    });

    test('verketten wendet erst innen, dann aussen an', () {
      final verschieben = kanaele(versatz: 10);
      final doppelt = kanaele(r: 2, g: 2, b: 2);
      // erst +10, dann ×2  →  (50 + 10) × 2 = 120
      expect(farbeRechnen(verketten(doppelt, verschieben), 50, 50, 50)[0], 120);
      // erst ×2, dann +10  →  50 × 2 + 10 = 110
      expect(farbeRechnen(nacheinander([doppelt, verschieben]), 50, 50, 50)[0], 110);
    });

    test('Belichtung +100 ist eine Blende heller', () {
      final m = anpassungsMatrix({Anpassung.belichtung: 100});
      expect(farbeRechnen(m, 60, 60, 60).take(3), [120, 120, 120]);
    });

    test('Sättigung −100 macht grau', () {
      final f = farbeRechnen(anpassungsMatrix({Anpassung.saettigung: -100}), 200, 50, 10);
      expect(f[0], f[1]);
      expect(f[1], f[2]);
    });

    test('Kontrast hält die Mitte fest', () {
      final f = farbeRechnen(anpassungsMatrix({Anpassung.kontrast: 80}), 128, 128, 128);
      expect((f[0] - 128).abs(), lessThanOrEqualTo(1));
    });

    test('Wärme macht rötlicher, Tönung grüner oder magenta', () {
      final warm = farbeRechnen(anpassungsMatrix({Anpassung.waerme: 100}), 100, 100, 100);
      expect(warm[0], greaterThan(warm[2]));
      final gruen = farbeRechnen(anpassungsMatrix({Anpassung.toenung: -100}), 100, 100, 100);
      expect(gruen[1], greaterThan(gruen[0]));
    });

    test('Schwarzpunkt: positiv macht Dunkles schwarz, Weiss bleibt', () {
      final m = anpassungsMatrix({Anpassung.schwarzpunkt: 100});
      expect(farbeRechnen(m, 30, 30, 30)[0], 0);
      expect(farbeRechnen(m, 255, 255, 255)[0], 255);
    });

    test('ohne Änderungen ist die Vorschau die Einheit', () {
      expect(istEinheit(vorschauMatrix(const Bearbeitung())), isTrue);
    });

    test('Filterstärke 0 ist ohne Wirkung, 1 der volle Filter', () {
      for (final f in Filter.values) {
        expect(istEinheit(filterMatrix(f, 0)), isTrue, reason: f.name);
      }
      final sw = farbeRechnen(filterMatrix(Filter.schwarzweiss, 1), 200, 40, 90);
      expect(sw[0], sw[1]);
      expect(sw[1], sw[2]);
      for (final f in Filter.values.skip(1)) {
        expect(istEinheit(filterMatrix(f, 1)), isFalse, reason: f.name);
      }
    });

    test('Lichter und Schatten nur in der Vorschau als Matrix', () {
      expect(istEinheit(anpassungsMatrix({Anpassung.lichter: 50}, vorschau: false)), isTrue);
      expect(istEinheit(anpassungsMatrix({Anpassung.lichter: 50})), isFalse);
    });
  });

  group('Tonkurve', () {
    test('ohne Werte keine Kurve', () => expect(tonKurve(0, 0), isNull));

    test('steigt immer und lässt die passenden Enden stehen', () {
      for (final (l, s) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0), (0.6, -0.4)]) {
        final k = tonKurve(l, s)!;
        for (var i = 1; i < 256; i++) {
          expect(k[i], greaterThanOrEqualTo(k[i - 1]), reason: 'l=$l s=$s bei $i');
        }
      }
      expect(tonKurve(1, 0)![0], 0); // Lichter lassen Schwarz
      expect(tonKurve(0, -1)![255], 255); // Schatten lassen Weiss
      expect(tonKurve(0, 1)![40], greaterThan(40)); // Schatten heller
      expect(tonKurve(-1, 0)![220], lessThan(220)); // Lichter dunkler
    });
  });

  group('Geometrie', () {
    test('Arbeitsraum dreht Breite und Höhe bei ungeraden Vierteldrehungen', () {
      expect(arbeitsGroesse(const Size(40, 30), 1), const Size(30, 40));
      expect(arbeitsGroesse(const Size(40, 30), 2), const Size(40, 30));
    });

    test('Zoom für die Feindrehung', () {
      const ganz = Rect.fromLTRB(0, 0, 1, 1);
      expect(zoomFuerDrehung(ganz, 1.5, 0), 1);
      expect(zoomFuerDrehung(ganz, 1, 45), closeTo(math.sqrt2, 1e-9));
      expect(zoomFuerDrehung(ganz, 1.5, 10), greaterThan(1));
      // Ein kleiner Ausschnitt in der Mitte braucht keinen Zoom
      expect(zoomFuerDrehung(const Rect.fromLTRB(0.4, 0.4, 0.6, 0.6), 1.5, 20), 1);
    });

    test('nach Drehen und Zoomen liegen alle Ecken des Ausschnitts im Bild', () {
      const arbeit = Size(400, 300);
      for (final winkel in [-45.0, -12.5, 7.0, 30.0, 45.0]) {
        for (final z in [const Rect.fromLTRB(0, 0, 1, 1), const Rect.fromLTRB(0.1, 0.3, 0.7, 0.9)]) {
          final zoom = zoomFuerDrehung(z, arbeit.width / arbeit.height, winkel);
          for (final e in [z.topLeft, z.topRight, z.bottomLeft, z.bottomRight]) {
            final q = arbeitZuBild(Offset(e.dx * arbeit.width, e.dy * arbeit.height), arbeit, winkel, zoom);
            expect(q.dx, inInclusiveRange(-1e-6, arbeit.width + 1e-6), reason: 'winkel $winkel');
            expect(q.dy, inInclusiveRange(-1e-6, arbeit.height + 1e-6), reason: 'winkel $winkel');
          }
        }
      }
    });

    test('Seitenverhältnis: grösster passender Ausschnitt um die Mitte', () {
      // 4:3-Bild, 1:1 → drei Viertel der Breite, volle Höhe
      final r = verhaeltnisAnwenden(const Rect.fromLTRB(0, 0, 1, 1), 1, 4 / 3);
      expect(r, _nahe(const Rect.fromLTRB(0.125, 0, 0.875, 1)));
      // 16:9 auf ein Hochformat 3:4
      final q = verhaeltnisAnwenden(const Rect.fromLTRB(0, 0, 1, 1), 16 / 9, 3 / 4);
      expect(q.width * 3 / (q.height * 4), closeTo(16 / 9, 1e-9));
      expect(q.left >= 0 && q.top >= 0 && q.right <= 1 + 1e-9 && q.bottom <= 1 + 1e-9, isTrue);
    });

    test('Verhältnisse der Auswahl', () {
      expect(verhaeltnisWert(Seitenverhaeltnis.frei, 1.5), isNull);
      expect(verhaeltnisWert(Seitenverhaeltnis.original, 1.5), 1.5);
      expect(verhaeltnisWert(Seitenverhaeltnis.neunSechzehn, 1.5), 9 / 16);
    });

    test('Ecke ziehen ohne festes Verhältnis', () {
      const r = Rect.fromLTRB(0.2, 0.2, 0.8, 0.8);
      expect(eckeZiehen(r, Ecke.untenRechts, const Offset(0.1, -0.1), seiten: 1), _nahe(const Rect.fromLTRB(0.2, 0.2, 0.9, 0.7)));
      expect(eckeZiehen(r, Ecke.obenLinks, const Offset(-0.5, -0.5), seiten: 1), _nahe(const Rect.fromLTRB(0, 0, 0.8, 0.8)));
      // nicht kleiner als das Minimum, Gegenecke bleibt
      final klein = eckeZiehen(r, Ecke.untenRechts, const Offset(-1, -1), seiten: 1);
      expect(klein.topLeft, const Offset(0.2, 0.2));
      expect(klein.width, closeTo(0.08, 1e-9));
    });

    test('Ecke ziehen mit festem Verhältnis bleibt im Verhältnis und im Bild', () {
      const seiten = 4 / 3;
      final start = verhaeltnisAnwenden(const Rect.fromLTRB(0, 0, 1, 1), 1, seiten);
      for (final d in [const Offset(0.3, 0.05), const Offset(-0.2, 0.4), const Offset(0.9, 0.9), const Offset(-0.9, -0.1)]) {
        for (final e in Ecke.values) {
          final r = eckeZiehen(start, e, d, verhaeltnis: 1, seiten: seiten);
          expect(r.width * seiten / r.height, closeTo(1, 1e-9), reason: '$e $d');
          expect(r.left >= -1e-9 && r.top >= -1e-9 && r.right <= 1 + 1e-9 && r.bottom <= 1 + 1e-9, isTrue, reason: '$e $d $r');
        }
      }
    });

    test('Verschieben bleibt im Bild', () {
      final r = verschieben(const Rect.fromLTRB(0.5, 0.5, 0.9, 0.9), const Offset(0.5, -0.8));
      expect(r, _nahe(const Rect.fromLTRB(0.6, 0, 1, 0.4)));
    });

    test('Vierteldrehung des Ausschnitts: viermal ergibt den Anfang', () {
      const r = Rect.fromLTRB(0.1, 0.2, 0.5, 0.9);
      expect(rechteckVierteldrehen(r), _nahe(const Rect.fromLTRB(0.1, 0.1, 0.8, 0.5)));
      var x = r;
      for (var i = 0; i < 4; i++) {
        x = rechteckVierteldrehen(x);
      }
      expect(x, _nahe(r));
      expect(rechteckSpiegeln(rechteckSpiegeln(r)), _nahe(r));
    });

    test('Drehen und Spiegeln der ganzen Geometrie', () {
      const g = Geometrie(vierteldrehungen: 1, winkel: 12, verhaeltnis: 4 / 5, wahl: Seitenverhaeltnis.vierFuenf);
      final d = vierteldrehen(g);
      expect(d.vierteldrehungen, 2);
      expect(d.verhaeltnis, closeTo(5 / 4, 1e-12));
      final s = spiegeln(g);
      expect(s.vierteldrehungen, 3);
      expect(s.gespiegelt, isTrue);
      expect(s.winkel, -12);
      final zweimal = spiegeln(s);
      expect(zweimal.vierteldrehungen, 1);
      expect(zweimal.gespiegelt, isFalse);
      expect(zweimal.winkel, 12);
    });

    test('Ausgabegrösse', () {
      const g = Geometrie(vierteldrehungen: 1, zuschnitt: Rect.fromLTRB(0, 0, 0.5, 0.25));
      expect(ausgabeGroesse(const Size(4000, 3000), g), const Size(1500, 1000));
      expect(ausgabeGroesse(const Size(4000, 3000), const Geometrie()), const Size(4000, 3000));
    });

    test('Rahmen', () {
      const bild = Size(1000, 800);
      expect(rahmenMasse(Rahmen.ohne, bild).leer, isTrue);
      final w = rahmenMasse(Rahmen.weiss, bild);
      expect(mitRahmen(bild, w), const Size(1080, 880));
      final s = rahmenMasse(Rahmen.sofortbild, bild);
      expect(s.unten, greaterThan(s.oben * 3));
      final l = rahmenMasse(Rahmen.linie, bild);
      expect(mitRahmen(bild, l), bild);
      expect(l.linie, greaterThan(0));
      expect(rahmenMasse(Rahmen.abgerundet, bild).radius, greaterThan(0));
    });

    test('Einpassen: ganz sichtbar und mittig', () {
      final r = einpassen(const Size(400, 400), const Size(200, 100));
      expect(r, const Rect.fromLTWH(0, 100, 400, 200));
    });
  });

  group('Bearbeitung und Verlauf', () {
    test('Regler auf 0 verschwindet, Zurücksetzen nur fürs Werkzeug', () {
      var b = const Bearbeitung().mitWert(Anpassung.kontrast, 20).copyWith(rahmen: Rahmen.weiss);
      expect(b.werte, {Anpassung.kontrast: 20});
      expect(b.veraendert(Werkzeug.anpassen), isTrue);
      b = b.mitWert(Anpassung.kontrast, 0);
      expect(b.werte, isEmpty);
      b = b.mitWert(Anpassung.vignette, 30).zuruecksetzen(Werkzeug.anpassen);
      expect(b.werte, isEmpty);
      expect(b.rahmen, Rahmen.weiss);
      expect(b.unveraendert, isFalse);
      expect(b.zuruecksetzen(Werkzeug.rahmen).unveraendert, isTrue);
    });

    test('Rückgängig und Wiederholen', () {
      const a = Bearbeitung();
      final v = Verlauf(a);
      expect(v.kannZurueck, isFalse);
      final b = a.mitWert(Anpassung.belichtung, 10);
      final c = b.mitWert(Anpassung.belichtung, 20);
      v
        ..merken(b)
        ..merken(c);
      expect(v.zurueck(), same(b));
      expect(v.zurueck(), same(a));
      expect(v.kannZurueck, isFalse);
      expect(v.vor(), same(b));
      // Neuer Schritt verwirft, was vorne lag
      final d = b.copyWith(filter: Filter.retro);
      v.merken(d);
      expect(v.kannVor, isFalse);
      expect(v.zurueck(), same(b));
    });
  });

  group('Endbild', () {
    test('Spiegeln und Vierteldrehung auf Pixeln', () {
      // 2×1: links A, rechts B
      final r = Raster(2, 1, Uint8List.fromList([1, 1, 1, 255, 2, 2, 2, 255]));
      final d = drehenSpiegeln(r, 1, false);
      expect([d.breite, d.hoehe], [1, 2]);
      expect([d.pixel[0], d.pixel[4]], [1, 2]); // im Uhrzeigersinn: A oben, B unten
      final s = drehenSpiegeln(r, 0, true);
      expect([s.pixel[0], s.pixel[4]], [2, 1]);
    });

    test('ohne Änderungen gleich gross', () {
      final aus = _lesen(rendern(RenderAuftrag(original: _testJpeg(40, 20))));
      expect([aus.width, aus.height], [40, 20]);
    });

    test('EXIF-Ausrichtung wird eingerechnet', () {
      final aus = _lesen(rendern(RenderAuftrag(original: _testJpeg(40, 20, ausrichtung: 6))));
      expect([aus.width, aus.height], [20, 40]);
    });

    test('Zuschneiden, Drehen und Rahmen ergeben die erwartete Grösse', () {
      final b = Bearbeitung(
        geometrie: const Geometrie(vierteldrehungen: 1, winkel: 8, zuschnitt: Rect.fromLTRB(0, 0, 1, 0.5)),
        rahmen: Rahmen.weiss,
      );
      final aus = _lesen(rendern(RenderAuftrag.aus(_testJpeg(40, 20), b)));
      // Arbeitsraum 20×40, halbe Höhe → 20×20, Rand je 5 % von 20 = 1
      expect([aus.width, aus.height], [22, 22]);
      expect(ausgabeGroesse(const Size(40, 20), b.geometrie), const Size(20, 20));
    });

    test('Zuschnitt nimmt den richtigen Teil', () {
      final b = Bearbeitung(geometrie: const Geometrie(zuschnitt: Rect.fromLTRB(0, 0, 0.4, 1)));
      final aus = _lesen(rendern(RenderAuftrag.aus(_testJpeg(40, 20), b)));
      expect(aus.width, 16);
      final p = aus.getPixel(8, 10);
      expect(p.r, greaterThan(p.b)); // linke Hälfte ist rot
    });

    test('Schwarzweiss-Filter macht grau, Belichtung heller', () {
      final grau = _lesen(rendern(RenderAuftrag.aus(_testJpeg(16, 16), const Bearbeitung(filter: Filter.schwarzweiss))));
      final p = grau.getPixel(4, 8);
      expect((p.r - p.b).abs(), lessThan(6));
      final dunkel = _testJpeg(16, 16, farbe: img.ColorRgb8(60, 60, 60));
      final hell = _lesen(rendern(RenderAuftrag.aus(dunkel, const Bearbeitung(werte: {Anpassung.belichtung: 100}))));
      expect(hell.getPixel(8, 8).r, closeTo(120, 6));
    });

    test('Verpixeln ändert nur unter dem Strich', () {
      final r = Raster(80, 80);
      for (var i = 0; i < r.pixel.length; i += 4) {
        final x = (i ~/ 4) % 80;
        r.pixel[i] = x * 3; // Verlauf von links nach rechts
        r.pixel[i + 3] = 255;
      }
      final vorher = Uint8List.fromList(r.pixel);
      verpixeln(r, [
        [0.1, 0.1, 0.1, 0.3, 0.1],
      ]);
      // weit weg vom Strich unverändert
      expect(r.pixel[r.stelle(70, 70)], vorher[r.stelle(70, 70)]);
      // unter dem Strich gleiche Farbe innerhalb eines Steins (Stein = 2 Pixel)
      expect(r.pixel[r.stelle(16, 8)], r.pixel[r.stelle(17, 8)]);
    });

    test('Ebene darüber mit vormultipliziertem Alpha', () {
      final r = Raster(1, 1, Uint8List.fromList([100, 100, 100, 255]));
      ebeneDarueber(r, Raster(1, 1, Uint8List.fromList([128, 0, 0, 128])));
      expect(r.pixel[0], closeTo(128 + 100 * 127 / 255, 1));
      expect(r.pixel[1], closeTo(100 * 127 / 255, 1));
    });

    test('Vignette dunkelt die Ecken, nicht die Mitte', () {
      final r = Raster(41, 41);
      r.pixel.fillRange(0, r.pixel.length, 200);
      vignette(r, 1);
      expect(r.pixel[r.stelle(20, 20)], 200);
      expect(r.pixel[r.stelle(0, 0)], lessThan(100));
    });
  });

  group('Oberfläche', () {
    testWidgets('öffnet, wechselt alle Werkzeuge und bricht ohne Änderung ab', (tester) async {
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      Uint8List? ergebnis = Uint8List(1);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => ergebnis = await bildBearbeiten(context, _testJpeg(64, 48)),
                child: const Text('los'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('los'));
      await tester.pump();
      // Bild dekodieren braucht echte Zeit
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(find.byType(Werkzeugleiste), findsOneWidget);
      expect(find.byType(Skala), findsOneWidget);
      for (final w in ['Zuschneiden', 'Filter', 'Rahmen', 'Zeichnen', 'Text', 'Anpassen']) {
        await tester.tap(find.byTooltip(w));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: w);
      }
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.byType(Werkzeugleiste), findsNothing);
      expect(ergebnis, isNull);
    });

    testWidgets('Querformat ohne Überlauf', (tester) async {
      tester.view.physicalSize = const Size(2200, 1080);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: EditorSeite(original: _testJpeg(64, 48))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      for (final w in ['Zuschneiden', 'Filter', 'Zeichnen']) {
        await tester.tap(find.byTooltip(w));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: w);
      }
    });

    testWidgets('Regler, Zeichnung und Rahmen: Speichern liefert ein JPEG in der richtigen Grösse', (tester) async {
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      Uint8List? ergebnis;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => ergebnis = await bildBearbeiten(context, _testJpeg(64, 48)),
                child: const Text('los'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('los'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      // Belichtung hochziehen
      await tester.drag(find.byType(Skala), const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp(r'^\+\d+$')), findsOneWidget);
      // Rahmen wählen
      await tester.tap(find.byTooltip('Rahmen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weisser Rand'));
      await tester.pumpAndSettle();
      // Einen Strich zeichnen
      await tester.tap(find.byTooltip('Zeichnen'));
      await tester.pumpAndSettle();
      final mitte = tester.getCenter(find.byType(CustomPaint).first);
      await tester.dragFrom(mitte, const Offset(60, 30));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Rückgängig'), findsOneWidget);
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.runAsync(() async {
        for (var i = 0; i < 50 && ergebnis == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await tester.pumpAndSettle();
      expect(ergebnis, isNotNull);
      final bild = _lesen(ergebnis!);
      // 64×48 mit weissem Rand: 5 % von 48 = 2,4 → je 2 Pixel
      expect([bild.width, bild.height], [68, 52]);
    });
  });
}
