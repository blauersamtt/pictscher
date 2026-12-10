// Datenmodelle, wie sie der Server unter /api liefert.

import 'sprache.dart';

/// Rechte-Stufen: 1 ansehen, 2 hochladen, 3 bearbeiten.
const ansehen = 1, hochladen = 2, bearbeiten = 3;

class Benutzer {
  Benutzer({required this.id, required this.benutzername, required this.anzeigename, required this.istAdmin});
  final String id, benutzername, anzeigename;
  final bool istAdmin;

  factory Benutzer.aus(Map<String, dynamic> j) => Benutzer(
        id: j['id'] as String,
        benutzername: j['benutzername'] as String,
        anzeigename: j['anzeigename'] as String,
        istAdmin: j['istAdmin'] == true,
      );
  Map<String, dynamic> zuJson() =>
      {'id': id, 'benutzername': benutzername, 'anzeigename': anzeigename, 'istAdmin': istAdmin};
}

class Bereich {
  Bereich({required this.ordnerId, required this.name, required this.art, this.von, required this.stufe, this.ausgeblendet = false,
      this.anzahl = 0, this.titel});
  final String ordnerId, name, art;
  final String? von;
  final int stufe;
  /// Fotos und Videos im ganzen Bereich; [titel]: neuestes Foto als Titelbild (ältere Server: keins).
  final int anzahl;
  final String? titel;
  /// In der Web-Seitenleiste ausgeblendet: dann auch in der App nicht in der Liste.
  final bool ausgeblendet;

  /// «Meine Fotos» gibt es nicht als Ordner auf dem NAS, darum darf es übersetzt werden.
  String get anzeigename => anzeigeName(name);

  factory Bereich.aus(Map<String, dynamic> j) => Bereich(
        ordnerId: j['ordnerId'] as String,
        name: j['name'] as String,
        art: j['art'] as String,
        von: j['von'] as String?,
        stufe: (j['stufe'] as num).toInt(),
        ausgeblendet: j['ausgeblendet'] == true,
        anzahl: (j['anzahl'] as num?)?.toInt() ?? 0,
        titel: j['titel'] as String?,
      );
}

/// Der eigene Bereich heisst auf dem Server «Meine Fotos»; alle anderen Namen sind echte Ordner.
String anzeigeName(String name) => name == 'Meine Fotos' ? tr('Meine Fotos') : name;

class Medium {
  Medium({
    required this.id,
    required this.dateiname,
    required this.art,
    this.breite,
    this.hoehe,
    this.aufgenommen,
    this.dauerMs,
    this.favorit = false,
    this.vorschauStatus = 'offen',
  });
  final String id, dateiname, art, vorschauStatus;
  final int? breite, hoehe, dauerMs;
  final DateTime? aufgenommen;
  bool favorit;

  bool get istVideo => art == 'video';
  double get seitenverhaeltnis => (breite != null && hoehe != null && hoehe! > 0) ? breite! / hoehe! : 1;

  factory Medium.aus(Map<String, dynamic> j) => Medium(
        id: j['id'] as String,
        dateiname: j['dateiname'] as String,
        art: j['art'] as String,
        breite: (j['breite'] as num?)?.toInt(),
        hoehe: (j['hoehe'] as num?)?.toInt(),
        aufgenommen: j['aufgenommen_am'] == null ? null : DateTime.tryParse(j['aufgenommen_am'] as String)?.toLocal(),
        dauerMs: (j['dauer_ms'] as num?)?.toInt(),
        favorit: j['favorit'] == true,
        vorschauStatus: (j['vorschau_status'] as String?) ?? 'offen',
      );
}

class Unterordner {
  Unterordner({required this.id, required this.name, this.anzahl = 0, this.vorschau = const [], this.hatKinder = false});
  final String id, name;
  final int anzahl;
  final List<String> vorschau;
  final bool hatKinder;

  factory Unterordner.aus(Map<String, dynamic> j) => Unterordner(
        id: j['id'] as String,
        name: j['name'] as String,
        anzahl: (j['anzahl'] as num?)?.toInt() ?? 0,
        vorschau: ((j['vorschau'] as List?) ?? const []).cast<String>(),
        hatKinder: j['hatKinder'] == true,
      );
}

class Brotkrume {
  Brotkrume(this.id, this.name);
  final String id, name;
}

class OrdnerInhalt {
  OrdnerInhalt({
    required this.id,
    required this.name,
    required this.stufe,
    required this.istWurzel,
    required this.nurLesen,
    required this.brotkrumen,
    required this.unterordner,
    required this.medien,
  });
  final String id, name;
  final int stufe;
  final bool istWurzel, nurLesen;
  final List<Brotkrume> brotkrumen;
  final List<Unterordner> unterordner;
  final List<Medium> medien;

  bool get darfHochladen => stufe >= hochladen && !nurLesen;
  bool get darfBearbeiten => stufe >= bearbeiten && !nurLesen;
  bool get vorschauenOffen => medien.any((m) => m.vorschauStatus == 'offen');

  factory OrdnerInhalt.aus(Map<String, dynamic> j) {
    final o = j['ordner'] as Map<String, dynamic>;
    return OrdnerInhalt(
      id: o['id'] as String,
      name: o['name'] as String,
      stufe: (o['stufe'] as num).toInt(),
      istWurzel: o['istWurzel'] == true,
      nurLesen: o['nurLesen'] == true,
      brotkrumen: (j['brotkrumen'] as List)
          .map((b) => Brotkrume((b as Map)['id'] as String, b['name'] as String))
          .toList(),
      unterordner: (j['unterordner'] as List).map((e) => Unterordner.aus(e as Map<String, dynamic>)).toList(),
      medien: (j['medien'] as List).map((e) => Medium.aus(e as Map<String, dynamic>)).toList(),
    );
  }
}
