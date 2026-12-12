// Was im Editor eingestellt ist: Werte, Zuschnitt, Filter, Rahmen, Zeichnungen und Texte.
// Alles unveränderlich, damit Rückgängig und Wiederholen einfach eine Liste von Ständen sind.
import 'dart:ui';

import '../sprache.dart';

enum Werkzeug { anpassen, zuschneiden, filter, rahmen, zeichnen, text }

String werkzeugName(Werkzeug w) => switch (w) {
      Werkzeug.anpassen => tr('Anpassen'),
      Werkzeug.zuschneiden => tr('Zuschneiden'),
      Werkzeug.filter => tr('Filter'),
      Werkzeug.rahmen => tr('Rahmen'),
      Werkzeug.zeichnen => tr('Zeichnen'),
      Werkzeug.text => tr('Text'),
    };

/// Regler unter «Anpassen». Alle laufen von -100 bis 100, Schärfen von 0 bis 100.
enum Anpassung {
  belichtung,
  kontrast,
  helligkeit,
  saettigung,
  lichter,
  schatten,
  waerme,
  toenung,
  schaerfen,
  weisspunkt,
  schwarzpunkt,
  vignette;

  double get minimum => this == Anpassung.schaerfen ? 0 : -100;
  double get maximum => 100;
}

String anpassungName(Anpassung a) => switch (a) {
      Anpassung.belichtung => tr('Belichtung'),
      Anpassung.kontrast => tr('Kontrast'),
      Anpassung.helligkeit => tr('Helligkeit'),
      Anpassung.saettigung => tr('Sättigung'),
      Anpassung.lichter => tr('Lichter'),
      Anpassung.schatten => tr('Schatten'),
      Anpassung.waerme => tr('Wärme'),
      Anpassung.toenung => tr('Tönung'),
      Anpassung.schaerfen => tr('Schärfen'),
      Anpassung.weisspunkt => tr('Weisspunkt'),
      Anpassung.schwarzpunkt => tr('Schwarzpunkt'),
      Anpassung.vignette => tr('Vignette'),
    };

enum Filter { ohne, klar, warm, kuehl, matt, kontrast, schwarzweiss, retro, ausgebleicht }

String filterName(Filter f) => switch (f) {
      Filter.ohne => tr('Ohne'),
      Filter.klar => tr('Klar'),
      Filter.warm => tr('Warm'),
      Filter.kuehl => tr('Kühl'),
      Filter.matt => tr('Matt'),
      Filter.kontrast => tr('Kontrast'),
      Filter.schwarzweiss => tr('Schwarzweiss'),
      Filter.retro => tr('Retro'),
      Filter.ausgebleicht => tr('Ausgebleicht'),
    };

enum Rahmen { ohne, weiss, sofortbild, linie, abgerundet }

String rahmenName(Rahmen r) => switch (r) {
      Rahmen.ohne => tr('Ohne'),
      Rahmen.weiss => tr('Weisser Rand'),
      Rahmen.sofortbild => tr('Sofortbild'),
      Rahmen.linie => tr('Dünne Linie'),
      Rahmen.abgerundet => tr('Abgerundet'),
    };

enum Pinsel { stift, marker, verpixeln, rechteck, kreis, pfeil, linie }

String pinselName(Pinsel p) => switch (p) {
      Pinsel.stift => tr('Stift'),
      Pinsel.marker => tr('Marker'),
      Pinsel.verpixeln => tr('Verpixeln'),
      Pinsel.rechteck => tr('Rechteck'),
      Pinsel.kreis => tr('Kreis'),
      Pinsel.pfeil => tr('Pfeil'),
      Pinsel.linie => tr('Linie'),
    };

/// Formen bestehen nur aus Anfang und Ende, Stift, Marker und Verpixeln aus vielen Punkten.
bool istForm(Pinsel p) => p == Pinsel.rechteck || p == Pinsel.kreis || p == Pinsel.pfeil || p == Pinsel.linie;

enum Seitenverhaeltnis { frei, original, quadrat, vierFuenf, dreiVier, neunSechzehn, sechzehnNeun }

