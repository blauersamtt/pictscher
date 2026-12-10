// Die Alben auf dem Handy (Kamera, WhatsApp, Screenshots …): Liste und Raster.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../seiten/betrachter.dart';
import '../darstellung.dart';
import '../speicher.dart';
import '../sprache.dart';
import '../ui.dart';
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final alben = _alben;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 28, 4, 12),
        child: Text(tr('Auf diesem Handy'),
            style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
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
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
      else if (alben.isEmpty)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(tr('Keine Fotos auf diesem Gerät.'), style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
        )
      else
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 150,
            mainAxisSpacing: 14,
            crossAxisSpacing: 12,
            childAspectRatio: 0.74,
          ),
          itemCount: alben.length,
          itemBuilder: (context, k) {
            final a = alben[k];
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HandyAlbumSeite(album: a.album))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AspectRatio(aspectRatio: 1, child: _AlbumBild(album: a.album)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
                  child: Text(albumName(a.album),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text('${a.anzahl}', style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ),
              ]),
            );
          },
        ),
    ]);
  }
}

class _AlbumBild extends StatefulWidget {
  const _AlbumBild({required this.album});
  final AssetPathEntity album;

  @override
  State<_AlbumBild> createState() => _AlbumBildState();
}

class _AlbumBildState extends State<_AlbumBild> {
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
      body: CustomScrollView(controller: _scroll, slivers: [
        if (_eintraege.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                offen == 0 ? tr('Alles auf dem NAS gesichert.') : tr('{n} noch nicht auf dem NAS gesichert.', {'n': offen}),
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
                crossAxisSpacing: 3),
            itemCount: _eintraege.length,
            itemBuilder: (context, i) {
              final e = _eintraege[i];
              return FotoKachel(
                key: ValueKey(e.schluessel),
                eintrag: e,
                zeigeOrt: true,
                onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
                  builder: (_) => Betrachter(
                    eintraege: _eintraege,
                    start: _eintraege.indexOf(e),
                    nachladen: _weiter,
                    geaendert: () => mounted ? setState(() {}) : null,
                  ),
                )),
              );
            },
          ),
        ),
        if (!_fertig)
          const SliverToBoxAdapter(
            child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          ),
      ]),
    );
  }
}
