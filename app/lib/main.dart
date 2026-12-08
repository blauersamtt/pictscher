// Pictscher für Android: Fotos auf dem eigenen NAS ansehen, verwalten und das Handy sichern.
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'backup/dienst.dart';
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

  void _anmeldungGeaendert() => setState(() => _angemeldet = widget.api.angemeldet);

  @override
  Widget build(BuildContext context) {
    return ApiBereich(
      api: widget.api,
      anmeldungGeaendert: _anmeldungGeaendert,
      child: MaterialApp(
        title: 'Pictscher',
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
