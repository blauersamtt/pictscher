// Prüft die automatische Bildverbesserung fürs Teilen: dunkle Bilder werden heller, Farbstiche
// milder, gute Bilder bleiben fast gleich, Aufnahmedaten bleiben erhalten.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pictscher/editor/auto.dart';
import 'package:pictscher/editor/rendern.dart';

/// Raster mit Farbe aus [farbe] je Pixel.
Raster _raster(int w, int h, List<int> Function(int x, int y) farbe) {
  final r = Raster(w, h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final f = farbe(x, y);
      final i = r.stelle(x, y);
      r.pixel
        ..[i] = f[0]
        ..[i + 1] = f[1]
        ..[i + 2] = f[2]
        ..[i + 3] = 255;
    }
  }
  return r;
}

double _mittel(Raster r, int kanal) {
  var s = 0;
  for (var i = kanal; i < r.pixel.length; i += 4) {
    s += r.pixel[i];
  }
  return s / (r.breite * r.hoehe);
}

double _helligkeit(Raster r) => 0.2126 * _mittel(r, 0) + 0.7152 * _mittel(r, 1) + 0.0722 * _mittel(r, 2);

void main() {
  test('dunkles, flaues Bild wird heller und kontrastreicher', () {
    final r = _raster(64, 64, (x, y) {
      final v = 20 + (x + y) * 50 ~/ 126;
      return [v, v, v];
    });
    final vorher = _helligkeit(r);
    autoAnwenden(r, autoWerteSchaetzen(r), mitSchaerfen: false);
    expect(_helligkeit(r), greaterThan(vorher + 15));
    // Das hellste Pixel wird heller, aber nicht weiss: ein Nachtbild soll ein Nachtbild bleiben
    var hellstes = 0;
    for (var i = 0; i < r.pixel.length; i += 4) {
      if (r.pixel[i] > hellstes) hellstes = r.pixel[i];
    }
    expect(hellstes, inInclusiveRange(90, 200));
  });

  test('ein gut belichteter Verlauf bleibt fast gleich', () {
    final r = _raster(256, 8, (x, y) => [x, x, x]);
    final vorher = _helligkeit(r);
    autoAnwenden(r, autoWerteSchaetzen(r), mitSchaerfen: false);
    expect((_helligkeit(r) - vorher).abs(), lessThan(12));
    expect(r.pixel[r.stelle(0, 0)], lessThan(8));
    expect(r.pixel[r.stelle(255, 0)], greaterThan(247));
  });

  test('ein Blaustich wird milder, aber nicht ganz entfernt', () {
    final r = _raster(64, 64, (x, y) {
      final v = 60 + (x + y) * 120 ~/ 126;
      return [v, v, (v * 1.15).round().clamp(0, 255)];
    });
    final stichVorher = _mittel(r, 2) / _mittel(r, 0);
    autoAnwenden(r, autoWerteSchaetzen(r), mitSchaerfen: false);
    final stichNachher = _mittel(r, 2) / _mittel(r, 0);
    expect(stichNachher, lessThan(stichVorher));
    expect(stichNachher, greaterThan(1));
  });

  test('ganzes Bild: JPEG in gleicher Grösse, Aufnahmedatum bleibt', () {
    final bild = img.Image(width: 120, height: 80);
    for (final p in bild) {
      final v = 30 + p.x ~/ 2;
      p.setRgb(v, v, v);
    }
    bild.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii('2024:05:06 07:08:09');
    final original = img.encodeJpg(bild);
    final aus = autoVerbessertRechnen(Uint8List.fromList(original));
    final gelesen = img.decodeJpg(aus)!;
    expect(gelesen.width, 120);
    expect(gelesen.height, 80);
    expect(img.decodeJpgExif(aus)!.exifIfd['DateTimeOriginal']?.toString(), contains('2024:05:06'));
  });

  test('was kein Bild ist, wirft einen Formatfehler', () {
    expect(() => autoVerbessertRechnen(Uint8List.fromList([1, 2, 3, 4])), throwsFormatException);
  });
}
