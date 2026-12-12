import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pictscher/editor/exif.dart';

void main() {
  Uint8List jpeg({img.ExifData? exif}) {
    final b = img.Image(width: 8, height: 4);
    if (exif != null) b.exif = exif;
    return img.encodeJpg(b);
  }

  test('übernimmt Aufnahmedatum, setzt die Ausrichtung auf normal', () {
    final exif = img.ExifData();
    exif.imageIfd.orientation = 6;
    exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii('2026:05:01 10:20:30');
    final original = jpeg(exif: exif);

    final neu = exifUebernehmen(original, jpeg());
    final gelesen = img.decodeJpgExif(neu)!;
    expect(gelesen.imageIfd.orientation, 1);
    expect(gelesen.exifIfd['DateTimeOriginal']?.toString(), contains('2026:05:01 10:20:30'));
    expect(img.decodeJpg(neu)!.width, 8);
  });

  test('ohne EXIF im Original bleibt das neue Bild gleich', () {
    final neu = jpeg();
    expect(exifUebernehmen(jpeg(), neu), same(neu));
  });

  test('kaputtes Original stört nicht', () {
    final neu = jpeg();
    expect(exifUebernehmen(Uint8List.fromList([1, 2, 3]), neu), same(neu));
  });
}
