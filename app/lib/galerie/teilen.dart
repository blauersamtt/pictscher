// Teilen mit Wahl: vor dem Versenden fragen, ob die Fotos im Original oder automatisch verbessert
// rausgehen. Videos und Formate, die sich nicht verbessern lassen (z. B. HEIC), gehen immer im Original.
// Am Handy und auf dem NAS ändert sich dabei nichts: die verbesserte Fassung entsteht nur als Kopie.
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../api.dart';
import '../editor/auto.dart';
import '../sprache.dart';
import 'eintrag.dart';

/// Fragt «Original oder optimiert?». Gibt true für optimiert zurück, false für Original und null bei Abbruch.
/// Sind nur Videos dabei, gibt es nichts zu fragen: dann sofort false.
Future<bool?> teilenWahl(BuildContext context, Api api, List<Eintrag> eintraege) async {
  final fotos = eintraege.where((e) => !e.istVideo).toList();
  if (fotos.isEmpty) return false;
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _TeilenWahl(api: api, fotos: fotos, alle: eintraege.length),
  );
}

class _TeilenWahl extends StatefulWidget {
  const _TeilenWahl({required this.api, required this.fotos, required this.alle});
  final Api api;
  final List<Eintrag> fotos;
  final int alle;

  @override
  State<_TeilenWahl> createState() => _TeilenWahlZustand();
}

class _TeilenWahlZustand extends State<_TeilenWahl> {
  late bool _optimiert = widget.api.speicher.teilenOptimiert;
  ({Uint8List original, Uint8List optimiert})? _vorschau;
  bool _vorschauFehlt = false;

  @override
  void initState() {
    super.initState();
    _vorschauLaden();
  }

