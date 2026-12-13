// Das fertige Bild in voller Auflösung: abseits der Oberfläche (eigener Isolate) mit dem Paket image.
// Reihenfolge: Ausrichtung (EXIF) einrechnen, spiegeln und drehen, zuschneiden mit Feindrehung,
// Farbe (Regler, Tonkurve, Filter), Schärfen, Vignette, Verpixeln, Zeichnungen und Texte, Rahmen, JPEG.
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'ebenen.dart';
import 'farbmatrix.dart';
import 'geometrie.dart';
import 'modell.dart';

/// Ein Bild als RGBA-Bytes, Zeile für Zeile.
class Raster {
  Raster(this.breite, this.hoehe, [Uint8List? pixel]) : pixel = pixel ?? Uint8List(breite * hoehe * 4);
  final int breite, hoehe;
  final Uint8List pixel;

  int stelle(int x, int y) => (y * breite + x) * 4;
}

/// Alles, was der Isolate braucht – nur einfache Werte, damit es sich verschicken lässt.
class RenderAuftrag {
  const RenderAuftrag({
    required this.original,
    this.vierteldrehungen = 0,
    this.gespiegelt = false,
    this.winkel = 0,
    this.zuschnitt = const [0, 0, 1, 1],
    this.matrix = einheitsMatrix,
    this.kurve,
    this.filter = einheitsMatrix,
    this.schaerfen = 0,
    this.vignette = 0,
    this.mosaik = const [],
    this.ebene,
    this.ebeneBreite = 0,
    this.ebeneHoehe = 0,
    this.rahmen = Rahmen.ohne,
    this.qualitaet = 92,
  });

  final Uint8List original;
  final int vierteldrehungen;
  final bool gespiegelt;
  final double winkel;

  /// links, oben, rechts, unten als Anteile vom Arbeitsraum
  final List<double> zuschnitt;
  final List<double> matrix;
  final Uint8List? kurve;
  final List<double> filter;

  /// 0..1
  final double schaerfen;

  /// -1..1
  final double vignette;

  /// Je Strich: [Breite (Anteil der kürzeren Seite), x0, y0, x1, y1, …] mit Punkten als Anteile.
  final List<List<double>> mosaik;

  /// Zeichnungen und Texte als RGBA mit vormultipliziertem Alpha, beliebig gross (wird gestreckt).
  final Uint8List? ebene;
  final int ebeneBreite, ebeneHoehe;
  final Rahmen rahmen;
  final int qualitaet;

  /// Aus einer Bearbeitung; [ebene] kommt aus [ebeneZeichnen].
  factory RenderAuftrag.aus(Uint8List original, Bearbeitung b, {Uint8List? ebene, int ebeneBreite = 0, int ebeneHoehe = 0}) {
    final g = b.geometrie;
    return RenderAuftrag(
      original: original,
      vierteldrehungen: g.vierteldrehungen,
      gespiegelt: g.gespiegelt,
      winkel: g.winkel,
      zuschnitt: [g.zuschnitt.left, g.zuschnitt.top, g.zuschnitt.right, g.zuschnitt.bottom],
      matrix: anpassungsMatrix(b.werte, vorschau: false),
      kurve: tonKurve(b.wert(Anpassung.lichter) / 100, b.wert(Anpassung.schatten) / 100),
      filter: filterMatrix(b.filter, b.filterStaerke),
      schaerfen: b.wert(Anpassung.schaerfen) / 100,
      vignette: b.wert(Anpassung.vignette) / 100,
      mosaik: [
        for (final s in b.striche)
          if (s.art == Pinsel.verpixeln) [s.breite, for (final p in s.punkte) ...[p.dx, p.dy]],
      ],
      ebene: ebene,
      ebeneBreite: ebeneBreite,
      ebeneHoehe: ebeneHoehe,
      rahmen: b.rahmen,
    );
  }
}

/// Fertiges Bild als JPEG. Rechnet im Hintergrund; nur Zeichnungen und Texte malt die Oberfläche vorher.
/// [bildGroesse]: Grösse des richtig ausgerichteten Originals in Pixeln.
Future<Uint8List> endbildErstellen(Uint8List original, Bearbeitung b, ui.Size bildGroesse) async {
  final ebene = await ebeneZeichnen(b, ausgabeGroesse(bildGroesse, b.geometrie));
  final auftrag = RenderAuftrag.aus(
    original,
    b,
    ebene: ebene?.pixel,
    ebeneBreite: ebene?.breite ?? 0,
    ebeneHoehe: ebene?.hoehe ?? 0,
  );
  return Isolate.run(() => rendern(auftrag));
}

