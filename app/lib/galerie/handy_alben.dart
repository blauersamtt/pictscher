// Die Alben auf dem Handy (Kamera, WhatsApp, Screenshots …): Liste und Raster.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../api.dart';
import '../seiten/betrachter.dart';
import '../darstellung.dart';
import '../speicher.dart';

import '../sprache.dart';
import '../ui.dart';
import 'anordnung.dart';
import 'eintrag.dart';
import 'handy.dart';

/// Manche Fotos liegen in keinem benannten Ordner (direkt im Speicher).
String albumName(AssetPathEntity a) => a.name.trim().isEmpty ? tr('Ohne Album') : a.name;

/// Abschnitt «Auf diesem Handy» für die Ordner-Übersicht. Funktioniert auch ohne NAS.
class HandyAlbenAbschnitt extends StatefulWidget {
  const HandyAlbenAbschnitt({super.key});

  @override
  State<HandyAlbenAbschnitt> createState() => _HandyAlbenAbschnittState();
}

class _HandyAlbenAbschnittState extends State<HandyAlbenAbschnitt> {
  List<({AssetPathEntity album, int anzahl})>? _alben;
  bool _recht = true;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden({bool fragen = false}) async {
    final recht = await handyRecht(fragen: fragen);
    final alben = recht ? await handyAlben() : <({AssetPathEntity album, int anzahl})>[];
    if (!mounted) return;
    setState(() {
      _recht = recht;
      _alben = alben;
    });
  }

  /// Neues Album: Namen geben, Fotos auswählen, Android verschiebt sie in den neuen Ordner.
  /// Die Fotos behalten dabei ihre Kennung: Das Backup lädt sie nicht nochmals hoch.
  Future<void> _albumAnlegen() async {
    final name = (await nameAbfragen(context, titel: tr('Neues Album'), knopf: tr('Weiter')))?.trim();
    if (name == null || name.isEmpty || !mounted) return;
    final sauber = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final fotos = await Navigator.push<List<AssetEntity>>(
      context,
      MaterialPageRoute(builder: (_) => HandyAuswahlSeite(titel: sauber)),
    );
    if (fotos == null || fotos.isEmpty || !mounted) return;
    await versuchen(context, () async {
      final ok = await PhotoManager.editor.android.moveAssetsToPath(entities: fotos, targetPath: 'Pictures/$sauber');
      if (!ok) throw ApiFehler(tr('Android hat das Verschieben nicht erlaubt.'));
    });
    await _laden();
  }

