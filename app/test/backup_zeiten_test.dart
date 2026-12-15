// Backup-Zeiten: Liegt ein Zeitpunkt im Fenster? Wann beginnt das nächste? Bleibt es beim Speichern erhalten?
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pictscher/speicher.dart';

// 2026-12-14 ist ein Montag
DateTime _mo(int stunde, [int minute = 0]) => DateTime(2026, 12, 14, stunde, minute);

void main() {
  test('Fenster am Tag: Beginn zählt, Ende nicht', () {
    final z = Zeitfenster(von: 12 * 60, bis: 13 * 60);
    expect(z.enthaelt(_mo(11, 59)), isFalse);
    expect(z.enthaelt(_mo(12)), isTrue);
    expect(z.enthaelt(_mo(12, 59)), isTrue);
    expect(z.enthaelt(_mo(13)), isFalse);
  });

  test('Fenster über Mitternacht: der Morgen gehört zum Vortag', () {
    // Nur sonntags ab 22:00, also bis Montag 06:00
    final z = Zeitfenster(von: 22 * 60, bis: 6 * 60, tage: {7});
    expect(z.enthaelt(_mo(5, 59)), isTrue, reason: 'Montagmorgen gehört zum Sonntagabend');
    expect(z.enthaelt(_mo(6)), isFalse);
    expect(z.enthaelt(_mo(23)), isFalse, reason: 'Montagabend ist nicht gewählt');
    expect(z.enthaelt(DateTime(2026, 12, 13, 22, 30)), isTrue, reason: 'Sonntagabend');
  });

  test('Gleiche Zeit von und bis heisst den ganzen Tag', () {
    final z = Zeitfenster(von: 8 * 60, bis: 8 * 60, tage: {1});
    expect(z.enthaelt(_mo(8)), isTrue);
    expect(z.enthaelt(_mo(20)), isTrue);
    expect(z.enthaelt(DateTime(2026, 12, 15, 7, 59)), isTrue, reason: 'bis Dienstag 08:00');
    expect(z.enthaelt(DateTime(2026, 12, 15, 8)), isFalse);
  });

  test('Nur Werktage', () {
    final z = Zeitfenster(von: 9 * 60, bis: 17 * 60, tage: {1, 2, 3, 4, 5});
    expect(z.enthaelt(_mo(10)), isTrue);
    expect(z.enthaelt(DateTime(2026, 12, 19, 10)), isFalse, reason: 'Samstag');
  });

  test('Ausgeschaltet oder ohne Zeiten: immer erlaubt', () {
    final e = BackupEinstellungen(zeiten: [Zeitfenster(von: 1 * 60, bis: 2 * 60)]);
    expect(e.zeitErlaubt(_mo(15)), isTrue, reason: 'nurZuZeiten ist aus');
    e.nurZuZeiten = true;
    expect(e.zeitErlaubt(_mo(15)), isFalse);
    expect(e.zeitErlaubt(_mo(1, 30)), isTrue);
    e.zeiten.clear();
    expect(e.zeitErlaubt(_mo(15)), isTrue, reason: 'keine Zeit eingetragen');
    e.zeiten.add(Zeitfenster(tage: {}));
    expect(e.zeitErlaubt(_mo(15)), isTrue, reason: 'Fenster ohne Tag zählt nicht');
  });

  test('Mehrere Fenster: irgendeines genügt, das nächste beginnt am frühesten', () {
    final e = BackupEinstellungen(nurZuZeiten: true, zeiten: [
      Zeitfenster(von: 22 * 60, bis: 6 * 60),
      Zeitfenster(von: 12 * 60, bis: 13 * 60, tage: {1, 2, 3, 4, 5}),
    ]);
    expect(e.zeitErlaubt(_mo(12, 30)), isTrue);
    expect(e.zeitErlaubt(_mo(3)), isTrue);
    expect(e.zeitErlaubt(_mo(9)), isFalse);
    expect(e.naechsteZeit(_mo(9)), _mo(12));
    expect(e.naechsteZeit(_mo(14)), _mo(22));
    // Samstag 14:00: Mittag nur werktags, also abends 22:00
    expect(e.naechsteZeit(DateTime(2026, 12, 19, 14)), DateTime(2026, 12, 19, 22));
  });

  test('Speichern und Laden behält die Zeiten; alte Einstellungen bleiben gültig', () {
    final e = BackupEinstellungen(aktiv: true, nurZuZeiten: true, zeiten: [Zeitfenster(von: 90, bis: 300, tage: {2, 4})]);
    final zurueck = BackupEinstellungen.aus(jsonDecode(jsonEncode(e.zuJson())) as Map<String, dynamic>);
    expect(zurueck.nurZuZeiten, isTrue);
    expect(zurueck.zeiten.single.von, 90);
    expect(zurueck.zeiten.single.bis, 300);
    expect(zurueck.zeiten.single.tage, {2, 4});

    // Gespeichert von einer älteren App-Version: ohne Zeiten
    final alt = BackupEinstellungen.aus({'aktiv': true, 'fotos': {'wlan': 'immer', 'mobil': 'laden'}});
    expect(alt.nurZuZeiten, isFalse);
    expect(alt.zeiten, isEmpty);
    expect(alt.zeitErlaubt(_mo(3)), isTrue);
  });
}
