// Handy-Backup: sichert neue Fotos und Videos aus den gewählten Alben auf den Server.
// Läuft im Vordergrund («Jetzt sichern») und alle 15 Minuten im Hintergrund (WorkManager),
// auf Wunsch nur in eingestellten Zeitfenstern («Mehr › Wann sichern»).
// Reines Backup: Was auf dem Handy gelöscht wird, bleibt auf dem NAS.
import 'dart:async';
import 'dart:ui';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../api.dart';
import '../speicher.dart';
import '../sprache.dart';

const backupAufgabe = 'pictscher-backup';

/// Einstieg für den Hintergrund-Dienst (eigenes Isolat, ohne Oberfläche).
@pragma('vm:entry-point')
void hintergrundStart() {
  Workmanager().executeTask((aufgabe, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    try {
      // Der Stand des Backups erscheint in der App: in der gewählten Sprache schreiben
      await spracheLaden();
      final speicher = await Speicher.laden();
      final meldung = await BackupDienst(Api(speicher)).laufen();
      debugPrint('Pictscher-Backup im Hintergrund: $meldung');
    } catch (f, stapel) {
      // Nicht neu versuchen lassen (der nächste Lauf kommt ohnehin in 15 Minuten),
      // aber den Grund in der App zeigen, statt ihn stillschweigend zu verschlucken
      debugPrint('Pictscher-Backup im Hintergrund fehlgeschlagen: $f\n$stapel');
      try {
        final speicher = await Speicher.laden();
        await speicher.backupStandSetzen(tr('Hintergrund-Backup fehlgeschlagen: {fehler}', {'fehler': '$f'}));
      } catch (_) {}
    }
    return true;
  });
}

