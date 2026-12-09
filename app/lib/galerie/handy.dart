// Zugriff auf die Fotos auf dem Handy: lesen, löschen, teilen, bearbeiten, einzeln sichern.
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';

import '../api.dart';
import '../speicher.dart';

const _rechtOption = PermissionRequestOption(
    androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true));

/// Neueste zuerst, nach Aufnahmedatum.
final _sortierung = FilterOptionGroup(orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)]);

/// Darf Pictscher die Fotos auf dem Handy lesen? Mit [fragen] erscheint die Android-Frage.
Future<bool> handyRecht({bool fragen = false}) async {
  try {
    final s = fragen
        ? await PhotoManager.requestPermissionExtend(requestOption: _rechtOption)
        : await PhotoManager.getPermissionState(requestOption: _rechtOption);
    return s.hasAccess;
  } catch (_) {
    return false; // z. B. auf einem Fernseher ohne Mediathek
  }
}

/// Alle Alben auf dem Handy (Kamera, WhatsApp, Screenshots …), grösste zuerst.
Future<List<({AssetPathEntity album, int anzahl})>> handyAlben() async {
  final alben = await PhotoManager.getAssetPathList(type: RequestType.common, hasAll: false, filterOption: _sortierung);
  final mit = <({AssetPathEntity album, int anzahl})>[];
  for (final a in alben) {
    final n = await a.assetCountAsync;
    if (n > 0) mit.add((album: a, anzahl: n));
  }
  mit.sort((x, y) => y.anzahl.compareTo(x.anzahl));
  return mit;
}

/// Liefert Seite um Seite aus einem Album (ohne Album: alle Fotos und Videos), neueste zuerst.
/// Eine leere Liste heisst: fertig.
Future<List<AssetEntity>> Function() handySeiten({AssetPathEntity? album, int groesse = 300}) {
  AssetPathEntity? pfad = album;
  var seite = 0;
  var fertig = false;
  return () async {
    if (pfad == null && !fertig) {
      final alle = await PhotoManager.getAssetPathList(type: RequestType.common, onlyAll: true, filterOption: _sortierung);
      if (alle.isEmpty) fertig = true;
      if (alle.isNotEmpty) pfad = alle.first;
    }
    // Seiten ohne Foto oder Video (selten) überspringen
    while (!fertig) {
      final teil = await pfad!.getAssetListPaged(page: seite++, size: groesse);
      if (teil.length < groesse) fertig = true;
      final nur = teil.where((a) => a.type == AssetType.image || a.type == AssetType.video).toList();
      if (nur.isNotEmpty) return nur;
    }
    return const [];
  };
}

/// Löscht vom Handy. Ab Android 11 in den Papierkorb (30 Tage zurückholbar); Android fragt selbst nach.
/// Gibt die IDs zurück, die wirklich weg sind.
Future<Set<String>> handyLoeschen(List<AssetEntity> fotos) async {
  if (fotos.isEmpty) return {};
  try {
    final weg = await PhotoManager.editor.android.moveToTrash(fotos);
    return weg.toSet();
  } catch (_) {
    final weg = await PhotoManager.editor.deleteWithIds(fotos.map((f) => f.id).toList());
    return weg.toSet();
  }
}

/// SHA-1 der Originaldatei, wie ihn auch der Server berechnet.
Future<({String abdruck, int bytes})?> handyAbdruck(AssetEntity foto) async {
  final datei = await foto.originFile;
  if (datei == null) return null;
  final digest = await sha1.bind(datei.openRead()).first;
  return (abdruck: digest.toString(), bytes: await datei.length());
}

Future<void> teilen(List<File> dateien) async {
  if (dateien.isEmpty) return;
  await SharePlus.instance.share(ShareParams(files: dateien.map((d) => XFile(d.path)).toList()));
}

/// Verbindung zu Android für das, was Flutter nicht selbst kann.
const system = MethodChannel('pictscher/system');

/// Öffnet «Bearbeiten mit …» (z. B. Google Fotos, Snapseed).
Future<bool> bearbeitenMit(AssetEntity foto) async {
  try {
    return await system.invokeMethod<bool>('bearbeiten', {'id': foto.id, 'video': foto.type == AssetType.video}) ?? false;
  } on PlatformException {
    return false;
  }
}

/// Sichert ein einzelnes Handy-Foto sofort, wie das Backup: `Meine Fotos/Handy/Jahr/Monat`.
/// Gibt die ID auf dem NAS zurück.
Future<String?> einzelnSichern(Api api, AssetEntity foto) async {
  if (api.basis == null && await api.verbindungFinden() == null) {
    throw ApiFehler('Der Server ist gerade nicht erreichbar.', code: 'offline');
  }
  final eigen = (await api.bereiche()).where((b) => b.art == 'eigen').firstOrNull;
  if (eigen == null) throw ApiFehler('Kein eigener Bereich auf dem Server gefunden.');
  final datei = await foto.originFile;
  if (datei == null) throw ApiFehler('Die Datei ist nicht lesbar (liegt sie nur in einer Cloud?).');
  final d = foto.createDateTime;
  final r = await api.hochladen(eigen.ordnerId, datei, await foto.titleAsync,
      relpfad: 'Handy/${d.year}/${d.month.toString().padLeft(2, '0')}');
  if (r.status == 'uebersprungen') throw ApiFehler(r.grund ?? 'Nicht gesichert.');
  await Speicher.gesichertMerken(foto.id, r.id);
  return r.id;
}
