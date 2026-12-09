// Prüft, dass Handy- und NAS-Fotos richtig sortiert und Doppelte nur einmal gezeigt werden.
import 'package:flutter_test/flutter_test.dart';
import 'package:pictscher/galerie/zusammenfuehren.dart';

class F {
  F(this.id, this.name, this.zeit);
  final String id, name;
  final DateTime? zeit;
  @override
  String toString() => id;
}

/// Liefert eine Liste seitenweise, so wie Handy oder Server es tun.
Future<List<F>> Function() seiten(List<F> alle, int groesse) {
  var start = 0;
  return () async {
    final teil = alle.skip(start).take(groesse).toList();
    start += teil.length;
    return teil;
  };
}

DateTime t(int tag, [int stunde = 12]) => DateTime(2026, 1, tag, stunde);

Zusammenfuehrer<F, F> machen(List<F> lokal, List<F> nas, {int groesse = 2, Map<String, String> zuordnung = const {}}) =>
    Zusammenfuehrer<F, F>(
      lokalLaden: seiten(lokal, groesse),
      nasLaden: seiten(nas, groesse),
      lokalZeit: (f) => f.zeit!,
      nasZeit: (f) => f.zeit,
      lokalName: (f) => f.name,
      nasName: (f) => f.name,
      nasId: (f) => f.id,
      lokalId: (f) => f.id,
      zuordnung: zuordnung,
    );

Future<List<String>> alles(Zusammenfuehrer<F, F> z) async {
  while (!z.fertig) {
    await z.weiter();
  }
  return z.liste.map((p) => '${p.lokal?.id ?? '-'}/${p.nas?.id ?? '-'}').toList();
}

void main() {
  test('mischt nach Datum und zeigt Fotos an beiden Orten nur einmal', () async {
    final lokal = [F('h1', 'IMG_9.jpg', t(20)), F('h2', 'IMG_5.HEIC', t(12)), F('h3', 'IMG_1.jpg', t(2))];
    // Auf dem NAS eine Stunde verschoben (andere Zeitzone) und als JPG
    final nas = [F('n9', 'Ferien.jpg', t(25)), F('n5', 'img_5.jpg', t(12, 13)), F('n4', 'x.jpg', t(8)), F('n1', 'IMG_1.jpg', t(2, 11))];
    expect(await alles(machen(lokal, nas)), ['-/n9', 'h1/-', 'h2/n5', '-/n4', 'h3/n1']);
  });

  test('gleiche Namen an weit auseinander liegenden Tagen sind verschiedene Fotos', () async {
    final lokal = [F('h1', 'IMG_1.jpg', t(20))];
    final nas = [F('n1', 'IMG_1.jpg', t(3))];
    expect(await alles(machen(lokal, nas)), ['h1/-', '-/n1']);
  });

  test('vom Backup bekannte Zuordnung gilt auch bei anderem Namen', () async {
    final lokal = [F('h1', 'IMG_1.jpg', t(20))];
    final nas = [F('n7', 'IMG_1 (2).jpg', t(20))];
    expect(await alles(machen(lokal, nas, zuordnung: {'h1': 'n7'})), ['h1/n7']);
  });

  test('NAS offline: das Handy wird trotzdem ganz gezeigt', () async {
    final lokal = [F('h1', 'a.jpg', t(20)), F('h2', 'b.jpg', t(10)), F('h3', 'c.jpg', t(1))];
    final z = Zusammenfuehrer<F, F>(
      lokalLaden: seiten(lokal, 1),
      nasLaden: () async => throw Exception('offline'),
      lokalZeit: (f) => f.zeit!,
      nasZeit: (f) => f.zeit,
      lokalName: (f) => f.name,
      nasName: (f) => f.name,
      nasId: (f) => f.id,
    );
    expect(await alles(z), ['h1/-', 'h2/-', 'h3/-']);
    expect(z.nasFehler, isNotNull);
  });

  test('NAS-Fotos ohne Datum kommen ans Ende, auch wenn der Server sie zuerst schickt', () async {
    final nas = [F('n0', 'scan.jpg', null), F('n1', 'a.jpg', t(5))];
    expect(await alles(machen([F('h1', 'b.jpg', t(9))], nas, groesse: 1)), ['h1/-', '-/n1', '-/n0']);
  });

  test('gibt nichts zu früh heraus: ein späteres Gegenstück wird noch gefunden', () async {
    // Handy-Seite endet am 10., das Gegenstück liegt auf der zweiten NAS-Seite
    final lokal = [F('h1', 'a.jpg', t(10, 1))];
    final nas = [F('n1', 'x.jpg', t(11)), F('n2', 'y.jpg', t(10, 20)), F('n3', 'a.jpg', t(9, 23))];
    expect(await alles(machen(lokal, nas, groesse: 1)), ['-/n1', '-/n2', 'h1/n3']);
  });
}