/// Zeichnungen und Texte in der Grösse des fertigen Bildes (höchstens 4096 Pixel lang) malen.
Future<Raster?> ebeneZeichnen(Bearbeitung b, ui.Size groesse) async {
  final striche = b.striche.where((s) => s.art != Pinsel.verpixeln).toList();
  if (striche.isEmpty && b.texte.isEmpty) return null;
  final k = math.min(1.0, 4096 / math.max(groesse.width, groesse.height));
  final w = math.max(1, (groesse.width * k).round());
  final h = math.max(1, (groesse.height * k).round());
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  ebenenZeichnen(c, ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), striche, b.texte);
  final bild = await rec.endRecording().toImage(w, h);
  final daten = await bild.toByteData(format: ui.ImageByteFormat.rawRgba);
  bild.dispose();
  if (daten == null) return null;
  return Raster(w, h, daten.buffer.asUint8List());
}

/// Die ganze Rechnung, ohne Oberfläche. Läuft im Isolate; auch für Tests.
Uint8List rendern(RenderAuftrag a) {
  var r = rasterLesen(a.original);
  r = drehenSpiegeln(r, a.vierteldrehungen, a.gespiegelt);
  r = zuschneiden(r, ui.Rect.fromLTRB(a.zuschnitt[0], a.zuschnitt[1], a.zuschnitt[2], a.zuschnitt[3]), a.winkel);
  farbeAnwenden(r, a.matrix, a.kurve, a.filter);
  if (a.schaerfen > 0) schaerfen(r, a.schaerfen);
  if (a.vignette != 0) vignette(r, a.vignette);
  if (a.mosaik.isNotEmpty) verpixeln(r, a.mosaik);
  if (a.ebene != null) ebeneDarueber(r, Raster(a.ebeneBreite, a.ebeneHoehe, a.ebene));
  r = rahmenAnbringen(r, a.rahmen);
  return jpegKodieren(r, a.qualitaet);
}

/// Raster als JPEG (ohne Alpha).
Uint8List jpegKodieren(Raster r, int qualitaet) {
  final rgb = Uint8List(r.breite * r.hoehe * 3);
  for (var i = 0, j = 0; i < r.pixel.length; i += 4, j += 3) {
    rgb[j] = r.pixel[i];
    rgb[j + 1] = r.pixel[i + 1];
    rgb[j + 2] = r.pixel[i + 2];
  }
  final aus = img.Image.fromBytes(width: r.breite, height: r.hoehe, bytes: rgb.buffer, numChannels: 3);
  return img.encodeJpg(aus, quality: qualitaet);
}

/// Lesen und die EXIF-Ausrichtung gleich einrechnen.
Raster rasterLesen(Uint8List daten) {
  var bild = img.decodeImage(daten);
  if (bild == null) throw const FormatException('Bild lässt sich nicht lesen');
  bild = img.bakeOrientation(bild);
  if (bild.format != img.Format.uint8 || bild.numChannels != 4 || bild.hasPalette) {
    bild = bild.convert(format: img.Format.uint8, numChannels: 4, alpha: 255);
  }
  final pixel = Uint8List.fromList(bild.getBytes(order: img.ChannelOrder.rgba));
  return Raster(bild.width, bild.height, pixel);
}

/// Erst waagrecht spiegeln, dann [viertel] mal 90° im Uhrzeigersinn drehen.
Raster drehenSpiegeln(Raster r, int viertel, bool spiegeln) {
  viertel %= 4;
  if (viertel == 0 && !spiegeln) return r;
  final w = r.breite, h = r.hoehe;
  final neuW = viertel.isOdd ? h : w;
  final neuH = viertel.isOdd ? w : h;
  final aus = Raster(neuW, neuH);
  final q = r.pixel.buffer.asUint32List(r.pixel.offsetInBytes, w * h);
  final z = aus.pixel.buffer.asUint32List();
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final sx = spiegeln ? w - 1 - x : x; // Spiegeln zuerst
      final int nx, ny;
      switch (viertel) {
        case 1:
          nx = h - 1 - y;
          ny = sx;
        case 2:
          nx = w - 1 - sx;
          ny = h - 1 - y;
        case 3:
          nx = y;
          ny = w - 1 - sx;
        default:
          nx = sx;
          ny = y;
      }
      z[ny * neuW + nx] = q[y * w + x];
    }
  }
  return aus;
}

