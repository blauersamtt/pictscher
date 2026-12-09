// Prüft die Übersetzungen: Jeder Text, den der Code mit tr('…') übersetzt, steht im französischen
// und im englischen Wörterbuch, mit denselben Platzhaltern.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pictscher/sprache.dart';
import 'package:pictscher/sprache/en.dart';
import 'package:pictscher/sprache/fr.dart';
import 'package:pictscher/ui.dart';

final _aufruf = RegExp(r'(?<![\w.$])tr\(');
final _literal = RegExp(r"""(?<![\w.$])tr\(\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")""");
final _platzhalter = RegExp(r'\{(\w+)\}');

String _entschluesseln(String s) => s.replaceAllMapped(RegExp(r'\\(.)'), (m) => switch (m[1]) {
      'n' => '\n',
      't' => '\t',
      _ => m[1]!,
    });

Set<String> _platzhalterIn(String s) => {for (final m in _platzhalter.allMatches(s)) m[1]!};

/// Alle tr-Texte im Code (mit der Datei, in der sie stehen) und was beim Lesen auffiel.
({Map<String, String> schluessel, List<String> probleme}) _schluesselImCode() {
  final schluessel = <String, String>{};
  final probleme = <String>[];
  final dateien = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => !f.path.replaceAll(r'\', '/').endsWith('lib/sprache.dart'))
      .where((f) => !f.path.replaceAll(r'\', '/').contains('lib/sprache/'));
  for (final f in dateien) {
    final text = f.readAsStringSync();
    final literale = _literal.allMatches(text).toList();
    if (_aufruf.allMatches(text).length != literale.length) {
      probleme.add('${f.path}: tr() nur mit einem festen Text in Anführungszeichen aufrufen, sonst lässt er sich nicht prüfen');
    }
    for (final m in literale) {
      final k = _entschluesseln(m[1] ?? m[2]!);
      if (k.contains(r'$')) probleme.add('${f.path}: "$k" enthält \$ – Werte als {name} übergeben');
      schluessel[k] = f.path;
    }
  }
  return (schluessel: schluessel, probleme: probleme);
}

void main() {
  final (schluessel: imCode, :probleme) = _schluesselImCode();

  test('tr() steht überall mit einem festen Text und ohne \$', () {
    expect(probleme, isEmpty, reason: probleme.join('\n'));
    expect(imCode.length, greaterThan(100));
  });

  for (final (name, woerter) in [('fr', fr), ('en', en)]) {
    test('$name: jeder Text aus dem Code ist übersetzt', () {
      final fehlt = [for (final k in imCode.keys) if (!woerter.containsKey(k)) '$k  (${imCode[k]})'];
      expect(fehlt, isEmpty, reason: 'Fehlt in lib/sprache/$name.dart:\n${fehlt.join('\n')}');
    });

    test('$name: keine Übersetzungen für Texte, die es im Code nicht mehr gibt', () {
      final uebrig = [for (final k in woerter.keys) if (!imCode.containsKey(k)) k];
      expect(uebrig, isEmpty, reason: 'Nicht mehr gebraucht in lib/sprache/$name.dart:\n${uebrig.join('\n')}');
    });

    test('$name: Platzhalter stimmen überein', () {
      final falsch = [
        for (final e in woerter.entries)
          if (!setEquals(_platzhalterIn(e.key), _platzhalterIn(e.value))) '${e.key}  →  ${e.value}',
      ];
      expect(falsch, isEmpty, reason: falsch.join('\n'));
    });

    test('$name: nichts leer', () {
      expect([for (final e in woerter.entries) if (e.value.trim().isEmpty) e.key], isEmpty);
    });
  }

  group('tr', () {
    tearDown(() => aktuelleSprache.value = Sprache.de);

    test('Deutsch bleibt, wie es ist, und setzt Werte ein', () {
      aktuelleSprache.value = Sprache.de;
      expect(tr('{n} Fotos und Videos', {'n': 12}), '12 Fotos und Videos');
    });

    test('übersetzt und setzt Werte ein', () {
      aktuelleSprache.value = Sprache.fr;
      expect(tr('{n} Fotos und Videos', {'n': 12}), '12 photos et vidéos');
      aktuelleSprache.value = Sprache.en;
      expect(tr('Neuer Ordner'), 'New folder');
      expect(tr('Hierhin: {name}', {'name': 'Ferien'}), 'Here: Ferien');
    });

    test('ohne Übersetzung bleibt der deutsche Text', () {
      aktuelleSprache.value = Sprache.en;
      expect(tr('Gibt es nicht'), 'Gibt es nicht');
    });

    test('unbekannte Platzhalter bleiben stehen', () {
      expect(tr('{a} und {b}', {'a': 1}), '1 und {b}');
    });
  });

  group('Datum', () {
    tearDown(() => aktuelleSprache.value = Sprache.de);
    final d = DateTime(2026, 12, 9);

    test('Deutsch', () {
      aktuelleSprache.value = Sprache.de;
      expect(datumText(d), '9. Dezember 2026');
      expect(monatJahrText(d), 'Dezember 2026');
    });

    test('Französisch', () {
      aktuelleSprache.value = Sprache.fr;
      expect(datumText(d), '9 décembre 2026');
      expect(datumText(DateTime(2026, 3, 1)), '1er mars 2026');
      expect(monatJahrText(d), 'Décembre 2026');
    });

    test('Englisch', () {
      aktuelleSprache.value = Sprache.en;
      expect(datumText(d), 'December 9, 2026');
      expect(monatJahrText(d), 'December 2026');
    });
  });
}