  Future<void> _vorschauLaden() async {
    try {
      final bytes = await _kleinesBild(widget.api, widget.fotos.first);
      if (bytes == null) throw const FormatException('keine Vorschau');
      final v = await autoVorschau(bytes);
      if (mounted) setState(() => _vorschau = v);
    } catch (_) {
      if (mounted) setState(() => _vorschauFehlt = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    // Vorschau so gross, dass die Knöpfe auch quer noch Platz haben; sonst lässt sich das Fenster rollen
    final hoehe = (MediaQuery.of(context).size.height * 0.45).clamp(120.0, 560.0);
    final videos = widget.alle - widget.fotos.length;
    final v = _vorschau;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.fotos.length == 1
                  ? tr('Wie soll das Foto rausgehen?')
                  : tr('Wie sollen die {n} Fotos rausgehen?', {'n': widget.fotos.length}),
              style: t.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: hoehe,
              child: Center(
                child: v != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: AnimatedSwitcher(
                          duration: MediaQuery.of(context).disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          child: Image.memory(
                            _optimiert ? v.optimiert : v.original,
                            key: ValueKey(_optimiert),
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      )
                    : _vorschauFehlt
                        ? Text(tr('Keine Vorschau möglich.'), style: t.textTheme.bodySmall)
                        : const CircularProgressIndicator(),
              ),
            ),
            if (widget.fotos.length > 1 && v != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(tr('Vorschau: erstes Foto'), textAlign: TextAlign.center, style: t.textTheme.bodySmall),
              ),
            const SizedBox(height: 14),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, icon: const Icon(Icons.image_outlined), label: Text(tr('Original'))),
                ButtonSegment(value: true, icon: const Icon(Icons.auto_fix_high), label: Text(tr('Optimiert'))),
              ],
              selected: {_optimiert},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _optimiert = s.first),
            ),
            const SizedBox(height: 10),
            Text(
              _optimiert
                  ? tr('Helligkeit, Kontrast und Farben werden automatisch verbessert. Dein Original bleibt unverändert.')
                  : tr('Die Fotos gehen genau so raus, wie sie aufgenommen wurden.'),
              style: t.textTheme.bodySmall,
            ),
            if (videos > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  videos == 1
                      ? tr('Das Video geht immer im Original.')
                      : tr('Die {n} Videos gehen immer im Original.', {'n': videos}),
                  style: t.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Abbrechen'))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.share_outlined),
                    label: Text(tr('Teilen')),
                    onPressed: () {
                      widget.api.speicher.teilenOptimiertSetzen(_optimiert);
                      Navigator.pop(context, _optimiert);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ein kleines, schon richtig gedrehtes Bild für die Vorschau.
Future<Uint8List?> _kleinesBild(Api api, Eintrag e) async {
  if (e.lokal != null) return e.lokal!.thumbnailDataWithSize(const ThumbnailSize(900, 900), quality: 90);
  if (e.nas != null) {
    final r = await http.get(Uri.parse(api.vorschauUrl(e.nas!.id, gross: true)), headers: api.kopf);
    return r.statusCode == 200 ? r.bodyBytes : null;
  }
  return e.datei?.readAsBytes();
}

/// Holt die Dateien zum Teilen: vom Handy direkt, vom NAS erst herunterladen. Mit [optimiert] werden
/// Fotos verbessert; [nichtVerbessert] zählt Fotos, die deshalb trotzdem im Original rausgehen.
Future<({List<File> dateien, int nichtVerbessert})> teilenVorbereiten(Api api, List<Eintrag> eintraege,
    {bool optimiert = false}) async {
  final tmp = await getTemporaryDirectory();
  final ordner = Directory('${tmp.path}/teilen');
  if (await ordner.exists()) await ordner.delete(recursive: true);
  final roh = Directory('${ordner.path}/roh');
  await roh.create(recursive: true);
  final dateien = <File>[];
  final namen = <String>{};
  var nichtVerbessert = 0;

  // Gleiche Namen (z. B. zweimal IMG_0001) bekommen eine Nummer, damit nichts überschrieben wird
  File frei(String name) {
    final punkt = name.lastIndexOf('.');
    final stamm = punkt > 0 ? name.substring(0, punkt) : name;
    final endung = punkt > 0 ? name.substring(punkt) : '';
    var n = name;
    for (var i = 2; namen.contains(n.toLowerCase()); i++) {
      n = '$stamm ($i)$endung';
    }
    namen.add(n.toLowerCase());
    return File('${ordner.path}/$n');
  }

  for (final e in eintraege) {
    final verbessern = optimiert && !e.istVideo;
    File? datei = e.datei ?? await e.lokal?.originFile;
    if (datei == null && e.nas != null) {
      final r = await http.get(Uri.parse(api.originalUrl(e.nas!.id)), headers: api.kopf);
      if (r.statusCode != 200) throw ApiFehler(tr('Das Original liess sich nicht laden.'));
      // Wird es verbessert, ist das heruntergeladene Original nur ein Zwischenschritt
      datei = verbessern ? File('${roh.path}/${e.nas!.id}') : frei(e.nas!.dateiname);
      await datei.writeAsBytes(r.bodyBytes, flush: true);
    }
    if (datei == null) continue;
    if (!verbessern) {
      dateien.add(datei);
      continue;
    }
    try {
      final besser = await autoVerbessern(await datei.readAsBytes());
      final name = e.name.isNotEmpty ? e.name : datei.uri.pathSegments.last;
      final punkt = name.lastIndexOf('.');
      final ziel = frei('${punkt > 0 ? name.substring(0, punkt) : name}.jpg');
      await ziel.writeAsBytes(besser, flush: true);
      dateien.add(ziel);
    } catch (_) {
      // z. B. HEIC: lässt sich nicht verbessern, geht im Original
      nichtVerbessert++;
      if (datei.parent.path == roh.path && e.nas != null) {
        final ziel = frei(e.nas!.dateiname);
        dateien.add(await datei.copy(ziel.path));
      } else {
        dateien.add(datei);
      }
    }
  }
  return (dateien: dateien, nichtVerbessert: nichtVerbessert);
}
