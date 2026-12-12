// Farbrechnung des Editors: Regler und Filter als 4x5-Farbmatrix (wie ColorFilter.matrix),
// dazu die Tonkurve für Lichter und Schatten. Reine Rechnung ohne Flutter, damit sie sich prüfen lässt.
import 'dart:math' as math;
import 'dart:typed_data';

import 'modell.dart';

/// 20 Zahlen, Zeile für Zeile: R' = m0·R + m1·G + m2·B + m3·A + m4 (Versatz in 0..255), dann G', B', A'.
typedef Farbmatrix = List<double>;

const Farbmatrix einheitsMatrix = [
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// Erst [innen], dann [aussen] anwenden – als eine Matrix.
Farbmatrix verketten(Farbmatrix aussen, Farbmatrix innen) {
  final r = List<double>.filled(20, 0);
  for (var i = 0; i < 4; i++) {
    for (var j = 0; j < 5; j++) {
      var s = 0.0;
      for (var k = 0; k < 4; k++) {
        s += aussen[i * 5 + k] * innen[k * 5 + j];
      }
      if (j == 4) s += aussen[i * 5 + 4];
      r[i * 5 + j] = s;
    }
  }
  return r;
}

/// Mehrere Matrizen der Reihe nach (die erste zuerst).
Farbmatrix nacheinander(Iterable<Farbmatrix> ms) => ms.fold(einheitsMatrix, (bisher, m) => verketten(m, bisher));

/// Zwischen Einheit (0) und [m] (1) mischen.
Farbmatrix mischen(Farbmatrix m, double anteil) =>
    [for (var i = 0; i < 20; i++) einheitsMatrix[i] + (m[i] - einheitsMatrix[i]) * anteil];

bool istEinheit(Farbmatrix m) {
  for (var i = 0; i < 20; i++) {
    if ((m[i] - einheitsMatrix[i]).abs() > 1e-9) return false;
  }
  return true;
}

/// Je Kanal verstärken und verschieben (Versatz in 0..255).
Farbmatrix kanaele({double r = 1, double g = 1, double b = 1, double versatz = 0}) => [
      r, 0, 0, 0, versatz, //
      0, g, 0, 0, versatz, //
      0, 0, b, 0, versatz, //
      0, 0, 0, 1, 0, //
    ];

Farbmatrix kontrastMatrix(double c) => kanaele(r: c, g: c, b: c, versatz: 127.5 * (1 - c));

/// s = 0 ist grau, 1 unverändert, 2 doppelt so bunt.
Farbmatrix saettigungsMatrix(double s) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final i = 1 - s;
  return [
    lr * i + s, lg * i, lb * i, 0, 0, //
    lr * i, lg * i + s, lb * i, 0, 0, //
    lr * i, lg * i, lb * i + s, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

const Farbmatrix _sepia = [
  0.393, 0.769, 0.189, 0, 0, //
  0.349, 0.686, 0.168, 0, 0, //
  0.272, 0.534, 0.131, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// Matrix für einen Regler; [t] von -1 bis 1. Lichter und Schatten nur in der [vorschau]
/// (dort angenähert), im Endbild macht das die Tonkurve.
Farbmatrix reglerMatrix(Anpassung a, double t, {bool vorschau = true}) {
  if (t == 0) return einheitsMatrix;
  switch (a) {
    case Anpassung.belichtung:
      final g = math.pow(2, t).toDouble();
      return kanaele(r: g, g: g, b: g);
    case Anpassung.kontrast:
      return kontrastMatrix(t >= 0 ? 1 + 0.8 * t : 1 + 0.6 * t);
    case Anpassung.helligkeit:
      final g = 1 + 0.2 * t;
      return kanaele(r: g, g: g, b: g, versatz: 20 * t);
    case Anpassung.saettigung:
      return saettigungsMatrix(1 + t);
    case Anpassung.waerme:
      return kanaele(r: 1 + 0.12 * t, g: 1 + 0.02 * t, b: 1 - 0.12 * t);
    case Anpassung.toenung:
      return kanaele(r: 1 + 0.04 * t, g: 1 - 0.1 * t, b: 1 + 0.04 * t);
    case Anpassung.weisspunkt:
      final g = t > 0 ? 1 / (1 - 0.25 * t) : 1 + 0.25 * t;
      return kanaele(r: g, g: g, b: g);
    case Anpassung.schwarzpunkt:
      if (t > 0) {
        final b = 40 * t;
        final k = 255 / (255 - b);
        return kanaele(r: k, g: k, b: k, versatz: -b * k);
      }
      final b = -40 * t;
      final k = (255 - b) / 255;
      return kanaele(r: k, g: k, b: k, versatz: b);
    // Lineare Näherung der Tonkurve (siehe tonKurve): x² ≈ x − 1/6
    case Anpassung.lichter:
      if (!vorschau) return einheitsMatrix;
      final g = 1 + 0.25 * t;
      return kanaele(r: g, g: g, b: g, versatz: -0.25 * t / 6 * 255);
    case Anpassung.schatten:
      if (!vorschau) return einheitsMatrix;
      final g = 1 - 0.25 * t;
      return kanaele(r: g, g: g, b: g, versatz: 0.25 * t * 5 / 6 * 255);
    case Anpassung.schaerfen:
    case Anpassung.vignette:
      return einheitsMatrix; // keine Farbmatrix: Endbild rechnet sie einzeln, Vorschau malt sie
  }
}

/// Reihenfolge, in der die Regler wirken.
const _reihenfolge = [
  Anpassung.belichtung,
  Anpassung.weisspunkt,
  Anpassung.schwarzpunkt,
  Anpassung.kontrast,
  Anpassung.helligkeit,
  Anpassung.saettigung,
  Anpassung.waerme,
  Anpassung.toenung,
];

/// Alle Farbregler zusammen. Mit [vorschau] kommen Lichter und Schatten angenähert dazu.
Farbmatrix anpassungsMatrix(Map<Anpassung, double> werte, {bool vorschau = true}) => nacheinander([
      for (final a in _reihenfolge) reglerMatrix(a, (werte[a] ?? 0) / 100),
      if (vorschau) ...[
        reglerMatrix(Anpassung.lichter, (werte[Anpassung.lichter] ?? 0) / 100),
        reglerMatrix(Anpassung.schatten, (werte[Anpassung.schatten] ?? 0) / 100),
      ],
    ]);

/// Ein Filter bei voller Stärke.
Farbmatrix filterGrundMatrix(Filter f) => switch (f) {
      Filter.ohne => einheitsMatrix,
      Filter.klar => nacheinander([kontrastMatrix(1.12), saettigungsMatrix(1.18), kanaele(versatz: 4)]),
      Filter.warm => nacheinander([
          reglerMatrix(Anpassung.waerme, 0.55),
          saettigungsMatrix(1.06),
          kanaele(versatz: 3),
        ]),
      Filter.kuehl => nacheinander([
          reglerMatrix(Anpassung.waerme, -0.5),
          reglerMatrix(Anpassung.toenung, -0.1),
          saettigungsMatrix(0.95),
        ]),
      Filter.matt => nacheinander([
          kontrastMatrix(0.86),
          saettigungsMatrix(0.82),
          reglerMatrix(Anpassung.schwarzpunkt, -0.6),
        ]),
      Filter.kontrast => nacheinander([kontrastMatrix(1.38), saettigungsMatrix(1.1)]),
      Filter.schwarzweiss => nacheinander([saettigungsMatrix(0), kontrastMatrix(1.12)]),
      Filter.retro => nacheinander([
          mischen(_sepia, 0.65),
          kontrastMatrix(0.92),
          reglerMatrix(Anpassung.schwarzpunkt, -0.45),
        ]),
      Filter.ausgebleicht => nacheinander([
          saettigungsMatrix(0.55),
          kontrastMatrix(0.84),
          kanaele(versatz: 12),
        ]),
    };

/// Filter mit Stärke 0..1.
Farbmatrix filterMatrix(Filter f, double staerke) =>
    f == Filter.ohne ? einheitsMatrix : mischen(filterGrundMatrix(f), staerke.clamp(0, 1));

/// Die eine Matrix für die Vorschau: Regler (mit angenäherten Lichtern/Schatten), dann Filter.
Farbmatrix vorschauMatrix(Bearbeitung b) =>
    verketten(filterMatrix(b.filter, b.filterStaerke), anpassungsMatrix(b.werte));

/// Tonkurve für Lichter und Schatten ([lichter], [schatten] von -1 bis 1), oder null, wenn nichts zu tun ist.
/// Lichter: y = x + ¼·t·x², Schatten: y = x + ¼·t·(1−x)² – beide steigen immer (Ableitung ≥ ½).
Uint8List? tonKurve(double lichter, double schatten) {
  if (lichter == 0 && schatten == 0) return null;
  final lut = Uint8List(256);
  for (var i = 0; i < 256; i++) {
    final x = i / 255;
    var y = x + 0.25 * lichter * x * x;
    y = y + 0.25 * schatten * (1 - y.clamp(0.0, 1.0)) * (1 - y.clamp(0.0, 1.0));
    lut[i] = (y * 255).round().clamp(0, 255);
  }
  return lut;
}

/// Wendet [m] auf eine Farbe an (für Tests und einzelne Pixel). Ergebnis gerundet und begrenzt.
List<int> farbeRechnen(Farbmatrix m, int r, int g, int b, [int a = 255]) => [
      for (var i = 0; i < 4; i++)
        (m[i * 5] * r + m[i * 5 + 1] * g + m[i * 5 + 2] * b + m[i * 5 + 3] * a + m[i * 5 + 4]).round().clamp(0, 255),
    ];
