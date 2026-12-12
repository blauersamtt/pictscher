// Aufnahmedaten (Datum, Ort, Kamera) vom Original ins bearbeitete Bild übernehmen,
// damit es in der Zeitleiste am selben Platz bleibt.
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Hängt die EXIF-Daten von [original] an das bearbeitete JPEG [neu].
/// Die Ausrichtung ist im Editor schon eingerechnet und wird deshalb auf «normal» gesetzt;
/// Vorschaubild und alte Pixelmasse fallen weg. Ohne EXIF im Original kommt [neu] unverändert zurück.
Uint8List exifUebernehmen(Uint8List original, Uint8List neu) {
  try {
    final exif = img.decodeJpgExif(original);
    if (exif == null || exif.isEmpty) return neu;
    exif.imageIfd.orientation = 1;
    exif.directories.remove('ifd1');
    exif.thumbnailData = null;
    exif.exifIfd.data.remove(0xA002); // Breite in Pixeln
    exif.exifIfd.data.remove(0xA003); // Höhe in Pixeln
    return img.injectJpgExif(neu, exif) ?? neu;
  } catch (_) {
    return neu;
  }
}