/// Ausschnitt [z] (Anteile) mit Feindrehung um [winkel] Grad; dabei so vergrössert, dass keine Ecke leer bleibt.
Raster zuschneiden(Raster r, ui.Rect z, double winkel) {
  final w = r.breite, h = r.hoehe;
  final cw = math.max(1, (z.width * w).round());
  final ch = math.max(1, (z.height * h).round());
  final l = z.left * w, t = z.top * h;
  final aus = Raster(cw, ch);
  if (winkel == 0) {
    final x0 = l.round().clamp(0, w - 1), y0 = t.round().clamp(0, h - 1);
    for (var y = 0; y < ch; y++) {
      final sy = math.min(y0 + y, h - 1);
      final breite = math.min(cw, w - x0);
      aus.pixel.setRange(y * cw * 4, (y * cw + breite) * 4, r.pixel, (sy * w + x0) * 4);
    }
    return aus;
  }
  final zoom = zoomFuerDrehung(z, w / h, winkel);
  final bogen = -winkel * math.pi / 180;
  final cs = math.cos(bogen) / zoom, sn = math.sin(bogen) / zoom;
  final mx = w / 2, my = h / 2;
  final q = r.pixel;
  final o = aus.pixel;
  for (var y = 0; y < ch; y++) {
    final py = t + y + 0.5 - my;
    for (var x = 0; x < cw; x++) {
      final px = l + x + 0.5 - mx;
      final sx = (px * cs - py * sn + mx - 0.5).clamp(0.0, w - 1.0);
      final sy = (px * sn + py * cs + my - 0.5).clamp(0.0, h - 1.0);
      final x0 = sx.floor(), y0 = sy.floor();
      final x1 = math.min(x0 + 1, w - 1), y1 = math.min(y0 + 1, h - 1);
      final fx = sx - x0, fy = sy - y0;
      final a = (y0 * w + x0) * 4, b = (y0 * w + x1) * 4, c = (y1 * w + x0) * 4, d = (y1 * w + x1) * 4;
      final ziel = (y * cw + x) * 4;
      for (var k = 0; k < 4; k++) {
        final oben = q[a + k] + (q[b + k] - q[a + k]) * fx;
        final unten = q[c + k] + (q[d + k] - q[c + k]) * fx;
        o[ziel + k] = (oben + (unten - oben) * fy).round();
      }
    }
  }
  return aus;
}

/// Regler-Matrix, dann Tonkurve, dann Filter. Ohne Tonkurve wird alles eine Matrix.
void farbeAnwenden(Raster r, List<double> matrix, Uint8List? kurve, List<double> filter) {
  final erste = kurve == null ? verketten(filter, matrix) : matrix;
  final zweite = kurve == null ? einheitsMatrix : filter;
  final p = r.pixel;
  void anwenden(List<double> m) {
    if (istEinheit(m)) return;
    for (var i = 0; i < p.length; i += 4) {
      final rr = p[i], gg = p[i + 1], bb = p[i + 2];
      p[i] = (m[0] * rr + m[1] * gg + m[2] * bb + m[3] * 255 + m[4]).round().clamp(0, 255);
      p[i + 1] = (m[5] * rr + m[6] * gg + m[7] * bb + m[8] * 255 + m[9]).round().clamp(0, 255);
      p[i + 2] = (m[10] * rr + m[11] * gg + m[12] * bb + m[13] * 255 + m[14]).round().clamp(0, 255);
    }
  }

  anwenden(erste);
  if (kurve != null) {
    for (var i = 0; i < p.length; i += 4) {
      p[i] = kurve[p[i]];
      p[i + 1] = kurve[p[i + 1]];
      p[i + 2] = kurve[p[i + 2]];
    }
  }
  anwenden(zweite);
}

/// Unscharf maskieren mit einem 3×3-Mittel; [staerke] 0..1.
void schaerfen(Raster r, double staerke) {
  final w = r.breite, h = r.hoehe;
  if (w < 3 || h < 3) return;
  final q = Uint8List.fromList(r.pixel);
  final p = r.pixel;
  final menge = staerke * 1.5;
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = (y * w + x) * 4;
      for (var k = 0; k < 3; k++) {
        var summe = 0;
        for (var dy = -1; dy <= 1; dy++) {
          final zeile = ((y + dy) * w + x) * 4 + k;
          summe += q[zeile - 4] + q[zeile] + q[zeile + 4];
        }
        final v = q[i + k];
        p[i + k] = (v + menge * (v - summe / 9)).round().clamp(0, 255);
      }
    }
  }
}

