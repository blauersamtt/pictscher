// Alles, was die App sich merkt: Anmeldung (verschlüsselt), Adressen, Backup-Einstellungen,
// und welche Handy-Fotos schon gesichert sind. Funktioniert auch im Hintergrund-Isolat.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'modelle.dart';

/// Wann gesichert werden darf, getrennt für WLAN und mobile Daten.
enum Wann { immer, laden, nie }

Wann _wann(String? s, Wann standard) => Wann.values.firstWhere((w) => w.name == s, orElse: () => standard);

class Regel {
  Regel({this.wlan = Wann.immer, this.mobil = Wann.laden});
  Wann wlan, mobil;
  Map<String, dynamic> zuJson() => {'wlan': wlan.name, 'mobil': mobil.name};
  factory Regel.aus(Map<String, dynamic>? j) =>
      Regel(wlan: _wann(j?['wlan'] as String?, Wann.immer), mobil: _wann(j?['mobil'] as String?, Wann.laden));
}

/// Ein Zeitfenster fürs Backup, z. B. 22:00–06:00 an allen Tagen.
/// [von] und [bis] in Minuten seit Mitternacht; [bis] <= [von] heisst: über Mitternacht (gleich = 24 Stunden).
/// [tage]: Wochentage wie [DateTime.weekday] (1 = Montag … 7 = Sonntag), an denen das Fenster beginnt.
class Zeitfenster {
  Zeitfenster({this.von = 22 * 60, this.bis = 6 * 60, Set<int>? tage}) : tage = tage ?? {1, 2, 3, 4, 5, 6, 7};
  int von, bis;
  Set<int> tage;

  static int _vorher(int tag) => tag == 1 ? 7 : tag - 1;

  /// Liegt [t] in diesem Fenster?
  bool enthaelt(DateTime t) {
    final m = t.hour * 60 + t.minute;
    if (von < bis) return tage.contains(t.weekday) && m >= von && m < bis;
    // Über Mitternacht: der Abend gehört zum Starttag, der Morgen zum Tag davor
    return (tage.contains(t.weekday) && m >= von) || (tage.contains(_vorher(t.weekday)) && m < bis);
  }

  /// Nächster Beginn dieses Fensters ab [t] (innerhalb einer Woche), sonst null.
  DateTime? naechsterBeginn(DateTime t) {
    if (tage.isEmpty) return null;
    for (var i = 0; i <= 7; i++) {
      // Mit Stunde und Minute statt + Duration: bleibt auch bei der Zeitumstellung richtig
      final beginn = DateTime(t.year, t.month, t.day + i, von ~/ 60, von % 60);
      if (tage.contains(beginn.weekday) && beginn.isAfter(t)) return beginn;
    }
    return null;
  }

  Map<String, dynamic> zuJson() => {'von': von, 'bis': bis, 'tage': (tage.toList()..sort())};
  factory Zeitfenster.aus(Map<String, dynamic> j) => Zeitfenster(
        von: ((j['von'] as num?)?.toInt() ?? 22 * 60).clamp(0, 24 * 60 - 1),
        bis: ((j['bis'] as num?)?.toInt() ?? 6 * 60).clamp(0, 24 * 60 - 1),
        tage: ((j['tage'] as List?) ?? const [1, 2, 3, 4, 5, 6, 7]).map((t) => (t as num).toInt()).where((t) => t >= 1 && t <= 7).toSet(),
      );
}

/// Einstellung pro Handy-Album. Ohne eigenes Ziel: `Backup/<Name>/Jahr/Monat`.
class AlbumWahl {
  AlbumWahl({this.aktiv = false, this.zielId, this.zielName, this.nachMonat = true});
  bool aktiv;
  String? zielId, zielName;
  bool nachMonat;
  Map<String, dynamic> zuJson() => {'aktiv': aktiv, 'zielId': zielId, 'zielName': zielName, 'nachMonat': nachMonat};
  factory AlbumWahl.aus(Map<String, dynamic> j) => AlbumWahl(
        aktiv: j['aktiv'] == true,
        zielId: j['zielId'] as String?,
        zielName: j['zielName'] as String?,
        nachMonat: j['nachMonat'] != false,
      );
}

class BackupEinstellungen {
  BackupEinstellungen(
      {this.aktiv = false, Regel? fotos, Regel? videos, Map<String, AlbumWahl>? alben, this.nurZuZeiten = false, List<Zeitfenster>? zeiten})
      : fotos = fotos ?? Regel(),
        videos = videos ?? Regel(),
        alben = alben ?? {},
        zeiten = zeiten ?? [];
  bool aktiv;
  Regel fotos, videos;
  Map<String, AlbumWahl> alben;

  /// Automatisches Backup nur in den [zeiten] (sonst jederzeit). «Jetzt sichern» geht immer.
  bool nurZuZeiten;
  List<Zeitfenster> zeiten;

  /// Darf das automatische Backup zur Zeit [t] laufen? Ohne gültige Zeiten: immer.
  bool zeitErlaubt(DateTime t) {
    final gueltig = zeiten.where((z) => z.tage.isNotEmpty);
    return !nurZuZeiten || gueltig.isEmpty || gueltig.any((z) => z.enthaelt(t));
  }

  /// Wann das nächste Zeitfenster beginnt (für «Wartet bis …»).
  DateTime? naechsteZeit(DateTime t) {
    DateTime? beste;
    for (final z in zeiten) {
      final b = z.naechsterBeginn(t);
      if (b != null && (beste == null || b.isBefore(beste))) beste = b;
    }
    return beste;
  }