String verhaeltnisName(Seitenverhaeltnis s) => switch (s) {
      Seitenverhaeltnis.frei => tr('Frei'),
      Seitenverhaeltnis.original => tr('Original'),
      Seitenverhaeltnis.quadrat => '1:1',
      Seitenverhaeltnis.vierFuenf => '4:5',
      Seitenverhaeltnis.dreiVier => '3:4',
      Seitenverhaeltnis.neunSechzehn => '9:16',
      Seitenverhaeltnis.sechzehnNeun => '16:9',
    };

/// Breite durch Höhe des Ausschnitts in Pixeln; null bei «Frei».
/// [original] ist das Seitenverhältnis des (gedrehten) Bildes.
double? verhaeltnisWert(Seitenverhaeltnis s, double original) => switch (s) {
      Seitenverhaeltnis.frei => null,
      Seitenverhaeltnis.original => original,
      Seitenverhaeltnis.quadrat => 1,
      Seitenverhaeltnis.vierFuenf => 4 / 5,
      Seitenverhaeltnis.dreiVier => 3 / 4,
      Seitenverhaeltnis.neunSechzehn => 9 / 16,
      Seitenverhaeltnis.sechzehnNeun => 16 / 9,
    };

/// Drehen, Spiegeln und Zuschnitt.
///
/// Reihenfolge auf dem (richtig ausgerichteten) Bild: zuerst waagrecht spiegeln, dann um
/// [vierteldrehungen] mal 90° im Uhrzeigersinn drehen. Das ergibt den «Arbeitsraum».
/// Darin wird das Bild um [winkel] Grad (Uhrzeigersinn) um seine Mitte gedreht und so weit
/// vergrössert, dass der Ausschnitt [zuschnitt] (Anteile 0..1 vom Arbeitsraum) ganz im Bild liegt.
class Geometrie {
  const Geometrie({
    this.vierteldrehungen = 0,
    this.gespiegelt = false,
    this.winkel = 0,
    this.zuschnitt = const Rect.fromLTRB(0, 0, 1, 1),
    this.verhaeltnis,
    this.wahl = Seitenverhaeltnis.frei,
  });

  final int vierteldrehungen;
  final bool gespiegelt;
  final double winkel;
  final Rect zuschnitt;

  /// Fest eingestelltes Verhältnis Breite/Höhe in Pixeln, null wenn frei.
  final double? verhaeltnis;
  final Seitenverhaeltnis wahl;

  bool get unveraendert =>
      vierteldrehungen == 0 && !gespiegelt && winkel == 0 && zuschnitt == const Rect.fromLTRB(0, 0, 1, 1);

  Geometrie copyWith({
    int? vierteldrehungen,
    bool? gespiegelt,
    double? winkel,
    Rect? zuschnitt,
    double? Function()? verhaeltnis,
    Seitenverhaeltnis? wahl,
  }) =>
      Geometrie(
        vierteldrehungen: vierteldrehungen ?? this.vierteldrehungen,
        gespiegelt: gespiegelt ?? this.gespiegelt,
        winkel: winkel ?? this.winkel,
        zuschnitt: zuschnitt ?? this.zuschnitt,
        verhaeltnis: verhaeltnis != null ? verhaeltnis() : this.verhaeltnis,
        wahl: wahl ?? this.wahl,
      );
}

/// Ein Strich oder eine Form. Punkte als Anteile 0..1 vom zugeschnittenen Bild,
/// [breite] als Anteil der kürzeren Bildseite.
class Strich {
  const Strich({required this.art, required this.farbe, required this.breite, required this.punkte});
  final Pinsel art;
  final Color farbe;
  final double breite;
  final List<Offset> punkte;

  Strich mitPunkten(List<Offset> p) => Strich(art: art, farbe: farbe, breite: breite, punkte: p);
}

/// Ein Text auf dem Bild. [mitte] als Anteil vom zugeschnittenen Bild,
/// [groesse] (Schriftgrösse) als Anteil der kürzeren Bildseite.
class TextEbene {
  const TextEbene({
    required this.text,
    required this.farbe,
    this.hintergrund = false,
    this.mitte = const Offset(0.5, 0.5),
    this.groesse = 0.08,
  });
  final String text;
  final Color farbe;
  final bool hintergrund;
  final Offset mitte;
  final double groesse;

