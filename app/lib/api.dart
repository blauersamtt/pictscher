// Verbindung zum Pictscher-Server: Adresse finden (Heimnetz oder Tailscale), anmelden, Anfragen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'modelle.dart';
import 'speicher.dart';
import 'sprache.dart';

class ApiFehler implements Exception {
  ApiFehler(this.meldung, {this.status, this.code});
  final String meldung;
  final int? status;
  final String? code;
  bool get abgemeldet => status == 401;
  @override
  String toString() => meldung;
}

class Api {
  Api(this.speicher);

  final Speicher speicher;
  final http.Client _client = http.Client();

  /// Die Adresse, über die der Server gerade erreichbar ist.
  String? basis;
  String? get token => speicher.token;
  bool get angemeldet => token != null && speicher.adressen.isNotEmpty;

  Map<String, String> get kopf => {
        if (token != null) 'Authorization': 'Bearer $token',
      };

  /// Adresse normalisieren: "192.168.1.5" → "http://192.168.1.5:3210".
  static String normalisieren(String eingabe) {
    var a = eingabe.trim();
    if (a.isEmpty) return a;
    if (!a.toLowerCase().startsWith('http://') && !a.toLowerCase().startsWith('https://')) a = 'http://$a';
    while (a.endsWith('/')) {
      a = a.substring(0, a.length - 1);
    }
    final uri = Uri.tryParse(a);
    if (uri != null && uri.scheme == 'http' && !RegExp(r':\d+$').hasMatch(uri.authority)) a = '$a:3210';
    return a;
  }

  /// Prüft, ob unter der Adresse ein Pictscher-Server antwortet.
  Future<bool> erreichbar(String adresse, {Duration zeit = const Duration(seconds: 3)}) async {
    try {
      final r = await _client.get(Uri.parse('$adresse/api/einrichtung')).timeout(zeit);
      if (r.statusCode != 200) return false;
      final j = jsonDecode(r.body);
      return j is Map && j.containsKey('eingerichtet');
    } catch (_) {
      return false;
    }
  }

  /// Sucht unter den bekannten Adressen die erste erreichbare (zuerst Heimnetz, dann Tailscale).
  Future<String?> verbindungFinden() async {
    final kandidaten = speicher.adressen;
    if (kandidaten.isEmpty) return null;
    // Alle gleichzeitig prüfen, die erste in der Reihenfolge gewinnt
    final ergebnisse = await Future.wait(kandidaten.map((a) => erreichbar(a)));
    for (var i = 0; i < kandidaten.length; i++) {
      if (ergebnisse[i]) return basis = kandidaten[i];
    }
    basis = null;
    return null;
  }

  Uri _uri(String pfad, [Map<String, String>? query]) {
    final b = basis;
    if (b == null) throw ApiFehler(tr('Der Server ist gerade nicht erreichbar.'), code: 'offline');
    return Uri.parse('$b/api$pfad').replace(queryParameters: (query?.isEmpty ?? true) ? null : query);
  }

  Future<dynamic> _senden(Future<http.Response> Function() anfrage, {bool nochmal = true}) async {
    http.Response r;
    try {
      r = await anfrage().timeout(const Duration(seconds: 30));
    } on ApiFehler {
      rethrow;
    } catch (_) {
      // Netz gewechselt (WLAN → mobil)? Einmal neu suchen und wiederholen.
      if (nochmal && await verbindungFinden() != null) return _senden(anfrage, nochmal: false);
      throw ApiFehler(tr('Der Server ist gerade nicht erreichbar.'), code: 'offline');
    }
    dynamic j;
    try {
      j = r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      j = null;
    }
    if (r.statusCode >= 400) {
      final meldung = j is Map && j['fehler'] is String ? j['fehler'] as String : tr('Fehler {status}', {'status': r.statusCode});
      throw ApiFehler(meldung, status: r.statusCode, code: j is Map ? j['code'] as String? : null);
    }
    return j;
  }

  Map<String, String> get _jsonKopf => {...kopf, 'Content-Type': 'application/json'};

