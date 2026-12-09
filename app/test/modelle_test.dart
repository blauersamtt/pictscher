import 'package:flutter_test/flutter_test.dart';
import 'package:pictscher/api.dart';
import 'package:pictscher/modelle.dart';
import 'package:pictscher/speicher.dart';

void main() {
  group('Adresse normalisieren', () {
    test('ergänzt http:// und den Standard-Port', () {
      expect(Api.normalisieren('192.168.1.165'), 'http://192.168.1.165:3210');
      expect(Api.normalisieren(' 192.168.1.165:3210/ '), 'http://192.168.1.165:3210');
    });
    test('lässt eigene Ports und https in Ruhe', () {
      expect(Api.normalisieren('http://nas:8080'), 'http://nas:8080');
      expect(Api.normalisieren('https://fotos.example.ch'), 'https://fotos.example.ch');
      expect(Api.normalisieren('http://nas.tail1234.ts.net:3210/'), 'http://nas.tail1234.ts.net:3210');
    });
  });

  test('Ordner-Antwort des Servers lesen', () {
    final o = OrdnerInhalt.aus({
      'ordner': {'id': 'a', 'name': 'Meine Fotos', 'stufe': 3, 'istWurzel': true, 'nurLesen': false},
      'brotkrumen': [
        {'id': 'a', 'name': 'Meine Fotos'},
      ],
      'unterordner': [
        {'id': 'b', 'name': 'Ferien', 'anzahl': 12, 'vorschau': ['m1', 'm2']},
      ],
      'medien': [
        {
          'id': 'm1',
          'dateiname': 'IMG_1.jpg',
          'art': 'foto',
          'breite': 4000,
          'hoehe': 3000,
          'aufgenommen_am': '2026-12-08T10:00:00.000Z',
          'dauer_ms': null,
          'favorit': true,
          'vorschau_status': 'offen',
        },
      ],
    });
    expect(o.darfBearbeiten, isTrue);
    expect(o.unterordner.single.vorschau, ['m1', 'm2']);
    expect(o.medien.single.favorit, isTrue);
    expect(o.medien.single.seitenverhaeltnis, closeTo(4 / 3, 0.001));
    expect(o.vorschauenOffen, isTrue);
  });

  test('Nur-lesen-Ordner erlauben nichts', () {
    final o = OrdnerInhalt.aus({
      'ordner': {'id': 'x', 'name': 'Archiv', 'stufe': 3, 'istWurzel': true, 'nurLesen': true},
      'brotkrumen': [],
      'unterordner': [],
      'medien': [],
    });
    expect(o.darfHochladen, isFalse);
    expect(o.darfBearbeiten, isFalse);
  });

  test('Backup-Einstellungen: Standard und Rundreise als JSON', () {
    final e = BackupEinstellungen();
    expect(e.fotos.wlan, Wann.immer);
    expect(e.fotos.mobil, Wann.laden);
    e.alben['kamera'] = AlbumWahl(aktiv: true, zielId: 'z', zielName: 'Familie', nachMonat: false);
    e.videos.mobil = Wann.nie;
    final zurueck = BackupEinstellungen.aus(e.zuJson());
    expect(zurueck.videos.mobil, Wann.nie);
    expect(zurueck.alben['kamera']!.zielName, 'Familie');
    expect(zurueck.alben['kamera']!.nachMonat, isFalse);
  });
}