  TextEbene copyWith({String? text, Color? farbe, bool? hintergrund, Offset? mitte, double? groesse}) => TextEbene(
        text: text ?? this.text,
        farbe: farbe ?? this.farbe,
        hintergrund: hintergrund ?? this.hintergrund,
        mitte: mitte ?? this.mitte,
        groesse: groesse ?? this.groesse,
      );
}

/// Der ganze Stand einer Bearbeitung.
class Bearbeitung {
  const Bearbeitung({
    this.werte = const {},
    this.filter = Filter.ohne,
    this.filterStaerke = 1,
    this.rahmen = Rahmen.ohne,
    this.geometrie = const Geometrie(),
    this.striche = const [],
    this.texte = const [],
  });

  /// Nur geänderte Regler stehen drin; was fehlt, ist 0.
  final Map<Anpassung, double> werte;
  final Filter filter;

  /// 0..1
  final double filterStaerke;
  final Rahmen rahmen;
  final Geometrie geometrie;
  final List<Strich> striche;
  final List<TextEbene> texte;

  double wert(Anpassung a) => werte[a] ?? 0;

  bool get unveraendert =>
      werte.values.every((v) => v == 0) &&
      filter == Filter.ohne &&
      rahmen == Rahmen.ohne &&
      geometrie.unveraendert &&
      striche.isEmpty &&
      texte.isEmpty;

  Bearbeitung mitWert(Anpassung a, double v) {
    final neu = Map<Anpassung, double>.of(werte);
    if (v == 0) {
      neu.remove(a);
    } else {
      neu[a] = v;
    }
    return copyWith(werte: neu);
  }

  Bearbeitung copyWith({
    Map<Anpassung, double>? werte,
    Filter? filter,
    double? filterStaerke,
    Rahmen? rahmen,
    Geometrie? geometrie,
    List<Strich>? striche,
    List<TextEbene>? texte,
  }) =>
      Bearbeitung(
        werte: werte ?? this.werte,
        filter: filter ?? this.filter,
        filterStaerke: filterStaerke ?? this.filterStaerke,
        rahmen: rahmen ?? this.rahmen,
        geometrie: geometrie ?? this.geometrie,
        striche: striche ?? this.striche,
        texte: texte ?? this.texte,
      );

  /// Setzt nur den Teil zurück, den [w] bearbeitet.
  Bearbeitung zuruecksetzen(Werkzeug w) => switch (w) {
        Werkzeug.anpassen => copyWith(werte: const {}),
        Werkzeug.zuschneiden => copyWith(geometrie: const Geometrie()),
        Werkzeug.filter => copyWith(filter: Filter.ohne, filterStaerke: 1),
        Werkzeug.rahmen => copyWith(rahmen: Rahmen.ohne),
        Werkzeug.zeichnen => copyWith(striche: const []),
        Werkzeug.text => copyWith(texte: const []),
      };

  /// Hat [w] etwas verändert? (für «Zurücksetzen»)
  bool veraendert(Werkzeug w) => switch (w) {
        Werkzeug.anpassen => werte.values.any((v) => v != 0),
        Werkzeug.zuschneiden => !geometrie.unveraendert,
        Werkzeug.filter => filter != Filter.ohne,
        Werkzeug.rahmen => rahmen != Rahmen.ohne,
        Werkzeug.zeichnen => striche.isNotEmpty,
        Werkzeug.text => texte.isNotEmpty,
      };
}

/// Rückgängig und Wiederholen: eine Liste von Ständen mit einem Zeiger.
class Verlauf {
  Verlauf(Bearbeitung start) : _staende = [start];
  final List<Bearbeitung> _staende;
  int _zeiger = 0;
  static const _hoechstens = 60;

  Bearbeitung get aktuell => _staende[_zeiger];
  bool get kannZurueck => _zeiger > 0;
  bool get kannVor => _zeiger < _staende.length - 1;

  void merken(Bearbeitung neu) {
    if (identical(neu, aktuell)) return;
    _staende.removeRange(_zeiger + 1, _staende.length);
    _staende.add(neu);
    if (_staende.length > _hoechstens) _staende.removeAt(0);
    _zeiger = _staende.length - 1;
  }

  Bearbeitung zurueck() {
    if (kannZurueck) _zeiger--;
    return aktuell;
  }

  Bearbeitung vor() {
    if (kannVor) _zeiger++;
    return aktuell;
  }
}
