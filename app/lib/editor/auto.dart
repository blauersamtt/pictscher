// Automatische Bildverbesserung zum Teilen: Tonwerte spreizen, Farbstich mildern, zu dunkle oder zu
// helle Mitten angleichen, etwas mehr Kontrast und Farbe, leicht schärfen. Bewusst zurückhaltend,
// damit nichts künstlich wirkt. Reine Rechnung ohne Oberfläche, damit sie sich prüfen lässt.
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'exif.dart';
import 'rendern.dart';

/// Was die Verbesserung mit einem Bild macht: je Kanal eine Kurve, dazu Sättigung und Schärfen.
class AutoWerte {
  const AutoWerte(this.rot, this.gruen, this.blau, this.saettigung, this.schaerfen);
  final Uint8List rot, gruen, blau;

  /// 1 = unverändert.
  final double saettigung;

  /// 0..1 wie im Editor.
  final double schaerfen;
}

/// Schaut sich das Bild an (bei grossen Bildern nur jedes n-te Pixel) und bestimmt die Verbesserung.
AutoWerte autoWerteSchaetzen(Raster r) {
  final p = r.pixel;
  final n = r.breite * r.hoehe;
  final schritt = math.max(1, n ~/ 250000);
  final hist = List<int>.filled(256, 0);
  var anzahl = 0;
  var satSumme = 0.0;
  var sr = 0.0, sg = 0.0, sb = 0.0;
  var neutral = 0;
  for (var k = 0; k < n; k += schritt) {
    final i = k * 4;
    final rr = p[i], gg = p[i + 1], bb = p[i + 2];
    final l = (0.2126 * rr + 0.7152 * gg + 0.0722 * bb).round();
    hist[l]++;
    anzahl++;
    final mx = math.max(rr, math.max(gg, bb)), mn = math.min(rr, math.min(gg, bb));
    if (mx > 0) satSumme += (mx - mn) / mx;
    // Für den Weissabgleich nur mittlere bis helle, nicht ausgebrannte und nicht kräftig bunte Pixel
    if (l > 50 && mx < 245 && (mx - mn) < 0.35 * mx) {
      sr += rr;
      sg += gg;
      sb += bb;
      neutral++;
    }
  }

  // Tonwerte: je 0,5 % ganz dunkel und ganz hell dürfen abgeschnitten werden, gespreizt wird zu 80 %
  int perzentil(double q) {
    final ziel = anzahl * q;
    var summe = 0;
    for (var i = 0; i < 256; i++) {
      summe += hist[i];
      if (summe > ziel) return i;
    }
    return 255;
  }

  final tief = math.min(perzentil(0.005), 40) * 0.8;
  final hoch = 255 - (255 - math.max(perzentil(0.995), 170)) * 0.8;
  double spreizen(double x) => ((x - tief) / (hoch - tief)).clamp(0.0, 1.0);

  // Farbstich: graue Flächen Richtung neutral, höchstens ±8 % und davon die Hälfte
  var gr = 1.0, gg = 1.0, gb = 1.0;
  if (neutral > anzahl * 0.05 && sr > 0 && sg > 0 && sb > 0) {
    final mittel = (sr + sg + sb) / 3;
    double halb(double kanal) => 1 + ((mittel / kanal).clamp(0.92, 1.08) - 1) * 0.5;
    gr = halb(sr);
    gg = halb(sg);
    gb = halb(sb);
  }

  // Mitten: mittlere Helligkeit nach dem Spreizen sanft Richtung 0,47 schieben
  var hell = 0.0;
  for (var i = 0; i < 256; i++) {
    hell += hist[i] * spreizen(i.toDouble());
  }
  hell = (hell / math.max(1, anzahl)).clamp(0.05, 0.95);
  final gamma = math.pow((math.log(0.47) / math.log(hell)).clamp(0.6, 1.4), 0.6).toDouble();

  // Kontrast: leichte S-Kurve (12 % Richtung smoothstep)
  double kurve(double x) => x + 0.12 * (x * x * (3 - 2 * x) - x);

  Uint8List lut(double faktor) {
    final t = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      final x = math.pow(spreizen(i * faktor), gamma).toDouble();
      t[i] = (kurve(x) * 255).round().clamp(0, 255);
    }
    return t;
  }

  // Farbe: blasse Bilder etwas mehr, schon bunte kaum
  final sat = satSumme / math.max(1, anzahl);
  final saettigung = 1.15 - ((sat - 0.15) / 0.3).clamp(0.0, 1.0) * 0.12;

  return AutoWerte(lut(gr), lut(gg), lut(gb), saettigung, 0.25);
}

/// Wendet [w] auf [r] an (verändert die Pixel). Ohne [mitSchaerfen] bleibt das Schärfen weg (Vorschau).
void autoAnwenden(Raster r, AutoWerte w, {bool mitSchaerfen = true}) {
  final p = r.pixel;
  final s = w.saettigung;
  for (var i = 0; i < p.length; i += 4) {
    final rr = w.rot[p[i]], gg = w.gruen[p[i + 1]], bb = w.blau[p[i + 2]];
    final l = 0.2126 * rr + 0.7152 * gg + 0.0722 * bb;
    p[i] = (l + (rr - l) * s).round().clamp(0, 255);
    p[i + 1] = (l + (gg - l) * s).round().clamp(0, 255);
    p[i + 2] = (l + (bb - l) * s).round().clamp(0, 255);
  }
  if (mitSchaerfen && w.schaerfen > 0) schaerfen(r, w.schaerfen);
}

/// Das ganze Bild verbessern, als JPEG mit den Aufnahmedaten des Originals. Ohne Oberfläche, auch für Tests.
/// Wirft [FormatException], wenn sich das Bild nicht lesen lässt (z. B. HEIC).
Uint8List autoVerbessertRechnen(Uint8List original) {
  final r = rasterLesen(original);
  autoAnwenden(r, autoWerteSchaetzen(r));
  return exifUebernehmen(original, jpegKodieren(r, 92));
}

/// Wie [autoVerbessertRechnen], aber im Hintergrund.
Future<Uint8List> autoVerbessern(Uint8List original) => Isolate.run(() => autoVerbessertRechnen(original));

/// Kleine Vorschau für die Auswahl: Original und verbessert, längste Seite höchstens [laenge] Pixel.
Future<({Uint8List original, Uint8List optimiert})> autoVorschau(Uint8List bild, {int laenge = 900}) =>
    Isolate.run(() {
      var b = img.decodeImage(bild);
      if (b == null) throw const FormatException('Bild lässt sich nicht lesen');
      b = img.bakeOrientation(b);
      if (math.max(b.width, b.height) > laenge) {
        b = b.width >= b.height ? img.copyResize(b, width: laenge) : img.copyResize(b, height: laenge);
      }
      if (b.format != img.Format.uint8 || b.numChannels != 4 || b.hasPalette) {
        b = b.convert(format: img.Format.uint8, numChannels: 4, alpha: 255);
      }
      final r = Raster(b.width, b.height, Uint8List.fromList(b.getBytes(order: img.ChannelOrder.rgba)));
      final vorher = jpegKodieren(r, 85);
      autoAnwenden(r, autoWerteSchaetzen(r), mitSchaerfen: false);
      return (original: vorher, optimiert: jpegKodieren(r, 85));
    });
