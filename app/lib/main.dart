// Pictscher für Android: Fotos auf dem eigenen NAS ansehen, verwalten und das Handy sichern.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import 'api.dart';
import 'backup/dienst.dart';
import 'galerie/eintrag.dart';
import 'galerie/handy.dart';
import 'seiten/betrachter.dart';
import 'seiten/anmelden.dart';
import 'seiten/start.dart';
import 'speicher.dart';
import 'thema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final speicher = await Speicher.laden();
  final api = Api(speicher);
  // Hintergrund-Backup nach jedem Start neu anmelden (überlebt so auch App-Updates)
  try {
    await hintergrundEinrichten(speicher.backup.aktiv && api.angemeldet);
  } catch (_) {}
  runApp(PictscherApp(api: api));
}

class PictscherApp extends StatefulWidget {
  const PictscherApp({super.key, required this.api});
  final Api api;

  @override
  State<PictscherApp> createState() => _PictscherAppState();
}

class _PictscherAppState extends State<PictscherApp> {
  late bool _angemeldet = widget.api.angemeldet;
  final _navigator = GlobalKey<NavigatorState>();

  void _anmeldungGeaendert() => setState(() => _angemeldet = widget.api.angemeldet);

  @override
  void initState() {
    super.initState();
    // Pictscher als Galerie: eine andere App öffnet ein Foto oder Video mit Pictscher
    system.setMethodCallHandler((call) async {
      if (call.method == 'ansehen') await _ansehen(call.arguments);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _ansehen(await system.invokeMethod<Object?>('geoeffnet'));
      } on MissingPluginException {
        // Tests und andere Plattformen
      }
    });
  }

  Future<void> _ansehen(Object? daten) async {
    if (daten is! Map) return;
    final id = daten['id'] as String?;
    final pfad = daten['pfad'] as String?;
    Eintrag? e;
    if (id != null) {
      try {
        final a = await AssetEntity.fromId(id);
        if (a != null) e = Eintrag(lokal: a);
      } catch (_) {/* kein Zugriff auf die Mediathek: dann die Kopie zeigen */}
    }
    if (e == null && pfad != null) e = Eintrag(datei: File(pfad));
    if (e == null) return;
    await _navigator.currentState?.push(MaterialPageRoute(builder: (_) => Betrachter(eintraege: [e!], start: 0)));
  }

  @override
  Widget build(BuildContext context) {
    return ApiBereich(
      api: widget.api,
      anmeldungGeaendert: _anmeldungGeaendert,
      child: MaterialApp(
        title: 'Pictscher',
        navigatorKey: _navigator,
        debugShowCheckedModeBanner: false,
        theme: thema(Brightness.light),
        darkTheme: thema(Brightness.dark),
        home: _angemeldet ? const StartSeite() : AnmeldeSeite(angemeldet: _anmeldungGeaendert),
      ),
    );
  }
}

/// Macht die Api überall in der Oberfläche greifbar: ApiBereich.von(context).api
class ApiBereich extends InheritedWidget {
  const ApiBereich({super.key, required this.api, required this.anmeldungGeaendert, required super.child});
  final Api api;
  final VoidCallback anmeldungGeaendert;

  static ApiBereich von(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ApiBereich>()!;

  @override
  bool updateShouldNotify(ApiBereich oldWidget) => api != oldWidget.api;
}