  Future<dynamic> get(String pfad, [Map<String, String>? query]) =>
      _senden(() => _client.get(_uri(pfad, query), headers: kopf));
  Future<dynamic> post(String pfad, [Object? daten]) =>
      _senden(() => _client.post(_uri(pfad), headers: _jsonKopf, body: jsonEncode(daten ?? {})));
  Future<dynamic> patch(String pfad, Object daten) =>
      _senden(() => _client.patch(_uri(pfad), headers: _jsonKopf, body: jsonEncode(daten)));
  Future<dynamic> put(String pfad, Object daten) =>
      _senden(() => _client.put(_uri(pfad), headers: _jsonKopf, body: jsonEncode(daten)));
  Future<dynamic> delete(String pfad) => _senden(() => _client.delete(_uri(pfad), headers: kopf));

  // ── Anmeldung ──

  Future<Benutzer> anmelden(String adresse, String name, String passwort) async {
    final a = normalisieren(adresse);
    if (!await erreichbar(a, zeit: const Duration(seconds: 6))) {
      throw ApiFehler(tr('Unter {adresse} antwortet kein Pictscher-Server. Stimmt die Adresse, und ist das Handy im selben Netz?', {'adresse': a}));
    }
    basis = a;
    final j = await post('/anmelden', {'benutzername': name, 'passwort': passwort, 'geraet': geraetename()});
    final token = j['token'] as String?;
    if (token == null) throw ApiFehler(tr('Der Server hat kein Token geschickt. Ist er auf dem neusten Stand?'));
    await speicher.anmeldungSpeichern(token, a);
    final benutzer = Benutzer.aus(j['benutzer'] as Map<String, dynamic>);
    await speicher.benutzerSpeichern(benutzer);
    await adressenAbgleichen();
    return benutzer;
  }

  /// Übernimmt Heimnetz- und Tailscale-Adresse vom Server, damit die App unterwegs weiterfindet.
  Future<void> adressenAbgleichen() async {
    try {
      final j = await get('/adressen') as Map<String, dynamic>;
      final vomServer = <String>[
        if (j['heimnetz'] is String) normalisieren(j['heimnetz'] as String),
        if (j['tailscale'] is String) normalisieren(j['tailscale'] as String),
      ];
      // Die Adresse, mit der man sich angemeldet hat, bleibt vorne
      final alle = <String>[...speicher.adressen.take(1), ...vomServer, ...speicher.adressen];
      await speicher.adressenSetzen(alle.where((a) => a.isNotEmpty).toSet().toList());
    } catch (_) {/* nicht wichtig */}
  }

  Future<void> abmelden() async {
    try {
      await post('/abmelden');
    } catch (_) {}
    await speicher.abmelden();
    basis = null;
  }

  static String geraetename() {
    final system = Platform.isAndroid ? 'Android' : Platform.operatingSystem;
    return 'Pictscher-App ($system)';
  }

  // ── Inhalte ──

  Future<Benutzer> ich() async => Benutzer.aus((await get('/ich'))['benutzer'] as Map<String, dynamic>);

  /// Wohin das Handy-Backup geht: `Backup/<Name>`, ein Ordner pro Person.
  /// Ältere Server kennen das noch nicht, dann wie früher `Meine Fotos/Handy`.
  /// Version und Grösse des Servers; für Admins auch, ob es ein Update gibt.
  Future<({String version, int medien, int bytes, String? update})> status() async {
    final j = await get('/status') as Map<String, dynamic>;
    return (
      version: j['version'] as String? ?? '?',
      medien: (j['medien'] as num?)?.toInt() ?? 0,
      bytes: (j['bytes'] as num?)?.toInt() ?? 0,
      update: (j['update'] as Map?)?['version'] as String?,
    );
  }

  /// Welche dieser NAS-IDs liegen nicht im eigenen Backup-Ordner? (Ältere Server: Fehler 404.)
  Future<List<String>> backupPruefen(List<String> ids) async {
    final j = await post('/backup/pruefen', {'ids': ids});
    return ((j['fehlen'] as List?) ?? []).cast<String>();
  }

  Future<({String ordnerId, String relpfad})> backupZiel() async {
    try {
      final j = await post('/backup/ziel', {});
      return (ordnerId: j['ordnerId'] as String, relpfad: '');
    } on ApiFehler catch (f) {
      if (f.status != 404) rethrow;
      final eigen = (await bereiche()).where((b) => b.art == 'eigen').firstOrNull;
      if (eigen == null) throw ApiFehler(tr('Kein eigener Bereich auf dem Server gefunden.'));
      return (ordnerId: eigen.ordnerId, relpfad: 'Handy');
    }
  }

