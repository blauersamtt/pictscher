// Geometrie des Editors: Drehen, Spiegeln, Zuschnitt, Seitenverhältnis, Rahmen und Grössen.
// Reine Rechnung, damit sie sich ohne Bildschirm prüfen lässt.
import 'dart:math' as math;
import 'dart:ui';

import 'modell.dart';

/// Grösse des Arbeitsraums: nach den Vierteldrehungen sind Breite und Höhe vielleicht vertauscht.
Size arbeitsGroesse(Size bild, int vierteldrehungen) => vierteldrehungen.isOdd ? bild.flipped : bild;

Offset _drehen(Offset p, double grad) {
  final w = grad * math.pi / 180;
  final c = math.cos(w), s = math.sin(w);
  return Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c);
}

/// Wie stark das Bild bei der Feindrehung [winkel] (Grad) vergrössert werden muss, damit der
/// Ausschnitt [zuschnitt] (Anteile vom Arbeitsraum) keine leeren Ecken zeigt. [seiten] = Breite/Höhe des Arbeitsraums.
double zoomFuerDrehung(Rect zuschnitt, double seiten, double winkel) {
  if (winkel == 0) return 1;
  final w = seiten, h = 1.0;
  var zoom = 1.0;
  for (final ecke in [zuschnitt.topLeft, zuschnitt.topRight, zuschnitt.bottomLeft, zuschnitt.bottomRight]) {
    final p = _drehen(Offset((ecke.dx - 0.5) * w, (ecke.dy - 0.5) * h), -winkel);
    zoom = math.max(zoom, math.max(2 * p.dx.abs() / w, 2 * p.dy.abs() / h));
  }
  return zoom;
}

/// Für einen Punkt [p] (Pixel im Arbeitsraum der Grösse [arbeit]) die Stelle im gedrehten Bild,
/// von der er seine Farbe holt. Umkehrung von «um [winkel] drehen und um [zoom] vergrössern».
Offset arbeitZuBild(Offset p, Size arbeit, double winkel, double zoom) {
  final mitte = arbeit.center(Offset.zero);
  return _drehen(p - mitte, -winkel) / zoom + mitte;
}

/// Grösster Ausschnitt mit dem Verhältnis [verhaeltnis] (Breite/Höhe in Pixeln) um die Mitte von [r],
/// ganz im Bild. [seiten] = Breite/Höhe des Arbeitsraums.
Rect verhaeltnisAnwenden(Rect r, double verhaeltnis, double seiten) {
  final rn = verhaeltnis / seiten; // Verhältnis in Anteilen
  final w = rn >= 1 ? 1.0 : rn;
  final h = rn >= 1 ? 1 / rn : 1.0;
  return verschieben(Rect.fromCenter(center: r.center, width: w, height: h), Offset.zero);
}

/// Schiebt [r] um [d] und hält ihn im Bild (0..1).
Rect verschieben(Rect r, Offset d) {
  final x = (r.left + d.dx).clamp(0.0, math.max(0.0, 1 - r.width)).toDouble();
  final y = (r.top + d.dy).clamp(0.0, math.max(0.0, 1 - r.height)).toDouble();
  return Rect.fromLTWH(x, y, math.min(r.width, 1), math.min(r.height, 1));
}

enum Ecke { obenLinks, obenRechts, untenLinks, untenRechts }

/// Zieht eine Ecke von [r] um [d] (Anteile). Die Gegenecke bleibt stehen. Mit [verhaeltnis]
/// bleibt das Seitenverhältnis (in Pixeln) fest. Der Ausschnitt bleibt im Bild und wird nicht kleiner als [minimum].
Rect eckeZiehen(Rect r, Ecke e, Offset d, {double? verhaeltnis, required double seiten, double minimum = 0.08}) {
  final rechts = e == Ecke.obenRechts || e == Ecke.untenRechts;
  final unten = e == Ecke.untenLinks || e == Ecke.untenRechts;
  final festX = rechts ? r.left : r.right;
  final festY = unten ? r.top : r.bottom;
  final bewegtX = ((rechts ? r.right : r.left) + d.dx).clamp(0.0, 1.0);
  final bewegtY = ((unten ? r.bottom : r.top) + d.dy).clamp(0.0, 1.0);
  // Platz von der festen Ecke bis zum Bildrand
  final platzX = rechts ? 1 - festX : festX;
  final platzY = unten ? 1 - festY : festY;
  var w = (rechts ? bewegtX - festX : festX - bewegtX).clamp(0.0, platzX);
  var h = (unten ? bewegtY - festY : festY - bewegtY).clamp(0.0, platzY);
  if (verhaeltnis != null) {
    final rn = verhaeltnis / seiten;
    if (w / math.max(h, 1e-9) > rn) {
      h = w / rn;
    } else {
      w = h * rn;
    }
    if (w > platzX) {
      w = platzX;
      h = w / rn;
    }
    if (h > platzY) {
      h = platzY;
      w = h * rn;
    }
    if (w < minimum) {
      w = minimum;
      h = w / rn;
    }
    if (h < minimum) {
      h = minimum;
      w = h * rn;
    }
  } else {
    w = math.max(w, math.min(minimum, platzX));
    h = math.max(h, math.min(minimum, platzY));
  }
  final links = rechts ? festX : festX - w;
  final oben = unten ? festY : festY - h;
  return verschieben(Rect.fromLTWH(links, oben, w, h), Offset.zero);
}