/// Wie stark die Vignette bei Abstand [d] (0 Mitte .. 1 Ecke) wirkt: weich ab 0,35.
double vignettenAnteil(double d) {
  final t = ((d - 0.35) / 0.65).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Ränder abdunkeln ([staerke] > 0) oder aufhellen (< 0).
void vignette(Raster r, double staerke) {
  final w = r.breite, h = r.hoehe;
  final p = r.pixel;
  for (var y = 0; y < h; y++) {
    final dy = (y + 0.5) / h * 2 - 1;
    for (var x = 0; x < w; x++) {
      final dx = (x + 0.5) / w * 2 - 1;
      final f = vignettenAnteil(math.sqrt(dx * dx + dy * dy) / math.sqrt2);
      if (f == 0) continue;
      final i = (y * w + x) * 4;
      for (var k = 0; k < 3; k++) {
        final v = p[i + k];
        p[i + k] = staerke > 0
            ? (v * (1 - staerke * 0.75 * f)).round()
            : (v + (255 - v) * -staerke * 0.6 * f).round().clamp(0, 255);
      }
    }
  }
}

/// Unter den Strichen [striche] (Breite, dann Punktpaare als Anteile) grobe Mosaiksteine.
void verpixeln(Raster r, List<List<double>> striche) {
  final w = r.breite, h = r.hoehe;
  final kurz = math.min(w, h);
  final stein = mosaikStein(ui.Size(w.toDouble(), h.toDouble())).round();
  final maske = Uint8List(w * h);
  void stempeln(double cx, double cy, double radius) {
    final r2 = radius * radius;
    final x0 = math.max(0, (cx - radius).floor()), x1 = math.min(w - 1, (cx + radius).ceil());
    final y0 = math.max(0, (cy - radius).floor()), y1 = math.min(h - 1, (cy + radius).ceil());
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final dx = x + 0.5 - cx, dy = y + 0.5 - cy;
        if (dx * dx + dy * dy <= r2) maske[y * w + x] = 1;
      }
    }
  }

  for (final s in striche) {
    if (s.length < 3) continue;
    final radius = math.max(1.0, s[0] * kurz / 2);
    final schritt = math.max(1.0, radius / 2);
    var px = s[1] * w, py = s[2] * h;
    stempeln(px, py, radius);
    for (var i = 3; i + 1 < s.length; i += 2) {
      final nx = s[i] * w, ny = s[i + 1] * h;
      final laenge = math.sqrt((nx - px) * (nx - px) + (ny - py) * (ny - py));
      final n = math.max(1, (laenge / schritt).ceil());
      for (var j = 1; j <= n; j++) {
        stempeln(px + (nx - px) * j / n, py + (ny - py) * j / n, radius);
      }
      px = nx;
      py = ny;
    }
  }
  // Jeder Stein, der etwas von der Maske enthält, bekommt seine Durchschnittsfarbe
  final p = r.pixel;
  for (var by = 0; by < h; by += stein) {
    for (var bx = 0; bx < w; bx += stein) {
      final ex = math.min(bx + stein, w), ey = math.min(by + stein, h);
      var betroffen = false;
      var sr = 0, sg = 0, sb = 0, n = 0;
      for (var y = by; y < ey; y++) {
        for (var x = bx; x < ex; x++) {
          final i = (y * w + x) * 4;
          sr += p[i];
          sg += p[i + 1];
          sb += p[i + 2];
          n++;
          if (maske[y * w + x] == 1) betroffen = true;
        }
      }
      if (!betroffen) continue;
      final mr = sr ~/ n, mg = sg ~/ n, mb = sb ~/ n;
      for (var y = by; y < ey; y++) {
        for (var x = bx; x < ex; x++) {
          if (maske[y * w + x] == 0) continue;
          final i = (y * w + x) * 4;
          p[i] = mr;
          p[i + 1] = mg;
          p[i + 2] = mb;
        }
      }
    }
  }
}