  /// Album löschen heisst: alle seine Fotos in den Papierkorb des Handys (30 Tage zurückholbar).
  Future<void> _albumLoeschen(({AssetPathEntity album, int anzahl}) a) async {
    final ja = await bestaetigen(
      context,
      titel: tr('Album «{name}» löschen?', {'name': albumName(a.album)}),
      text: tr(
        'Die {n} Fotos und Videos darin kommen in den Papierkorb des Handys. Was schon auf dem NAS gesichert ist, bleibt dort.',
        {'n': a.anzahl},
      ),
      knopf: tr('Löschen'),
    );
    if (!ja || !mounted) return;
    await versuchen(context, () async {
      final alle = await a.album.getAssetListRange(start: 0, end: a.anzahl);
      await handyLoeschen(alle);
    });
    await _laden();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final alben = _alben;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 0, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('Auf diesem Handy'),
                  style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
                ),
              ),
              if (_recht)
                IconButton(
                  tooltip: tr('Neues Album'),
                  icon: const Icon(Icons.create_new_folder_outlined),
                  onPressed: _albumAnlegen,
                ),
            ],
          ),
        ),
        if (!_recht)
          Card(
            child: ListTile(
              leading: const Icon(Icons.phone_android),
              title: Text(tr('Handy-Alben zeigen')),
              subtitle: Text(tr('Dafür braucht Pictscher Zugriff auf deine Fotos.')),
              trailing: TextButton(onPressed: () => _laden(fragen: true), child: Text(tr('Erlauben'))),
            ),
          )
        else if (alben == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (alben.isEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(tr('Keine Fotos auf diesem Gerät.'), style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
          )
        else
          // Lange drücken und ziehen: eigene Reihenfolge. Beim Anordnen lässt sich ein Album auch löschen.
          AnordnungsRaster<({AssetPathEntity album, int anzahl})>(
            name: 'handyalben',
            elemente: alben,
            schluessel: (a) => a.album.id,
            maxBreite: 150,
            seitenverhaeltnis: 0.74,
            entfernen: _albumLoeschen,
            onTap: (a) => Navigator.push(context, MaterialPageRoute(builder: (_) => HandyAlbumSeite(album: a.album))),
            kachel: (context, a) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(aspectRatio: 1, child: AlbumBild(album: a.album)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
                  child: Text(
                    albumName(a.album),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    '${a.anzahl}',
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class AlbumBild extends StatefulWidget {
  const AlbumBild({super.key, required this.album});
  final AssetPathEntity album;

  @override
  State<AlbumBild> createState() => _AlbumBildState();
}

class _AlbumBildState extends State<AlbumBild> {
  AssetEntity? _erstes;

  @override
  void initState() {
    super.initState();
    widget.album.getAssetListRange(start: 0, end: 1).then((l) {
      if (mounted && l.isNotEmpty) setState(() => _erstes = l.first);
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = _erstes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: e == null
          ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHigh)
          : EintragBild(eintrag: Eintrag(lokal: e)),
    );
  }
}

/// Raster eines Handy-Albums. Zeigt, was schon auf dem NAS gesichert ist.
class HandyAlbumSeite extends StatefulWidget {
  const HandyAlbumSeite({super.key, required this.album});
  final AssetPathEntity album;

  @override
  State<HandyAlbumSeite> createState() => _HandyAlbumSeiteState();
}

class _HandyAlbumSeiteState extends State<HandyAlbumSeite> {
  final List<Eintrag> _eintraege = [];
  late final _seite = handySeiten(album: widget.album);
  Set<String> _gesichert = {};
  bool _laedt = false, _fertig = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 1500) _weiter();
    });
    Speicher.gesichertLesen().then((g) {
      _gesichert = g;
      _weiter();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _weiter() async {
    if (_laedt || _fertig) return;
    _laedt = true;
    try {
      final teil = await _seite();
      if (!mounted) return;
      setState(() {
        if (teil.isEmpty) _fertig = true;
        _eintraege.addAll(teil.map((a) => Eintrag(lokal: a, gesichert: _gesichert.contains(a.id))));
      });
    } finally {
      _laedt = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final offen = _eintraege.where((e) => e.ort == Ort.handy).length;
    return Scaffold(
      appBar: AppBar(title: Text(albumName(widget.album))),
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          if (_eintraege.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  offen == 0
                      ? tr('Alles auf dem NAS gesichert.')
                      : tr('{n} noch nicht auf dem NAS gesichert.', {'n': offen}),
                  style: TextStyle(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: math.max(rasterSpalten.value, MediaQuery.sizeOf(context).width ~/ 200),
                mainAxisSpacing: 3,
                crossAxisSpacing: 3,
              ),
              itemCount: _eintraege.length,
              itemBuilder: (context, i) {
                final e = _eintraege[i];
                return Builder(
                  key: ValueKey(e.schluessel),
                  builder: (kachel) => FotoKachel(
                    eintrag: e,
                    zeigeOrt: true,
                    onTap: () => Navigator.of(context, rootNavigator: true).push(
                      TrichterRoute(
                        kachel: kachel,
                        eintrag: e,
                        builder: (_) => Betrachter(
                          eintraege: _eintraege,
                          start: _eintraege.indexOf(e),
                          nachladen: _weiter,
                          geaendert: () => mounted ? setState(() {}) : null,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (!_fertig)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fotos vom Handy auswählen (für ein neues Album). Gibt die Auswahl zurück.
class HandyAuswahlSeite extends StatefulWidget {
  const HandyAuswahlSeite({super.key, required this.titel});
  final String titel;

  @override
  State<HandyAuswahlSeite> createState() => _HandyAuswahlSeiteState();
}

class _HandyAuswahlSeiteState extends State<HandyAuswahlSeite> {
  final List<AssetEntity> _fotos = [];
  final Set<String> _wahl = {};
  final _seite = handySeiten();
  final _scroll = ScrollController();
  bool _laedt = false, _fertig = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 1500) _weiter();
    });
    _weiter();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _weiter() async {
    if (_laedt || _fertig) return;
    _laedt = true;
    try {
      final teil = await _seite();
      if (!mounted) return;
      setState(() {
        if (teil.isEmpty) _fertig = true;
        _fotos.addAll(teil);
      });
    } finally {
      _laedt = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _wahl.isEmpty
              ? tr('Fotos für «{name}» wählen', {'name': widget.titel})
              : tr('{n} ausgewählt', {'n': _wahl.length}),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _wahl.isEmpty
                  ? null
                  : () => Navigator.pop(context, _fotos.where((f) => _wahl.contains(f.id)).toList()),
              child: Text(tr('Verschieben')),
            ),
          ),
        ],
      ),
      body: GridView.builder(
        controller: _scroll,
        padding: const EdgeInsets.all(3),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: math.max(rasterSpalten.value, MediaQuery.sizeOf(context).width ~/ 200),
          mainAxisSpacing: 3,
          crossAxisSpacing: 3,
        ),
        itemCount: _fotos.length,
        itemBuilder: (context, i) {
          final f = _fotos[i];
          final gewaehlt = _wahl.contains(f.id);
          return InkWell(
            onTap: () => setState(() => gewaehlt ? _wahl.remove(f.id) : _wahl.add(f.id)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedPadding(
                  duration: const Duration(milliseconds: 120),
                  padding: EdgeInsets.all(gewaehlt ? 8 : 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(gewaehlt ? 8 : 0),
                    child: EintragBild(eintrag: Eintrag(lokal: f)),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: Icon(
                    gewaehlt ? Icons.check_circle : Icons.circle_outlined,
                    color: gewaehlt ? t.colorScheme.primary : Colors.white,
                    semanticLabel: gewaehlt ? tr('Ausgewählt') : null,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