/// Ausschnitt nach einer Vierteldrehung im Uhrzeigersinn: (x, y) wird zu (1 − y, x).
Rect rechteckVierteldrehen(Rect r) => Rect.fromLTRB(1 - r.bottom, r.left, 1 - r.top, r.right);

/// Ausschnitt waagrecht gespiegelt.
Rect rechteckSpiegeln(Rect r) => Rect.fromLTRB(1 - r.right, r.top, 1 - r.left, r.bottom);

/// Das ganze Bild eine Vierteldrehung im Uhrzeigersinn weiter.
Geometrie vierteldrehen(Geometrie g) => g.copyWith(
      vierteldrehungen: (g.vierteldrehungen + 1) % 4,
      zuschnitt: rechteckVierteldrehen(g.zuschnitt),
      verhaeltnis: () => g.verhaeltnis == null ? null : 1 / g.verhaeltnis!,
    );

/// Das ganze Bild, so wie es gerade aussieht, waagrecht spiegeln.
/// Weil zuerst gespiegelt und dann gedreht wird, kehren sich Vierteldrehungen und Winkel um.
Geometrie spiegeln(Geometrie g) => g.copyWith(
      vierteldrehungen: (4 - g.vierteldrehungen) % 4,
      gespiegelt: !g.gespiegelt,
      winkel: g.winkel == 0 ? 0 : -g.winkel,
      zuschnitt: rechteckSpiegeln(g.zuschnitt),
    );

/// Grösse des fertigen Bildes (ohne Rahmen) in Pixeln, aus der Grösse des richtig ausgerichteten Originals.
Size ausgabeGroesse(Size bild, Geometrie g) {
  final a = arbeitsGroesse(bild, g.vierteldrehungen);
  return Size(
    math.max(1, (g.zuschnitt.width * a.width).round()).toDouble(),
    math.max(1, (g.zuschnitt.height * a.height).round()).toDouble(),
  );
}

/// Ränder eines Rahmens in Pixeln, dazu Eckenradius und die dünne Linie.
class RahmenMasse {
  const RahmenMasse({
    this.links = 0,
    this.oben = 0,
    this.rechts = 0,
    this.unten = 0,
    this.radius = 0,
    this.linie = 0,
    this.linienAbstand = 0,
  });
  final double links, oben, rechts, unten, radius, linie, linienAbstand;

  bool get leer => links == 0 && oben == 0 && rechts == 0 && unten == 0 && radius == 0 && linie == 0;
}

/// Rahmenfarbe: ein warmes Weiss.
const rahmenFarbe = Color(0xFFF8F7F3);

RahmenMasse rahmenMasse(Rahmen r, Size bild) {
  final k = math.min(bild.width, bild.height);
  return switch (r) {
    Rahmen.ohne => const RahmenMasse(),
    Rahmen.weiss => RahmenMasse(links: 0.05 * k, oben: 0.05 * k, rechts: 0.05 * k, unten: 0.05 * k),
    Rahmen.sofortbild => RahmenMasse(links: 0.06 * k, oben: 0.06 * k, rechts: 0.06 * k, unten: 0.24 * k),
    Rahmen.linie => RahmenMasse(linie: math.max(1, 0.006 * k), linienAbstand: 0.035 * k),
    Rahmen.abgerundet =>
      RahmenMasse(links: 0.035 * k, oben: 0.035 * k, rechts: 0.035 * k, unten: 0.035 * k, radius: 0.06 * k),
  };
}

/// Grösse von Bild und Rahmen zusammen.
Size mitRahmen(Size bild, RahmenMasse m) => Size(bild.width + m.links + m.rechts, bild.height + m.oben + m.unten);

/// [inhalt] so gross wie möglich, ganz sichtbar und mittig in [platz].
Rect einpassen(Size platz, Size inhalt) {
  if (inhalt.isEmpty || platz.isEmpty) return Offset.zero & Size.zero;
  final k = math.min(platz.width / inhalt.width, platz.height / inhalt.height);
  return Rect.fromCenter(center: platz.center(Offset.zero), width: inhalt.width * k, height: inhalt.height * k);
}

/// Kantenlänge eines Mosaiksteins (Verpixeln) in Pixeln des fertigen Bildes:
/// ein Vierzigstel der kürzeren Seite, mindestens 4.
double mosaikStein(Size bild) => math.max(4, math.min(bild.width, bild.height) / 40);