  Map<String, dynamic> zuJson() => {
        'aktiv': aktiv,
        'fotos': fotos.zuJson(),
        'videos': videos.zuJson(),
        'alben': alben.map((k, v) => MapEntry(k, v.zuJson())),
        'nurZuZeiten': nurZuZeiten,
        'zeiten': [for (final z in zeiten) z.zuJson()],
      };
  factory BackupEinstellungen.aus(Map<String, dynamic> j) => BackupEinstellungen(
        aktiv: j['aktiv'] == true,
        fotos: Regel.aus(j['fotos'] as Map<String, dynamic>?),
        videos: Regel.aus(j['videos'] as Map<String, dynamic>?),
        alben: ((j['alben'] as Map?) ?? {})
            .map((k, v) => MapEntry(k as String, AlbumWahl.aus(v as Map<String, dynamic>))),
        nurZuZeiten: j['nurZuZeiten'] == true,
        zeiten: [for (final z in (j['zeiten'] as List?) ?? const []) Zeitfenster.aus(z as Map<String, dynamic>)],
      );
}

class Speicher {
  Speicher._(this._prefs, this.token);

  static const _sicher = FlutterSecureStorage();
  final SharedPreferences _prefs;
  String? token;

  static Future<Speicher> laden() async {
    final prefs = await SharedPreferences.getInstance();
    String? token;
    try {
      token = await _sicher.read(key: 'token');
    } catch (_) {
      token = null; // Schlüsselbund kaputt (z. B. nach Wiederherstellung): neu anmelden
    }
    return Speicher._(prefs, token);
  }

  /// Neu von der Platte lesen (der Hintergrund-Dienst schreibt im anderen Isolat).
  Future<void> neuLaden() => _prefs.reload();

  List<String> get adressen => _prefs.getStringList('adressen') ?? const [];
  Future<void> adressenSetzen(List<String> a) => _prefs.setStringList('adressen', a);

  Benutzer? get benutzer {
    final s = _prefs.getString('benutzer');
    return s == null ? null : Benutzer.aus(jsonDecode(s) as Map<String, dynamic>);
  }

  Future<void> benutzerSpeichern(Benutzer b) => _prefs.setString('benutzer', jsonEncode(b.zuJson()));

  Future<void> anmeldungSpeichern(String neu, String adresse) async {
    token = neu;
    await _sicher.write(key: 'token', value: neu);
    final rest = adressen.where((a) => a != adresse);
    await adressenSetzen([adresse, ...rest]);
  }

  Future<void> abmelden() async {
    token = null;
    await _sicher.delete(key: 'token');
    await _prefs.remove('benutzer');
    final b = backup..aktiv = false;
    await backupSpeichern(b);
  }

  BackupEinstellungen get backup {
    final s = _prefs.getString('backup');
    return s == null ? BackupEinstellungen() : BackupEinstellungen.aus(jsonDecode(s) as Map<String, dynamic>);
  }

  Future<void> backupSpeichern(BackupEinstellungen b) => _prefs.setString('backup', jsonEncode(b.zuJson()));

  /// Beim Teilen zuletzt gewählt: optimiert (true) oder Original (false).
  bool get teilenOptimiert => _prefs.getBool('teilenOptimiert') ?? false;
  Future<void> teilenOptimiertSetzen(bool optimiert) => _prefs.setBool('teilenOptimiert', optimiert);

  /// Letzter Lauf des Backups, für die Anzeige.
  ({DateTime? zeit, String meldung, int gesichert, int offen}) get backupStand => (
        zeit: DateTime.tryParse(_prefs.getString('backupZeit') ?? ''),
        meldung: _prefs.getString('backupMeldung') ?? '',
        gesichert: _prefs.getInt('backupGesichert') ?? 0,
        offen: _prefs.getInt('backupOffen') ?? 0,
      );

  Future<void> backupStandSetzen(String meldung, {int? gesichert, int? offen}) async {
    await _prefs.setString('backupZeit', DateTime.now().toIso8601String());
    await _prefs.setString('backupMeldung', meldung);
    if (gesichert != null) await _prefs.setInt('backupGesichert', gesichert);
    if (offen != null) await _prefs.setInt('backupOffen', offen);
  }

  // ── Bereits gesicherte Handy-Fotos (eine ID pro Zeile, nur anhängen) ──

  static Future<File> _gesichertDatei() async =>
      File('${(await getApplicationSupportDirectory()).path}/gesichert.txt');

  static Future<Set<String>> gesichertLesen() async {
    final f = await _gesichertDatei();
    if (!await f.exists()) return {};
    return (await f.readAsLines()).where((l) => l.isNotEmpty).map((l) => l.split('\t').first).toSet();
  }

  /// Handy-Foto → Foto auf dem NAS, soweit vom Backup bekannt.
  static Future<Map<String, String>> zuordnungLesen() async {
    final f = await _gesichertDatei();
    if (!await f.exists()) return {};
    final m = <String, String>{};
    for (final l in await f.readAsLines()) {
      final teile = l.split('\t');
      if (teile.length == 2 && teile[1].isNotEmpty) m[teile[0]] = teile[1];
    }
    return m;
  }

  /// Merkt sich ein gesichertes Handy-Foto; mit [nasId], wenn der Server sie genannt hat.
  static Future<void> gesichertMerken(String assetId, [String? nasId]) async {
    final f = await _gesichertDatei();
    await f.writeAsString(nasId == null ? '$assetId\n' : '$assetId\t$nasId\n', mode: FileMode.append, flush: true);
  }

  static Future<void> gesichertVergessen(Iterable<String> ids) async {
    final weg = ids.toSet();
    final f = await _gesichertDatei();
    if (!await f.exists()) return;
    final rest = (await f.readAsLines()).where((l) => l.isNotEmpty && !weg.contains(l.split('\t').first)).toList();
    await f.writeAsString(rest.isEmpty ? '' : '${rest.join('\n')}\n', flush: true);
  }
}
