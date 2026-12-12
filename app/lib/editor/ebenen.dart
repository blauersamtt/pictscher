// Zeichnungen und Texte auf das Bild malen – gleich für die Vorschau und das fertige Bild.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'modell.dart';

/// Breite eines Strichs in Pixeln, wenn das Bild [bild] gross ist.
double strichBreite(Strich s, Rect bild) {
  final k = math.min(bild.width, bild.height);
  final b = s.breite * k;
  return s.art == Pinsel.marker ? b * 2.2 : b;
}

Offset _punkt(Offset p, Rect bild) => Offset(bild.left + p.dx * bild.width, bild.top + p.dy * bild.height);

/// Weicher Pfad durch die Punkte eines freien Strichs.
Path freierPfad(Strich s, Rect bild) {
  final pfad = Path();
  final p = [for (final q in s.punkte) _punkt(q, bild)];
  if (p.isEmpty) return pfad;
  pfad.moveTo(p.first.dx, p.first.dy);
  if (p.length == 1) {
    pfad.lineTo(p.first.dx + 0.01, p.first.dy);
    return pfad;
  }
  for (var i = 1; i < p.length - 1; i++) {
    final mitte = (p[i] + p[i + 1]) / 2;
    pfad.quadraticBezierTo(p[i].dx, p[i].dy, mitte.dx, mitte.dy);
  }
  pfad.lineTo(p.last.dx, p.last.dy);
  return pfad;
}

/// Ein Strich oder eine Form. Verpixeln malt hier nur die Maske in [farbeStatt] (oder gar nicht).
void strichZeichnen(Canvas c, Strich s, Rect bild, {Color? farbeStatt}) {
  if (s.punkte.isEmpty) return;
  final breite = strichBreite(s, bild);
  final farbe = farbeStatt ?? (s.art == Pinsel.marker ? s.farbe.withValues(alpha: 0.42) : s.farbe);
  final stift = Paint()
    ..color = farbe
    ..style = PaintingStyle.stroke
    ..strokeWidth = breite
    ..strokeCap = s.art == Pinsel.marker ? StrokeCap.square : StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  if (!istForm(s.art)) {
    c.drawPath(freierPfad(s, bild), stift);
    return;
  }
  final a = _punkt(s.punkte.first, bild);
  final b = _punkt(s.punkte.last, bild);
  switch (s.art) {
    case Pinsel.rechteck:
      c.drawRect(Rect.fromPoints(a, b), stift..strokeJoin = StrokeJoin.miter);
    case Pinsel.kreis:
      c.drawOval(Rect.fromPoints(a, b), stift);
    case Pinsel.linie:
      c.drawLine(a, b, stift);
    case Pinsel.pfeil:
      c.drawLine(a, b, stift);
      final d = b - a;
      if (d.distance > 0) {
        final spitze = math.max(breite * 3.2, math.min(bild.width, bild.height) * 0.035);
        final w = d.direction;
        for (final seite in [-1, 1]) {
          final r = w + math.pi + seite * 0.5;
          c.drawLine(b, b + Offset(math.cos(r), math.sin(r)) * spitze, stift);
        }
      }
    default:
      break;
  }
}

/// Textfarbe auf einem Hintergrund in [farbe]: schwarz oder weiss, was besser lesbar ist.
Color textAuf(Color farbe) => farbe.computeLuminance() > 0.45 ? const Color(0xFF111111) : Colors.white;

/// Schriftgrösse in Pixeln für ein Bild der Grösse [bild].
double schriftGroesse(TextEbene t, Rect bild) => math.max(4, t.groesse * math.min(bild.width, bild.height));

TextPainter textMaler(TextEbene t, Rect bild) {
  final g = schriftGroesse(t, bild);
  return TextPainter(
    text: TextSpan(
      text: t.text,
      style: TextStyle(
        color: t.hintergrund ? textAuf(t.farbe) : t.farbe,
        fontSize: g,
        fontWeight: FontWeight.w700,
        height: 1.15,
        shadows: t.hintergrund ? null : [Shadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: g * 0.12)],
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: bild.width * 0.96);
}

/// Wo der Text samt Hintergrund liegt.
Rect textRechteck(TextEbene t, Rect bild, [TextPainter? maler]) {
  final m = maler ?? textMaler(t, bild);
  final g = schriftGroesse(t, bild);
  final mitte = _punkt(t.mitte, bild);
  return Rect.fromCenter(center: mitte, width: m.width + g * 0.7, height: m.height + g * 0.36);
}

void textZeichnen(Canvas c, TextEbene t, Rect bild, {bool gewaehlt = false}) {
  final m = textMaler(t, bild);
  final r = textRechteck(t, bild, m);
  if (t.hintergrund) {
    c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)), Paint()..color = t.farbe);
  }
  m.paint(c, r.center - Offset(m.width / 2, m.height / 2));
  if (gewaehlt) {
    final rand = RRect.fromRectAndRadius(r.inflate(4), Radius.circular(r.height / 2 + 4));
    c.drawRRect(
      rand,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.9),
    );
  }
}

/// Alle Striche (ausser Verpixeln) und Texte auf das Bild im Rechteck [bild].
void ebenenZeichnen(Canvas c, Rect bild, List<Strich> striche, List<TextEbene> texte, {int? gewaehlterText}) {
  c.save();
  c.clipRect(bild);
  for (final s in striche) {
    if (s.art != Pinsel.verpixeln) strichZeichnen(c, s, bild);
  }
  for (var i = 0; i < texte.length; i++) {
    textZeichnen(c, texte[i], bild, gewaehlt: i == gewaehlterText);
  }
  c.restore();
}
