// Das Bild im Editor: Lage auf dem Bildschirm und Malen der Vorschau (mit Farbmatrix, Vignette,
// Verpixeln, Zeichnungen, Texten und Rahmen) sowie der Zuschnitt-Ansicht mit Griffen.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'ebenen.dart';
import 'farbmatrix.dart';
import 'geometrie.dart';
import 'modell.dart';
import 'rendern.dart' show vignettenAnteil;

/// Wo was auf dem Bildschirm liegt.
class AnsichtLayout {
  const AnsichtLayout({required this.gesamt, required this.bild, required this.arbeit, required this.zoom});

  /// Bild samt Rahmen (beim Zuschneiden: der ganze Arbeitsraum).
  final Rect gesamt;

  /// Das zugeschnittene Bild (beim Zuschneiden: der Ausschnitt).
  final Rect bild;

  /// Der ganze Arbeitsraum in Bildschirmkoordinaten.
  final Rect arbeit;

  /// Vergrösserung wegen der Feindrehung.
  final double zoom;

  /// Bildschirmpunkt als Anteil vom zugeschnittenen Bild.
  Offset anteil(Offset p) => Offset((p.dx - bild.left) / bild.width, (p.dy - bild.top) / bild.height);
}

/// Lage berechnen. [bildGroesse] ist das richtig ausgerichtete Vorschaubild.
AnsichtLayout layoutBerechnen(Size platz, Size bildGroesse, Bearbeitung b, {required bool zuschneiden}) {
  final g = b.geometrie;
  final a = arbeitsGroesse(bildGroesse, g.vierteldrehungen);
  final z = g.zuschnitt;
  final zoom = zoomFuerDrehung(z, a.width / a.height, g.winkel);
  if (zuschneiden) {
    final rand = math.min(32.0, platz.shortestSide * 0.08);
    final arbeit = einpassen(Size(platz.width - 2 * rand, platz.height - 2 * rand), a).shift(Offset(rand, rand));
    final bild = Rect.fromLTRB(
      arbeit.left + z.left * arbeit.width,
      arbeit.top + z.top * arbeit.height,
      arbeit.left + z.right * arbeit.width,
      arbeit.top + z.bottom * arbeit.height,
    );
    return AnsichtLayout(gesamt: arbeit, bild: bild, arbeit: arbeit, zoom: zoom);
  }
  final p = Size(z.width * a.width, z.height * a.height);
  final m = rahmenMasse(b.rahmen, p);
  const rand = 8.0;
  final gesamt = einpassen(Size(platz.width - 2 * rand, platz.height - 2 * rand), mitRahmen(p, m)).shift(const Offset(rand, rand));
  final k = gesamt.width / mitRahmen(p, m).width;
  final bild = Rect.fromLTWH(gesamt.left + m.links * k, gesamt.top + m.oben * k, p.width * k, p.height * k);
  final arbeit = Rect.fromLTWH(bild.left - z.left * a.width * k, bild.top - z.top * a.height * k, a.width * k, a.height * k);
  return AnsichtLayout(gesamt: gesamt, bild: bild, arbeit: arbeit, zoom: zoom);
}

/// Malt [bild] (richtig ausgerichtet) gedreht, gespiegelt und vergrössert in den Arbeitsraum [arbeit].
void bildInArbeitsraum(Canvas c, ui.Image bild, Size bildGroesse, Rect arbeit, Geometrie g, double zoom, Paint paint) {
  final a = arbeitsGroesse(bildGroesse, g.vierteldrehungen);
  c.save();
  c.translate(arbeit.center.dx, arbeit.center.dy);
  c.rotate(g.winkel * math.pi / 180);
  c.scale(zoom * arbeit.width / a.width);
  c.rotate(g.vierteldrehungen * math.pi / 2);
  if (g.gespiegelt) c.scale(-1, 1);
  c.drawImageRect(
    bild,
    Rect.fromLTWH(0, 0, bild.width.toDouble(), bild.height.toDouble()),
    Rect.fromCenter(center: Offset.zero, width: bildGroesse.width, height: bildGroesse.height),
    paint,
  );
  c.restore();
}

class BildMaler extends CustomPainter {
  BildMaler({
    required this.bild,
    required this.bearbeitung,
    required this.zuschneiden,
    this.mosaik,
    this.entwurf,
    this.gewaehlterText,
    this.vergleichen = false,
  });

  final ui.Image bild;
  final ui.Image? mosaik;
  final Bearbeitung bearbeitung;
  final bool zuschneiden, vergleichen;

  /// Strich, der gerade gezeichnet wird.
  final Strich? entwurf;
  final int? gewaehlterText;

  Size get _groesse => Size(bild.width.toDouble(), bild.height.toDouble());

