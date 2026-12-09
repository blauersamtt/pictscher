// Sprache der App: Deutsch (Quelle), Französisch und Englisch.
// Die deutschen Texte sind zugleich die Schlüssel: Text(tr('Neuer Ordner')), tr('{n} Dateien', {'n': 3}).
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sprache/en.dart';
import 'sprache/fr.dart';

enum Sprache { de, fr, en }

/// Name jeder Sprache in ihr selbst (für die Auswahl).
const sprachNamen = {Sprache.de: 'Deutsch', Sprache.fr: 'Français', Sprache.en: 'English'};

const _schluessel = 'sprache';

/// Die Wahl unter «Mehr»: null heisst automatisch (Sprache des Geräts).
Sprache? _wahl;

/// Die Sprache, in der die App gerade spricht. Die Oberfläche hört darauf und zeichnet sich neu.
final aktuelleSprache = ValueNotifier<Sprache>(Sprache.de);

/// Gespeicherte Einstellung: "auto", "de", "fr" oder "en".
String get spracheEinstellung => _wahl?.name ?? 'auto';

/// Gerätesprache, wenn es Französisch oder Englisch ist, sonst Deutsch.
Sprache geraeteSprache() => switch (PlatformDispatcher.instance.locale.languageCode) {
      'fr' => Sprache.fr,
      'en' => Sprache.en,
      _ => Sprache.de,
    };

Sprache? _ausText(String? s) => Sprache.values.where((x) => x.name == s).firstOrNull;

/// Gespeicherte Sprache laden (vor runApp und im Hintergrund-Dienst).
Future<void> spracheLaden() async {
  try {
    final p = await SharedPreferences.getInstance();
    _wahl = _ausText(p.getString(_schluessel));
  } catch (_) {/* dann automatisch */}
  aktuelleSprache.value = _wahl ?? geraeteSprache();
}

/// Neue Wahl übernehmen und speichern. [einstellung]: "auto", "de", "fr" oder "en".
Future<void> spracheEinstellen(String einstellung) async {
  _wahl = _ausText(einstellung);
  aktuelleSprache.value = _wahl ?? geraeteSprache();
  final p = await SharedPreferences.getInstance();
  await p.setString(_schluessel, spracheEinstellung);
}

/// Die Gerätesprache hat gewechselt: bei «automatisch» mitgehen.
void geraeteSpracheGeaendert() {
  if (_wahl == null) aktuelleSprache.value = geraeteSprache();
}

Locale get spracheLocale => Locale(aktuelleSprache.value.name);

final _platzhalter = RegExp(r'\{(\w+)\}');

/// Übersetzt einen deutschen Text in die aktuelle Sprache und setzt {name}-Platzhalter aus [werte] ein.
/// Fehlt eine Übersetzung, bleibt der deutsche Text.
String tr(String deutsch, [Map<String, Object?> werte = const {}]) {
  final woerter = switch (aktuelleSprache.value) {
    Sprache.de => null,
    Sprache.fr => fr,
    Sprache.en => en,
  };
  final text = woerter?[deutsch] ?? deutsch;
  if (werte.isEmpty) return text;
  return text.replaceAllMapped(_platzhalter, (m) => werte.containsKey(m[1]) ? '${werte[m[1]]}' : m[0]!);
}