  Future<List<Bereich>> bereiche() async {
    final j = await get('/bereiche');
    return (j['bereiche'] as List).map((e) => Bereich.aus(e as Map<String, dynamic>)).toList();
  }

  Future<OrdnerInhalt> ordner(String id) async =>
      OrdnerInhalt.aus(await get('/ordner/$id') as Map<String, dynamic>);

  Future<List<Unterordner>> unterordner(String id) async {
    final j = await get('/ordner/$id/unterordner');
    return (j['unterordner'] as List).map((e) => Unterordner.aus(e as Map<String, dynamic>)).toList();
  }

  Future<({List<Medium> medien, bool mehr})> zeitleiste({Medium? nach, int anzahl = 200}) async {
    final j = await get('/zeitleiste', {
      'anzahl': '$anzahl',
      // Fotos ohne Datum kommen am Schluss; der Server zählt sie als «Jahr 1»
      if (nach != null) 'vor': (nach.aufgenommen?.toUtc() ?? DateTime.utc(1)).toIso8601String(),
      if (nach != null) 'vorId': nach.id,
    });
    return (
      medien: (j['medien'] as List).map((e) => Medium.aus(e as Map<String, dynamic>)).toList(),
      mehr: j['mehr'] == true,
    );
  }

  Future<void> ordnerAnlegen(String elternId, String name) => post('/ordner/$elternId/unterordner', {'name': name});
  Future<void> ordnerUmbenennen(String id, String name) => patch('/ordner/$id', {'name': name});
  Future<void> ordnerVerschieben(String id, String zielId) => post('/ordner/$id/verschieben', {'zielId': zielId});
  Future<void> ordnerLoeschen(String id) => delete('/ordner/$id');
  Future<void> medienLoeschen(List<String> ids) => post('/medien/loeschen', {'ids': ids});
  Future<void> medienVerschieben(List<String> ids, String zielId) =>
      post('/medien/verschieben', {'ids': ids, 'zielId': zielId});
  Future<void> favoritSetzen(String id, bool favorit) => patch('/medien/$id', {'favorit': favorit});

  String vorschauUrl(String id, {bool gross = false}) =>
      '${basis ?? ''}/api/medien/$id/vorschau/${gross ? 'gross' : 'klein'}';
  String videoUrl(String id) => '${basis ?? ''}/api/medien/$id/video';

  /// Lädt eine Datei hoch. [relpfad] wie "Handy/2026/12" legt Unterordner an.
  /// Gibt den Status des Servers zurück: "neu", "duplikat" oder "uebersprungen", dazu die ID auf dem NAS.
  Future<({String status, String? grund, String? id})> hochladen(String zielId, File datei, String dateiname,
      {String relpfad = ''}) async {
    final b = basis;
    if (b == null) throw ApiFehler(tr('Der Server ist gerade nicht erreichbar.'), code: 'offline');
    final anfrage = http.MultipartRequest('POST', Uri.parse('$b/api/ordner/$zielId/hochladen'))
      ..headers.addAll(kopf)
      ..fields['relpfad'] = relpfad
      ..files.add(await http.MultipartFile.fromPath('datei', datei.path, filename: dateiname));
    final antwort = await http.Response.fromStream(await _client.send(anfrage).timeout(const Duration(minutes: 30)));
    final j = antwort.body.isEmpty ? null : jsonDecode(utf8.decode(antwort.bodyBytes));
    if (antwort.statusCode >= 400) {
      throw ApiFehler(j is Map && j['fehler'] is String ? j['fehler'] as String : tr('Fehler {status}', {'status': antwort.statusCode}),
          status: antwort.statusCode);
    }
    final e = ((j as Map)['ergebnisse'] as List).first as Map;
    return (status: e['status'] as String, grund: e['grund'] as String?, id: e['id'] as String?);
  }

  /// Welche Fingerabdrücke (SHA-1, hex) liegen sicher auf dem NAS? Antwort: Abdruck → NAS-ID.
  Future<Map<String, String>> abdrueckePruefen(List<String> abdruecke) async {
    final j = await post('/medien/abdruecke', {'abdruecke': abdruecke});
    return ((j['vorhanden'] as Map?) ?? {}).map((k, v) => MapEntry(k as String, v as String));
  }

  String originalUrl(String id) => '${basis ?? ''}/api/medien/$id/original';
}