/// Zeichnungen und Texte (vormultipliziertes RGBA) darüberlegen, auf die Bildgrösse gestreckt.
void ebeneDarueber(Raster r, Raster ebene) {
  var e = ebene;
  if (e.breite != r.breite || e.hoehe != r.hoehe) {
    final quelle = img.Image.fromBytes(width: e.breite, height: e.hoehe, bytes: e.pixel.buffer, numChannels: 4);
    final gross = img.copyResize(quelle, width: r.breite, height: r.hoehe, interpolation: img.Interpolation.linear);
    e = Raster(r.breite, r.hoehe, Uint8List.fromList(gross.getBytes(order: img.ChannelOrder.rgba)));
  }
  final p = r.pixel, q = e.pixel;
  for (var i = 0; i < p.length; i += 4) {
    final a = q[i + 3];
    if (a == 0) continue;
    final rest = 255 - a;
    p[i] = (q[i] + p[i] * rest / 255).round().clamp(0, 255);
    p[i + 1] = (q[i + 1] + p[i + 1] * rest / 255).round().clamp(0, 255);
    p[i + 2] = (q[i + 2] + p[i + 2] * rest / 255).round().clamp(0, 255);
  }
}

/// Rahmen um das Bild legen (oder bei «Dünne Linie» hineinzeichnen).
Raster rahmenAnbringen(Raster r, Rahmen art) {
  final m = rahmenMasse(art, ui.Size(r.breite.toDouble(), r.hoehe.toDouble()));
  if (m.leer) return r;
  final fr = (rahmenFarbe.r * 255).round(), fg = (rahmenFarbe.g * 255).round(), fb = (rahmenFarbe.b * 255).round();
  if (m.linie > 0) {
    // Weisse Linie mit Abstand zum Rand; Kanten weich (Anteil der Pixelabdeckung)
    final a = m.linienAbstand, d = m.linie;
    for (var y = 0; y < r.hoehe; y++) {
      for (var x = 0; x < r.breite; x++) {
        final innen = _abstandZumRechteck(x + 0.5, y + 0.5, a, a, r.breite - a, r.hoehe - a);
        final deckung = (d / 2 + 0.5 - innen.abs()).clamp(0.0, 1.0);
        if (deckung == 0) continue;
        final i = r.stelle(x, y);
        r.pixel[i] = (r.pixel[i] + (fr - r.pixel[i]) * deckung).round();
        r.pixel[i + 1] = (r.pixel[i + 1] + (fg - r.pixel[i + 1]) * deckung).round();
        r.pixel[i + 2] = (r.pixel[i + 2] + (fb - r.pixel[i + 2]) * deckung).round();
      }
    }
    return r;
  }
  final l = m.links.round(), o = m.oben.round();
  final w = r.breite + l + m.rechts.round();
  final h = r.hoehe + o + m.unten.round();
  final aus = Raster(w, h);
  final z = aus.pixel;
  for (var i = 0; i < z.length; i += 4) {
    z[i] = fr;
    z[i + 1] = fg;
    z[i + 2] = fb;
    z[i + 3] = 255;
  }
  final radius = m.radius;
  for (var y = 0; y < r.hoehe; y++) {
    if (radius <= 0 || (y >= radius && y < r.hoehe - radius)) {
      aus.pixel.setRange(aus.stelle(l, o + y), aus.stelle(l, o + y) + r.breite * 4, r.pixel, r.stelle(0, y));
      continue;
    }
    for (var x = 0; x < r.breite; x++) {
      final deckung = _eckenDeckung(x + 0.5, y + 0.5, r.breite.toDouble(), r.hoehe.toDouble(), radius);
      final i = r.stelle(x, y), j = aus.stelle(l + x, o + y);
      for (var k = 0; k < 3; k++) {
        z[j + k] = (z[j + k] + (r.pixel[i + k] - z[j + k]) * deckung).round();
      }
    }
  }
  return aus;
}

/// Vorzeichenbehafteter Abstand eines Punktes zum Rand des Rechtecks (innen negativ).
double _abstandZumRechteck(double x, double y, double l, double t, double r, double b) {
  final dx = math.max(l - x, x - r), dy = math.max(t - y, y - b);
  if (dx <= 0 && dy <= 0) return math.max(dx, dy);
  return math.sqrt(math.pow(math.max(dx, 0), 2) + math.pow(math.max(dy, 0), 2));
}

/// Wie viel vom Pixel bei (x, y) innerhalb des abgerundeten Rechtecks liegt (0..1).
double _eckenDeckung(double x, double y, double w, double h, double radius) {
  final cx = x < radius ? radius : (x > w - radius ? w - radius : x);
  final cy = y < radius ? radius : (y > h - radius ? h - radius : y);
  final d = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
  return (radius - d + 0.5).clamp(0.0, 1.0);
}
