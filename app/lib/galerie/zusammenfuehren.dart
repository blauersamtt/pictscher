// Führt zwei nach Datum sortierte Quellen (Handy und NAS) zu einer Zeitleiste zusammen.
// Liegt ein Foto an beiden Orten, erscheint es nur einmal. Reines Dart, damit es sich testen lässt.

/// Ein Platz in der Zeitleiste: das Foto auf dem Handy, auf dem NAS oder an beiden Orten.
class Paar<L, N> {
  Paar({this.lokal, this.nas});
  L? lokal;
  N? nas;
}

/// Zieht seitenweise aus beiden Quellen und gibt nur weiter, was sicher richtig einsortiert ist:
/// Ein Foto kommt erst in die Liste, wenn beide Quellen weit genug geladen sind, dass sein
/// Gegenstück (gleicher Name, höchstens [fenster] Zeitunterschied) schon da wäre.
class Zusammenfuehrer<L, N> {
  Zusammenfuehrer({
    required this.lokalLaden,
    required this.nasLaden,
    required this.lokalZeit,
    required this.nasZeit,
    required this.lokalName,
    required this.nasName,
    required this.nasId,
    this.zuordnung = const {},
    this.lokalId,
    this.fenster = const Duration(hours: 26),
  });

  /// Nächste Seite; eine leere Liste heisst: fertig.
  final Future<List<L>> Function() lokalLaden;
  final Future<List<N>> Function() nasLaden;
  final DateTime Function(L) lokalZeit;
  final DateTime? Function(N) nasZeit;
  final String Function(L) lokalName;
  final String Function(N) nasName;
  final String Function(N) nasId;

  /// Vom Backup bekannt: Handy-Foto → NAS-Foto. Trifft auch bei umbenannten Dateien.
  final Map<String, String> zuordnung;
  final String Function(L)? lokalId;

  /// Wie weit Handy- und NAS-Zeit auseinander liegen dürfen (Zeitzonen!).
  final Duration fenster;

  /// Die fertige, sortierte Zeitleiste. Wächst mit jedem [weiter].
  final List<Paar<L, N>> liste = [];

  final List<N> _ohneDatum = [];
  final List<L> _lokal = [];
  final List<N> _nas = [];
  DateTime? _lokalBis, _nasBis;
  bool lokalFertig = false, nasFertig = false;

  /// Fehler der NAS-Quelle (z. B. offline). Dann zeigt die Zeitleiste nur noch das Handy.
  Object? nasFehler;

  bool get fertig => lokalFertig && nasFertig && _lokal.isEmpty && _nas.isEmpty && _ohneDatum.isEmpty;

  /// NAS nicht mehr fragen (offline oder kein Zugang); bereits Geladenes bleibt.
  void nasAbschalten([Object? fehler]) {
    nasFertig = true;
    nasFehler = fehler;
    _einreihen();
  }

  void lokalAbschalten() {
    lokalFertig = true;
    _einreihen();
  }

  /// Lädt aus der Quelle, die zurückliegt, bis etwas Neues einsortiert ist.
  /// Gibt die Anzahl neu eingereihter Plätze zurück.
  Future<int> weiter() async {
    final vorher = liste.length;
    while (liste.length == vorher && !fertig) {
      final lokalDran = !lokalFertig &&
          (nasFertig || _lokalBis == null || (_nasBis != null && !_lokalBis!.isBefore(_nasBis!)));
      if (lokalDran) {
        final teil = await lokalLaden();
        if (teil.isEmpty) {
          lokalFertig = true;
        } else {
          _lokal.addAll(teil);
          _lokalBis = lokalZeit(teil.last);
        }
      } else if (!nasFertig) {
        try {
          final teil = await nasLaden();
          if (teil.isEmpty) {
            nasFertig = true;
          } else {
            for (final n in teil) {
              final z = nasZeit(n);
              if (z == null) {
                _ohneDatum.add(n);
              } else {
                _nas.add(n);
                _nasBis = z;
              }
            }
          }
        } catch (f) {
          nasFertig = true;
          nasFehler = f;
        }
      } else {
        break;
      }
      _einreihen();
    }
    return liste.length - vorher;
  }

  void _einreihen() {
    // Alles, was neuer ist als diese Grenze, hat sein Gegenstück sicher schon geladen
    DateTime? grenze;
    var warten = false;
    for (final (bis, fertig) in [(_lokalBis, lokalFertig), (_nasBis, nasFertig)]) {
      if (fertig) continue;
      if (bis == null) {
        warten = true; // diese Quelle hat noch kein Foto mit Datum geliefert
        continue;
      }
      final g = bis.add(fenster);
      if (grenze == null || g.isAfter(grenze)) grenze = g;
    }
    if (warten) return;
    bool reif(DateTime z) => grenze == null || z.isAfter(grenze);

    final nachName = <String, List<N>>{};
    final nachId = <String, N>{};
    for (final n in _nas) {
      nachName.putIfAbsent(schluessel(nasName(n)), () => []).add(n);
      nachId[nasId(n)] = n;
    }
    final vergeben = <N>{};
    final neu = <Paar<L, N>>[];
    final rest = <L>[];
    for (final l in _lokal) {
      final z = lokalZeit(l);
      if (!reif(z)) {
        rest.add(l);
        continue;
      }
      N? partner;
      final bekannt = lokalId == null ? null : zuordnung[lokalId!(l)];
      if (bekannt != null) partner = nachId[bekannt];
      if (partner != null && vergeben.contains(partner)) partner = null;
      if (partner == null) {
        for (final n in nachName[schluessel(lokalName(l))] ?? <N>[]) {
          if (vergeben.contains(n)) continue;
          if (nasZeit(n)!.difference(z).abs() <= fenster) {
            partner = n;
            break;
          }
        }
      }
      if (partner != null) vergeben.add(partner);
      neu.add(Paar(lokal: l, nas: partner));
    }
    final nasRest = <N>[];
    for (final n in _nas) {
      if (vergeben.contains(n)) continue;
      if (reif(nasZeit(n)!)) {
        neu.add(Paar(nas: n));
      } else {
        nasRest.add(n);
      }
    }
    _nas
      ..clear()
      ..addAll(nasRest);
    _lokal
      ..clear()
      ..addAll(rest);
    neu.sort((a, b) => _zeit(b).compareTo(_zeit(a)));
    liste.addAll(neu);
    // Fotos ohne Aufnahmedatum ganz am Schluss
    if (lokalFertig && nasFertig && _lokal.isEmpty && _nas.isEmpty && _ohneDatum.isNotEmpty) {
      liste.addAll(_ohneDatum.map((n) => Paar<L, N>(nas: n)));
      _ohneDatum.clear();
    }
  }

  DateTime _zeit(Paar<L, N> p) => p.lokal != null ? lokalZeit(p.lokal as L) : nasZeit(p.nas as N)!;

  /// Gross/klein egal, Endung egal (das NAS hat ein HEIC vielleicht als JPG bekommen).
  static String schluessel(String name) {
    final n = name.toLowerCase().trim();
    final punkt = n.lastIndexOf('.');
    return punkt > 0 ? n.substring(0, punkt) : n;
  }
}
