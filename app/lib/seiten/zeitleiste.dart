// Galerie: alle Fotos und Videos vom Handy und vom NAS in einer Zeitleiste, neueste zuerst.
// Ein kleines Zeichen zeigt, wo ein Foto liegt. Ohne Verbindung zum NAS: nur das Handy.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../galerie/eintrag.dart';
import '../darstellung.dart';
import '../galerie/handy.dart';
import '../galerie/handy_alben.dart';
import '../galerie/zusammenfuehren.dart';
import '../modelle.dart';
import '../speicher.dart';
import '../sprache.dart';
import '../ui.dart';
import 'betrachter.dart';

class ZeitleisteSeite extends StatefulWidget {
  const ZeitleisteSeite({super.key});

  @override
  State<ZeitleisteSeite> createState() => _ZeitleisteSeiteState();
}

class _ZeitleisteSeiteState extends State<ZeitleisteSeite> {
  final List<Eintrag> _eintraege = [];
  Zusammenfuehrer<AssetEntity, Medium>? _z;
  int _uebernommen = 0;
  bool _laedt = false, _gestartet = false, _handy = false;
  Set<String> _gesichert = {};
  final _scroll = ScrollController();
  Timer? _aenderung;

  /// Was oben gewählt ist: 'alle' (Handy und NAS), 'nas', 'handy' oder 'album:' plus Kennung.
  String _quelle = 'alle';
  String _quelleName = '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 1500) _weiter();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_gestartet) {
      _gestartet = true;
      _neu();
    }
  }

  @override
  void dispose() {
    _aenderung?.cancel();
    PhotoManager.removeChangeCallback(_handyGeaendert);
    PhotoManager.stopChangeNotify();
    _scroll.dispose();
    super.dispose();
  }

  /// Neues Foto aufgenommen oder gelöscht: kurz warten, dann neu laden.
  void _handyGeaendert(MethodCall _) {
    _aenderung?.cancel();
    _aenderung = Timer(const Duration(seconds: 2), () {
      if (mounted) _neu();
    });
  }

  Future<void> _neu({bool fragen = false}) async {
    final api = apiVon(context);
    final handyErlaubt = await handyRecht(fragen: fragen);
    final prefs = await SharedPreferences.getInstance();
    var quelle = prefs.getString('fotosQuelle') ?? 'alle';
    AssetPathEntity? album;
    if (quelle.startsWith('album:')) {
      album = handyErlaubt ? await _albumSuchen(quelle.substring(6)) : null;
      if (album == null) quelle = 'alle'; // Album gibt es nicht mehr
    }
    final handy = handyErlaubt && quelle != 'nas';
    final mitNas = quelle == 'alle' || quelle == 'nas';
    if (handy && !_handy) {
      PhotoManager.addChangeCallback(_handyGeaendert);
      PhotoManager.startChangeNotify();
    }
    final zuordnung = handy ? await Speicher.zuordnungLesen() : <String, String>{};
    final gesichert = handy ? await Speicher.gesichertLesen() : <String>{};
    Medium? letztes;
    var nasEnde = false;
    final z = Zusammenfuehrer<AssetEntity, Medium>(
      lokalLaden: handy ? handySeiten(album: album) : () async => const [],
      nasLaden: () async {
        if (nasEnde || !mitNas) return const [];
        if (api.basis == null && await api.verbindungFinden() == null) {
          throw ApiFehler(tr('Der Server ist gerade nicht erreichbar.'), code: 'offline');
        }
        final r = await api.zeitleiste(nach: letztes, anzahl: 300);
        if (r.medien.isNotEmpty) letztes = r.medien.last;
        if (!r.mehr) nasEnde = true;
        return r.medien;
      },
      lokalZeit: (a) => a.createDateTime,
      nasZeit: (m) => m.aufgenommen,
      lokalName: (a) => a.title ?? '',
      nasName: (m) => m.dateiname,
      nasId: (m) => m.id,
      lokalId: (a) => a.id,
      zuordnung: zuordnung,
    );
    if (!mounted) return;
    setState(() {
      _handy = handy;
      _quelle = quelle;
      _quelleName = album == null ? '' : albumName(album);
      _gesichert = gesichert;
      _z = z;
      _uebernommen = 0;
      _eintraege.clear();
    });
    await _weiter();
  }

  Future<AssetPathEntity?> _albumSuchen(String id) async {
    for (final a in await handyAlben()) {
      if (a.album.id == id) return a.album;
    }
    return null;
  }

  String get _titel => switch (_quelle) {
        'nas' => tr('Auf dem NAS'),
        'handy' => tr('Auf dem Handy'),
        'alle' => tr('Alle Fotos'),
        _ => _quelleName,
      };

  /// Unten aufgehende Liste: Alle Fotos, nur NAS, nur Handy oder ein einzelnes Handy-Album.
  Future<void> _quelleWaehlen() async {
    final alben = await handyRecht() ? await handyAlben() : <({AssetPathEntity album, int anzahl})>[];
    // Die Kamera zuerst, dann die grössten Alben
    alben.sort((x, y) => (_istKamera(y.album) ? 1 : 0) - (_istKamera(x.album) ? 1 : 0));
    if (!mounted) return;
    final wahl = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final t = Theme.of(context);
        Widget eintrag(String wert, Widget bild, String titel, [String? unter]) => ListTile(
              leading: SizedBox.square(dimension: 48, child: bild),
              title: Text(titel, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: unter == null ? null : Text(unter),
              trailing: _quelle == wert ? Icon(Icons.check_rounded, color: t.colorScheme.primary) : null,
              onTap: () => Navigator.pop(context, wert),
            );
        Widget symbol(IconData i) => DecoratedBox(
              decoration: BoxDecoration(color: t.colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
              child: Icon(i),
            );
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.92,
          builder: (context, scroll) => ListView(controller: scroll, children: [
            eintrag('alle', symbol(Icons.photo_library_outlined), tr('Alle Fotos'), tr('Handy und NAS zusammen')),
            eintrag('nas', symbol(Icons.dns_outlined), tr('Auf dem NAS')),
            if (alben.isNotEmpty) eintrag('handy', symbol(Icons.phone_android), tr('Auf dem Handy'), tr('Alle Alben')),
            if (alben.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(tr('Handy-Alben'), style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
            for (final a in alben)
              eintrag('album:${a.album.id}', ClipRRect(borderRadius: BorderRadius.circular(12), child: AlbumBild(album: a.album)),
                  albumName(a.album), '${a.anzahl}'),
          ]),
        );
      },
    );
    if (wahl == null || wahl == _quelle) return;
    await (await SharedPreferences.getInstance()).setString('fotosQuelle', wahl);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await _neu();
  }

  static bool _istKamera(AssetPathEntity a) => RegExp(r'^(camera|kamera|dcim)$', caseSensitive: false).hasMatch(a.name.trim());

  Future<void> _weiter() async {
    final z = _z;
    if (_laedt || z == null || z.fertig) return;
    _laedt = true;
    try {
      await z.weiter();
      if (!mounted || z != _z) return;
      setState(() {
        for (final p in z.liste.skip(_uebernommen)) {
          _eintraege.add(Eintrag(
            lokal: p.lokal,
            nas: p.nas,
            gesichert: p.lokal != null && _gesichert.contains(p.lokal!.id),
          ));
        }
        _uebernommen = z.liste.length;
      });
    } finally {
      _laedt = false;
    }
    // Bildschirm noch nicht voll? Nach dem Zeichnen gleich weiterladen
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (_z?.fertig ?? true)) return;
      if (!_scroll.hasClients || _scroll.position.extentAfter < 1500) unawaited(_weiter());
    });
  }

  void _oeffnen(Eintrag e, BuildContext kachel) {
    Navigator.of(context, rootNavigator: true).push(TrichterRoute(
      kachel: kachel,
      eintrag: e,
      builder: (_) => Betrachter(
        eintraege: _eintraege,
        start: _eintraege.indexOf(e),
        nachladen: _weiter,
        geaendert: () => mounted ? setState(() {}) : null,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final z = _z;
    final gruppen = <String, List<Eintrag>>{};
    for (final e in _eintraege) {
      final d = e.zeit;
      gruppen.putIfAbsent(d == null ? tr('Ohne Datum') : monatJahrText(d), () => []).add(e);
    }
    final offline = z?.nasFehler != null;
    final fertig = z?.fertig ?? false;
    final hinweise = <Widget>[
      if (!_handy && z != null && _quelle == 'alle')
        _Hinweis(
          icon: Icons.phone_android,
          text: tr('Auch die Fotos auf diesem Handy hier zeigen?'),
          knopf: tr('Erlauben'),
          onPressed: () => _neu(fragen: true),
        ),
      if (offline)
        _Hinweis(
          icon: Icons.cloud_off_outlined,
          text: tr('Das NAS ist gerade nicht erreichbar. Du siehst nur die Fotos auf dem Handy.'),
          knopf: tr('Nochmal'),
          onPressed: () async {
            apiVon(context).basis = null;
            await _neu();
          },
        ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          button: true,
          label: tr('Auswahl ändern'),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _quelleWaehlen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(_titel, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 2),
                const Icon(Icons.keyboard_arrow_down_rounded),
              ]),
            ),
          ),
        ),
      ),
      body: z == null || (_eintraege.isEmpty && !fertig)
          ? Column(children: [...hinweise, const Expanded(child: Center(child: CircularProgressIndicator()))])
          : RefreshIndicator(
              onRefresh: _neu,
              child: CustomScrollView(controller: _scroll, slivers: [
                for (final h in hinweise) SliverToBoxAdapter(child: h),
                if (_eintraege.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(tr('Noch keine Fotos. Lade welche hoch oder schalte das Backup ein.'),
                            textAlign: TextAlign.center, style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
                      ),
                    ),
                  ),
                for (final g in gruppen.entries) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text(g.key, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    sliver: SliverGrid.builder(
                      // Handy: 4 Spalten; Tablet und Fernseher: so viele, dass jede Kachel etwa 200 Punkte breit ist
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: math.max(rasterSpalten.value, MediaQuery.sizeOf(context).width ~/ 200),
                          mainAxisSpacing: 3,
                          crossAxisSpacing: 3),
                      itemCount: g.value.length,
                      itemBuilder: (context, i) {
                        final e = g.value[i];
                        // Builder: sein context ist die Kachel selbst, von dort startet die Öffnungs-Animation
                        return Builder(
                          key: ValueKey(e.schluessel),
                          builder: (kachel) => FotoKachel(
                            eintrag: e,
                            zeigeOrt: _handy,
                            onTap: () => _oeffnen(e, kachel),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                if (_eintraege.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: !fertig
                            ? const CircularProgressIndicator()
                            : Text(_zusammenfassung(), style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
                      ),
                    ),
                  ),
              ]),
            ),
    );
  }

  String _zusammenfassung() {
    final nurHandy = _eintraege.where((e) => e.ort == Ort.handy).length;
    final n = _eintraege.length;
    final gesamt = n == 1 ? tr('1 Foto') : tr('{n} Fotos und Videos', {'n': n});
    return nurHandy == 0 ? gesamt : '$gesamt · ${tr('{n} nur auf dem Handy', {'n': nurHandy})}';
  }
}

class _Hinweis extends StatelessWidget {
  const _Hinweis({required this.icon, required this.text, required this.knopf, required this.onPressed});
  final IconData icon;
  final String text, knopf;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(children: [
          Icon(icon),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
          TextButton(onPressed: onPressed, child: Text(knopf)),
        ]),
      ),
    );
  }
}