  @override
  void paint(Canvas c, Size platz) {
    if (vergleichen) {
      final r = einpassen(platz, _groesse);
      c.drawImageRect(bild, Offset.zero & _groesse, r, Paint()..filterQuality = FilterQuality.medium);
      return;
    }
    final b = bearbeitung;
    final l = layoutBerechnen(platz, _groesse, b, zuschneiden: zuschneiden);
    final farbe = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.matrix(vorschauMatrix(b));
    if (zuschneiden) {
      _zuschnittMalen(c, platz, l, farbe);
      return;
    }
    final m = rahmenMasse(b.rahmen, l.bild.size);
    if (b.rahmen != Rahmen.ohne && b.rahmen != Rahmen.linie) {
      c.drawRect(l.gesamt, Paint()..color = rahmenFarbe);
    }
    c.save();
    if (m.radius > 0) {
      c.clipRRect(RRect.fromRectAndRadius(l.bild, Radius.circular(m.radius)));
    } else {
      c.clipRect(l.bild);
    }
    bildInArbeitsraum(c, bild, _groesse, l.arbeit, b.geometrie, l.zoom, farbe);
    _vignetteMalen(c, l.bild, b.wert(Anpassung.vignette) / 100);
    final alle = [...b.striche, ?entwurf];
    final mosaikStriche = alle.where((s) => s.art == Pinsel.verpixeln).toList();
    if (mosaikStriche.isNotEmpty && mosaik != null) {
      c.saveLayer(l.bild, Paint());
      for (final s in mosaikStriche) {
        strichZeichnen(c, s, l.bild, farbeStatt: Colors.white);
      }
      final klotz = Paint()
        ..blendMode = BlendMode.srcIn
        ..filterQuality = FilterQuality.none
        ..colorFilter = ColorFilter.matrix(vorschauMatrix(b));
      c.saveLayer(l.bild, klotz);
      bildInArbeitsraum(c, mosaik!, _groesse, l.arbeit, b.geometrie, l.zoom, Paint()..filterQuality = FilterQuality.none);
      c.restore();
      c.restore();
    }
    c.restore();
    ebenenZeichnen(c, l.bild, alle, b.texte, gewaehlterText: gewaehlterText);
    if (m.linie > 0) {
      c.drawRect(
        l.bild.deflate(m.linienAbstand),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = m.linie
          ..color = rahmenFarbe,
      );
    }
  }

  void _vignetteMalen(Canvas c, Rect r, double staerke) {
    if (staerke == 0) return;
    final farbe = staerke > 0 ? Colors.black : Colors.white;
    final hoechstens = staerke > 0 ? staerke * 0.75 : -staerke * 0.6;
    // Viele Stopps, damit der weiche Verlauf keine sichtbaren Stufen bekommt
    final stopps = [for (var i = 0; i <= 20; i++) i / 20];
    // Kreis im Quadrat, dann auf die Bildform gestreckt; Radius bis in die Ecke (wie im Endbild).
    // Nach dem Strecken ist das Bild im Quadrat r.width × r.width, also genau dieses füllen.
    c.save();
    c.clipRect(r);
    c.translate(r.center.dx, r.center.dy);
    c.scale(1, r.height / r.width);
    final radius = r.width / 2 * math.sqrt2;
    c.drawRect(
      Rect.fromCenter(center: Offset.zero, width: r.width + 2, height: r.width + 2),
      Paint()
        ..shader = RadialGradient(
          colors: [for (final s in stopps) farbe.withValues(alpha: hoechstens * vignettenAnteil(s))],
          stops: stopps,
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius)),
    );
    c.restore();
  }

  void _zuschnittMalen(Canvas c, Size platz, AnsichtLayout l, Paint farbe) {
    bildInArbeitsraum(c, bild, _groesse, l.arbeit, bearbeitung.geometrie, l.zoom, farbe);
    final z = l.bild;
    // Ausserhalb abdunkeln
    c.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & platz)
        ..addRect(z),
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    );
    final duenn = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      c.drawLine(Offset(z.left + z.width * i / 3, z.top), Offset(z.left + z.width * i / 3, z.bottom), duenn);
      c.drawLine(Offset(z.left, z.top + z.height * i / 3), Offset(z.right, z.top + z.height * i / 3), duenn);
    }
    c.drawRect(
      z,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
    final griff = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final lang = math.min(22.0, math.min(z.width, z.height) / 3);
    for (final (p, dx, dy) in [
      (z.topLeft, 1.0, 1.0),
      (z.topRight, -1.0, 1.0),
      (z.bottomLeft, 1.0, -1.0),
      (z.bottomRight, -1.0, -1.0),
    ]) {
      final e = p + Offset(-dx * 1.5, -dy * 1.5);
      c.drawLine(e, e + Offset(dx * lang, 0), griff);
      c.drawLine(e, e + Offset(0, dy * lang), griff);
    }
  }

  @override
  bool shouldRepaint(BildMaler alt) =>
      alt.bild != bild ||
      alt.mosaik != mosaik ||
      alt.bearbeitung != bearbeitung ||
      alt.zuschneiden != zuschneiden ||
      alt.vergleichen != vergleichen ||
      alt.entwurf != entwurf ||
      alt.gewaehlterText != gewaehlterText;
}

/// Kleines Vorschaubild mit einem Filter (für die Filterleiste).
class FilterVorschau extends StatelessWidget {
  const FilterVorschau({super.key, required this.bild, required this.matrix, this.groesse = 56});
  final ui.Image bild;
  final Farbmatrix matrix;
  final double groesse;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: groesse,
        height: groesse,
        child: ColorFiltered(
          colorFilter: ColorFilter.matrix(matrix),
          child: RawImage(image: bild, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
        ),
      );
}