Future<void> hintergrundEinrichten(bool aktiv) async {
  await Workmanager().initialize(hintergrundStart);
  if (aktiv) {
    await Workmanager().registerPeriodicTask(
      backupAufgabe,
      backupAufgabe,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } else {
    await Workmanager().cancelByUniqueName(backupAufgabe);
  }
}

/// Kurzer Name eines Wochentags (1 = Montag … 7 = Sonntag).
String wochentagKurz(int tag) => switch (tag) {
      1 => tr('Mo'),
      2 => tr('Di'),
      3 => tr('Mi'),
      4 => tr('Do'),
      5 => tr('Fr'),
      6 => tr('Sa'),
      _ => tr('So'),
    };

/// Minuten seit Mitternacht als «22:00».
String uhrzeit(int minuten) => '${(minuten ~/ 60).toString().padLeft(2, '0')}:${(minuten % 60).toString().padLeft(2, '0')}';

/// «Wartet auf die nächste Backup-Zeit (heute 22:00).» für Anzeige und Hintergrund.
String wartetText(BackupEinstellungen e, DateTime jetzt) {
  final n = e.naechsteZeit(jetzt);
  if (n == null) return tr('Wartet auf die nächste Backup-Zeit.');
  final heute = DateTime(jetzt.year, jetzt.month, jetzt.day);
  final tage = DateTime(n.year, n.month, n.day).difference(heute).inDays;
  final wann = switch (tage) {
    0 => tr('heute {zeit}', {'zeit': uhrzeit(n.hour * 60 + n.minute)}),
    1 => tr('morgen {zeit}', {'zeit': uhrzeit(n.hour * 60 + n.minute)}),
    _ => '${wochentagKurz(n.weekday)} ${uhrzeit(n.hour * 60 + n.minute)}',
  };
  return tr('Wartet auf die nächste Backup-Zeit ({wann}).', {'wann': wann});
}

class Fortschritt {
  Fortschritt(this.erledigt, this.gesamt, this.datei);
  final int erledigt, gesamt;
  final String datei;
}

class BackupDienst {
  BackupDienst(this.api);
  final Api api;
  Speicher get speicher => api.speicher;

  /// Netz und Akku prüfen: Was darf gerade gesichert werden?
  static Future<({bool fotos, bool videos, String grund})> erlaubt(BackupEinstellungen e) async {
    final netz = await Connectivity().checkConnectivity();
    final wlan = netz.contains(ConnectivityResult.wifi) || netz.contains(ConnectivityResult.ethernet);
    final mobil = netz.contains(ConnectivityResult.mobile);
    if (!wlan && !mobil && !netz.contains(ConnectivityResult.vpn)) {
      return (fotos: false, videos: false, grund: tr('Kein Netz.'));
    }
    var laedt = false;
    try {
      final zustand = await Battery().batteryState;
      laedt = zustand == BatteryState.charging || zustand == BatteryState.full;
    } catch (_) {}
    bool darf(Regel r) {
      final w = wlan ? r.wlan : r.mobil;
      return w == Wann.immer || (w == Wann.laden && laedt);
    }

    final f = darf(e.fotos), v = darf(e.videos);
    final grund = f || v
        ? ''
        : switch ((wlan, laedt)) {
            (true, true) => tr('Pausiert: Deine Regeln erlauben im WLAN gerade kein Backup.'),
            (true, false) => tr('Pausiert: Deine Regeln erlauben im WLAN ohne Ladekabel gerade kein Backup.'),
            (false, true) => tr('Pausiert: Deine Regeln erlauben über mobile Daten gerade kein Backup.'),
            (false, false) => tr('Pausiert: Deine Regeln erlauben über mobile Daten ohne Ladekabel gerade kein Backup.'),
          };
    return (fotos: f, videos: v, grund: grund);
  }

  /// Sperre, damit Vorder- und Hintergrund nicht gleichzeitig hochladen.
  static Future<bool> _sperren() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final bis = p.getInt('backupSperre') ?? 0;
    final jetzt = DateTime.now().millisecondsSinceEpoch;
    if (bis > jetzt) return false;
    await p.setInt('backupSperre', jetzt + 2 * 60 * 1000);
    return true;
  }

  static Future<void> _verlaengern() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('backupSperre', DateTime.now().millisecondsSinceEpoch + 2 * 60 * 1000);
  }

  static Future<void> _entsperren() async => (await SharedPreferences.getInstance()).remove('backupSperre');

  /// Sammelt alle Fotos und Videos aus den gewählten Alben, die noch nicht gesichert sind.
  Future<List<({AssetEntity asset, AlbumWahl wahl})>> offene(BackupEinstellungen e,
      {bool fotos = true, bool videos = true}) async {
    final gesichert = await Speicher.gesichertLesen();
    final alben = await PhotoManager.getAssetPathList(type: RequestType.common, hasAll: false);
    final gesehen = <String>{};
    final liste = <({AssetEntity asset, AlbumWahl wahl})>[];
    for (final album in alben) {
      final wahl = e.alben[album.id];
      if (wahl == null || !wahl.aktiv) continue;
      final anzahl = await album.assetCountAsync;
      for (var start = 0; start < anzahl; start += 500) {
        final teil = await album.getAssetListRange(start: start, end: (start + 500).clamp(0, anzahl));
        for (final a in teil) {
          if (gesichert.contains(a.id) || !gesehen.add(a.id)) continue;
          if (a.type == AssetType.image && !fotos) continue;
          if (a.type == AssetType.video && !videos) continue;
          if (a.type != AssetType.image && a.type != AssetType.video) continue;
          liste.add((asset: a, wahl: wahl));
        }
      }
    }
    // Neueste zuerst: das Foto von eben ist am wichtigsten
    liste.sort((x, y) => y.asset.createDateTime.compareTo(x.asset.createDateTime));
    return liste;
  }

  static String _zwei(int n) => n.toString().padLeft(2, '0');

  /// Ein Durchlauf. [manuell]: auch wenn das automatische Backup aus ist.
  Future<String> laufen({bool manuell = false, void Function(Fortschritt)? fortschritt}) async {
    await speicher.neuLaden();
    final e = speicher.backup;
    if (!manuell && !e.aktiv) return tr('Backup ist aus.');
    if (api.token == null) return tr('Nicht angemeldet.');
    if (!e.alben.values.any((a) => a.aktiv)) return await _ende(tr('Kein Album gewählt.'));
    if (!manuell && !e.zeitErlaubt(DateTime.now())) return await _ende(wartetText(e, DateTime.now()));
    try {
      final recht = await PhotoManager.getPermissionState(
          requestOption: const PermissionRequestOption(
              androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true)));
      if (!recht.hasAccess) return await _ende(tr('Pictscher darf nicht auf deine Fotos zugreifen.'));
    } on PlatformException {
      // Im Hintergrund (App geschlossen) gibt es kein Fenster, und diese Prüfung stürzt ab.
      // Dann ohne Prüfung weiter: Fehlt das Recht wirklich, findet die Suche unten einfach nichts.
      await PhotoManager.setIgnorePermissionCheck(true);
    }

    final darf = await erlaubt(e);
    if (!darf.fotos && !darf.videos) return await _ende(darf.grund);

    if (!await _sperren()) return tr('Läuft schon.');
    try {
      if (await api.verbindungFinden() == null) return await _ende(tr('Server nicht erreichbar.'));
      final standard = await api.backupZiel();
      await _lueckenFinden();

      final liste = await offene(e, fotos: darf.fotos, videos: darf.videos);
      var neu = 0, doppelt = 0, fehler = 0;
      String? letzterFehler;
      final start = DateTime.now();
      for (var i = 0; i < liste.length; i++) {
        final (:asset, :wahl) = liste[i];
        // Hintergrund: höchstens ~8 Minuten pro Lauf (Android beendet nach 10)
        if (!manuell && DateTime.now().difference(start) > const Duration(minutes: 8)) break;
        if (i % 10 == 9) {
          await _verlaengern();
          // Zeitfenster vorbei: aufhören, der Rest kommt im nächsten Fenster
          if (!manuell && !e.zeitErlaubt(DateTime.now())) {
            return await _ende(wartetText(e, DateTime.now()), offen: liste.length - i);
          }
          final jetzt = await erlaubt(e);
          if ((asset.type == AssetType.image && !jetzt.fotos) || (asset.type == AssetType.video && !jetzt.videos)) {
            return await _ende(jetzt.grund.isEmpty ? tr('Pausiert.') : jetzt.grund, offen: liste.length - i);
          }
        }
        final datei = await asset.originFile;
        final name = await asset.titleAsync;
        fortschritt?.call(Fortschritt(i, liste.length, name));
        if (datei == null) {
          fehler++;
          letzterFehler = tr('{name}: Datei nicht lesbar (liegt sie nur in der Cloud?)', {'name': name});
          continue;
        }
        final d = asset.createDateTime;
        final monat = '${d.year}/${_zwei(d.month)}';
        final unter = wahl.nachMonat ? monat : '';
        final relpfad = wahl.zielId == null ? [standard.relpfad, unter].where((s) => s.isNotEmpty).join('/') : unter;
        try {
          final r = await api.hochladen(wahl.zielId ?? standard.ordnerId, datei, name, relpfad: relpfad);
          if (r.status == 'neu') neu++;
          if (r.status == 'duplikat') doppelt++;
          if (r.status == 'uebersprungen') {
            fehler++;
            letzterFehler = '$name: ${r.grund ?? tr('übersprungen')}';
          } else {
            await Speicher.gesichertMerken(asset.id, r.id);
          }
        } on ApiFehler catch (f) {
          if (f.code == 'offline' || f.abgemeldet) {
            return await _ende(f.abgemeldet ? tr('Abgemeldet: bitte neu anmelden.') : tr('Verbindung verloren.'),
                offen: liste.length - i);
          }
          fehler++;
          letzterFehler = '$name: ${f.meldung}';
        } catch (f) {
          fehler++;
          letzterFehler = '$name: $f';
        }
      }
      fortschritt?.call(Fortschritt(liste.length, liste.length, ''));
      final gesamt = (await Speicher.gesichertLesen()).length;
      final rest = liste.length - neu - doppelt;
      final teile = <String>[
        if (neu > 0) tr('{n} neu gesichert', {'n': neu}),
        if (doppelt > 0) tr('{n} waren schon da', {'n': doppelt}),
        if (fehler > 0) tr('{n} nicht gesichert', {'n': fehler}),
      ];
      final meldung = teile.isEmpty ? tr('Alles gesichert.') : '${teile.join(', ')}.';
      await speicher.backupStandSetzen(
          fehler > 0 && letzterFehler != null
              ? tr('{meldung} Zuletzt: {fehler}', {'meldung': meldung, 'fehler': letzterFehler})
              : meldung,
          gesichert: gesamt,
          offen: rest);
      return meldung;
    } finally {
      await _entsperren();
    }
  }

  /// Einmalig nach dem Update: Frühere Versionen haben Fotos, die schon in einem anderen
  /// Bereich des NAS lagen, nicht ins Backup gelegt, aber als gesichert gemerkt. Diese neu sichern.
  /// Die Versionen 0.2.x haben sich zudem nur das Handy-Foto gemerkt, ohne das Foto auf dem NAS.
  /// Solche Einträge lassen sich nicht prüfen: Sie werden vergessen und nochmals hochgeladen.
  /// Was schon im Backup liegt, erkennt der Server als Duplikat und speichert es nicht doppelt.
  Future<void> _lueckenFinden() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('backupLueckenGeprueft2') ?? false) return;
    try {
      final zuordnung = await Speicher.zuordnungLesen();
      final ohneNas = (await Speicher.gesichertLesen()).difference(zuordnung.keys.toSet());
      final nachNas = <String, List<String>>{};
      zuordnung.forEach((asset, nas) => nachNas.putIfAbsent(nas, () => []).add(asset));
      final nas = nachNas.keys.toList();
      final vergessen = <String>[...ohneNas];
      for (var i = 0; i < nas.length; i += 2000) {
        final fehlen = await api.backupPruefen(nas.sublist(i, (i + 2000).clamp(0, nas.length)));
        for (final f in fehlen) {
          vergessen.addAll(nachNas[f] ?? const []);
        }
      }
      if (vergessen.isNotEmpty) await Speicher.gesichertVergessen(vergessen);
      await p.setBool('backupLueckenGeprueft2', true);
    } catch (_) {
      // Älterer Server ohne diese Prüfung oder Netzfehler: beim nächsten Lauf nochmals versuchen
    }
  }

  Future<String> _ende(String meldung, {int? offen}) async {
    await speicher.backupStandSetzen(meldung, offen: offen);
    return meldung;
  }
}
