// Ein Foto oder Video in der Galerie: auf dem Handy, auf dem NAS oder an beiden Orten.
import 'dart:io';

import 'package:photo_manager/photo_manager.dart';

import '../modelle.dart';

/// Wo liegt das Foto? Zeigt die Galerie als kleines Zeichen auf jeder Kachel.
enum Ort { handy, beide, nas, datei }

class Eintrag {
  Eintrag({this.lokal, this.nas, this.datei, this.gesichert = false});
  Eintrag.vonNas(Medium m) : this(nas: m);

  /// Das Foto auf dem Handy (aus der Mediathek von Android).
  AssetEntity? lokal;

  /// Dasselbe Foto auf dem NAS.
  Medium? nas;

  /// Von einer anderen App zum Ansehen geöffnet (Pictscher als Standard-Galerie).
  File? datei;

  /// Laut Backup auf dem NAS, auch wenn das NAS gerade nicht erreichbar ist.
  bool gesichert;

  bool get istVideo => lokal != null ? lokal!.type == AssetType.video : nas?.istVideo ?? _dateiIstVideo;
  bool get _dateiIstVideo => RegExp(r'\.(mp4|mov|m4v|3gp|webm|mkv)$', caseSensitive: false).hasMatch(datei?.path ?? '');
  DateTime? get zeit => lokal?.createDateTime ?? nas?.aufgenommen;
  String get name => nas?.dateiname ?? lokal?.title ?? datei?.uri.pathSegments.last ?? '';
  int? get dauerMs => lokal != null && lokal!.type == AssetType.video ? lokal!.videoDuration.inMilliseconds : nas?.dauerMs;
  bool get favorit => lokal?.isFavorite == true || nas?.favorit == true;

  Ort get ort {
    if (datei != null) return Ort.datei;
    if (lokal == null) return Ort.nas;
    return nas != null || gesichert ? Ort.beide : Ort.handy;
  }

  /// Eindeutig in der Liste (für Animationen und «schon gesehen»).
  String get schluessel => lokal != null ? 'h${lokal!.id}' : nas != null ? 'n${nas!.id}' : 'd${datei!.path}';
}
