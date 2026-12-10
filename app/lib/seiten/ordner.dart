// Ordner ansehen und verwalten: Bereiche, Unterordner, Fotoraster, Auswahl, Hochladen.
import 'dart:async';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../darstellung.dart';
import '../galerie/eintrag.dart';
import '../galerie/handy_alben.dart';
import '../modelle.dart';
import '../sprache.dart';
import '../ui.dart';
import 'betrachter.dart';
import 'ordner_wahl.dart';

/// Einstieg: Meine Fotos, Familie, eingebundene und geteilte Ordner.
class BereicheSeite extends StatefulWidget {
  const BereicheSeite({super.key});

  @override
  State<BereicheSeite> createState() => _BereicheSeiteState();
}

class _BereicheSeiteState extends State<BereicheSeite> {
  Future<List<Bereich>>? _laden;

  Future<List<Bereich>> _holen() async {
    final api = apiVon(context);
    if (api.basis == null && await api.verbindungFinden() == null) {
      throw ApiFehler(tr('Pictscher ist gerade nicht erreichbar. Bist du im Heimnetz oder mit Tailscale verbunden?'));
    }
    return api.bereiche();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _laden ??= _holen();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget ueberschrift(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
          child: Text(text, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ordner'))),
      body: FutureBuilder<List<Bereich>>(
        future: _laden,
        builder: (context, s) {
          final bereiche = (s.data ?? const <Bereich>[]).where((b) => !b.ausgeblendet).toList();
          return RefreshIndicator(
            onRefresh: () async {
              final neu = _holen();
              setState(() => _laden = neu);
              await neu.catchError((_) => <Bereich>[]);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                ueberschrift(tr('Auf dem NAS')),
                if (s.hasError)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.cloud_off_outlined),
                      title: Text('${s.error}'),
                      trailing: TextButton(
                          onPressed: () => setState(() => _laden = _holen()), child: Text(tr('Nochmal'))),
                    ),
                  )
                else if (!s.hasData)
                  const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 240,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1,
                    ),
                    itemCount: bereiche.length,
                    itemBuilder: (context, k) {
                      final b = bereiche[k];
                      return BereichKachel(
                        bereich: b,
                        onTap: () => Navigator.push(
                            context, MaterialPageRoute(builder: (_) => OrdnerSeite(id: b.ordnerId, name: b.anzeigename))),
                      );
                    },
                  ),
                const HandyAlbenAbschnitt(),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Grosse Kachel mit Titelbild für einen Bereich auf dem NAS (wie die Alben in Apple Fotos).
class BereichKachel extends StatelessWidget {
  const BereichKachel({super.key, required this.bereich, required this.onTap});
  final Bereich bereich;
  final VoidCallback onTap;

  static const _art = {
    'eigen': (Icons.person_rounded, Color(0xFF3D7BFF)),
    'familie': (Icons.family_restroom_rounded, Color(0xFFFF8A3D)),
    'gemeinsam': (Icons.folder_rounded, Color(0xFF8B5CF6)),
    'backup': (Icons.cloud_upload_rounded, Color(0xFF2FB36B)),
    'extern': (Icons.inventory_2_rounded, Color(0xFF14B8A6)),
    'geteilt': (Icons.folder_shared_rounded, Color(0xFFEC4899)),
  };

  @override
  Widget build(BuildContext context) {
    final b = bereich;
    final (symbol, farbe) = _art[b.art] ?? (Icons.folder_rounded, const Color(0xFF7A828C));
    final untertitel = switch (b.art) {
      'eigen' => tr('Nur für dich'),
      'familie' => tr('Für alle im Haushalt'),
      'gemeinsam' => tr('Gemeinsamer Ordner'),
      'backup' => tr('Handy-Backups'),
      'extern' => b.stufe >= bearbeiten ? tr('Eingebundener Ordner') : tr('Eingebundener Ordner, nur ansehen'),
      _ => b.von == null ? tr('Mit dir geteilt') : tr('Von {name} geteilt', {'name': b.von}),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Material(
        color: farbe.withValues(alpha: 0.18),
        child: InkWell(
          onTap: onTap,
          child: Stack(fit: StackFit.expand, children: [
            if (b.titel != null)
              ServerBild(id: b.titel!)
            else
              Center(child: Icon(symbol, size: 56, color: farbe.withValues(alpha: 0.7))),
            // Verlauf unten, damit die Schrift auf jedem Foto lesbar bleibt
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.45, 1],
                  colors: [Colors.transparent, Color(0xCC000000)],
                ),
              ),
            ),
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: farbe, borderRadius: BorderRadius.circular(10)),
                child: Icon(symbol, size: 16, color: Colors.white),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(b.anzeigename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                Text(
                  b.anzahl > 0 ? '${b.anzahl == 1 ? tr('1 Datei') : tr('{n} Dateien', {'n': b.anzahl})} · $untertitel' : untertitel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xDDFFFFFF), fontSize: 12),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class OrdnerSeite extends StatefulWidget {
  const OrdnerSeite({super.key, required this.id, required this.name});
  final String id, name;

  @override
  State<OrdnerSeite> createState() => _OrdnerSeiteState();
}

class _OrdnerSeiteState extends State<OrdnerSeite> {
  OrdnerInhalt? _inhalt;
  String? _fehler;
  Timer? _abfrage;
  final Set<String> _auswahl = {};
  int _spalten = 4;
  String? _hochladeText;

  bool get _waehlen => _auswahl.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _spalten = rasterSpalten.value;
    WidgetsBinding.instance.addPostFrameCallback((_) => _laden());
  }

  @override
  void dispose() {
    _abfrage?.cancel();
    super.dispose();
  }

  Future<void> _laden() async {
    try {
      final i = await apiVon(context).ordner(widget.id);
      if (!mounted) return;
      setState(() {
        _inhalt = i;
        _fehler = null;
        _auswahl.removeWhere((id) => !i.medien.any((m) => m.id == id));
      });
      // Vorschaubilder werden noch erzeugt: alle paar Sekunden nachschauen
      _abfrage?.cancel();
      if (i.vorschauenOffen) _abfrage = Timer(const Duration(seconds: 4), _laden);
    } on ApiFehler catch (f) {
      if (mounted) setState(() => _fehler = f.meldung);
    }
  }

  Future<void> _spaltenAendern(int delta) async {
    final neu = (_spalten + delta).clamp(2, 7);
    setState(() => _spalten = neu);
    await spaltenSetzen(neu);
  }

  Future<void> _neuerOrdner() async {
    final name = await nameAbfragen(context, titel: tr('Neuer Ordner'), knopf: tr('Anlegen'));
    if (name == null || name.isEmpty || !mounted) return;
    if (await versuchen(context, () => apiVon(context).ordnerAnlegen(widget.id, name))) _laden();
  }

  Future<void> _umbenennen() async {
    final name = await nameAbfragen(context, titel: tr('Ordner umbenennen'), start: _inhalt?.name ?? widget.name, knopf: tr('Umbenennen'));
    if (name == null || name.isEmpty || !mounted) return;
    if (await versuchen(context, () => apiVon(context).ordnerUmbenennen(widget.id, name))) _laden();
  }

  Future<void> _ordnerVerschieben() async {
    final ziel = await ordnerWaehlen(context, titel: tr('Verschieben nach …'), ohne: widget.id);
    if (ziel == null || !mounted) return;
    if (await versuchen(context, () => apiVon(context).ordnerVerschieben(widget.id, ziel.id))) {
      if (mounted) {
        melden(context, tr('Verschoben nach {name}.', {'name': ziel.name}));
        Navigator.pop(context, true);
      }
    }
  }

  Future<void> _ordnerLoeschen() async {
    final ok = await bestaetigen(context,
        titel: tr('Ordner löschen?'),
        text: tr('«{name}» kommt mit allem Inhalt in den Papierkorb. Dort lässt er sich 30 Tage lang wiederherstellen.',
            {'name': _inhalt?.name}),
        knopf: tr('In den Papierkorb'));
    if (!ok || !mounted) return;
    if (await versuchen(context, () => apiVon(context).ordnerLoeschen(widget.id))) {
      if (mounted) Navigator.pop(context, true);
    }
  }

  Future<void> _auswahlLoeschen() async {
    final n = _auswahl.length;
    final ok = await bestaetigen(context,
        titel: n == 1 ? tr('Foto löschen?') : tr('{n} Fotos löschen?', {'n': n}),
        text: n == 1
            ? tr('Es kommt in den Papierkorb und lässt sich dort wiederherstellen.')
            : tr('Sie kommen in den Papierkorb und lassen sich dort wiederherstellen.'),
        knopf: tr('In den Papierkorb'));
    if (!ok || !mounted) return;
    if (await versuchen(context, () => apiVon(context).medienLoeschen(_auswahl.toList()))) {
      setState(_auswahl.clear);
      _laden();
    }
  }

  Future<void> _auswahlVerschieben() async {
    final ziel = await ordnerWaehlen(context, titel: tr('Verschieben nach …'));
    if (ziel == null || !mounted) return;
    if (await versuchen(context, () => apiVon(context).medienVerschieben(_auswahl.toList(), ziel.id))) {
      if (mounted) melden(context, tr('Verschoben nach {name}.', {'name': ziel.name}));
      setState(_auswahl.clear);
      _laden();
    }
  }

  /// Fotos und Videos vom Handy in diesen Ordner hochladen.
  Future<void> _hochladen() async {
    final dateien = await ImagePicker().pickMultipleMedia(requestFullMetadata: true);
    if (dateien.isEmpty || !mounted) return;
    final api = apiVon(context);
    var neu = 0, doppelt = 0, fehler = 0;
    for (var i = 0; i < dateien.length; i++) {
      setState(() => _hochladeText = tr('Lade hoch: {i} von {n}', {'i': i + 1, 'n': dateien.length}));
      try {
        final r = await api.hochladen(widget.id, File(dateien[i].path), dateien[i].name);
        if (r.status == 'neu') neu++;
        if (r.status == 'duplikat') doppelt++;
        if (r.status == 'uebersprungen') fehler++;
      } catch (_) {
        fehler++;
      }
    }
    if (!mounted) return;
    setState(() => _hochladeText = null);
    melden(context, [
      if (neu > 0) tr('{n} hochgeladen', {'n': neu}),
      if (doppelt > 0) tr('{n} waren schon da', {'n': doppelt}),
      if (fehler > 0) tr('{n} nicht möglich', {'n': fehler}),
    ].join(', '));
    _laden();
  }

  void _oeffnen(Medium m) {
    final medien = _inhalt!.medien;
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
      builder: (_) => Betrachter(eintraege: medien.map(Eintrag.vonNas).toList(), start: medien.indexOf(m)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final i = _inhalt;
    final t = Theme.of(context);
    return PopScope(
      canPop: !_waehlen,
      onPopInvokedWithResult: (gepoppt, _) {
        if (!gepoppt) setState(_auswahl.clear);
      },
      child: Scaffold(
        appBar: _waehlen
            ? AppBar(
                leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_auswahl.clear)),
                title: Text(tr('{n} gewählt', {'n': _auswahl.length})),
                actions: [
                  if (i?.darfBearbeiten ?? false) ...[
                    IconButton(tooltip: tr('Verschieben'), icon: const Icon(Icons.drive_file_move_outline), onPressed: _auswahlVerschieben),
                    IconButton(tooltip: tr('Löschen'), icon: const Icon(Icons.delete_outline), onPressed: _auswahlLoeschen),
                  ],
                ],
              )
            : AppBar(
                title: Text(i == null ? widget.name : anzeigeName(i.name)),
                actions: [
                  if (i?.darfHochladen ?? false)
                    IconButton(tooltip: tr('Neuer Ordner'), icon: const Icon(Icons.create_new_folder_outlined), onPressed: _neuerOrdner),
                  PopupMenuButton<String>(
                    onSelected: (w) => switch (w) {
                      'hochladen' => _hochladen(),
                      'groesser' => _spaltenAendern(-1),
                      'kleiner' => _spaltenAendern(1),
                      'umbenennen' => _umbenennen(),
                      'verschieben' => _ordnerVerschieben(),
                      'loeschen' => _ordnerLoeschen(),
                      _ => null,
                    },
                    itemBuilder: (_) => [
                      if (i?.darfHochladen ?? false)
                        PopupMenuItem(value: 'hochladen', child: Text(tr('Vom Handy hochladen'))),
                      PopupMenuItem(value: 'groesser', child: Text(tr('Grössere Bilder'))),
                      PopupMenuItem(value: 'kleiner', child: Text(tr('Kleinere Bilder'))),
                      if ((i?.darfBearbeiten ?? false) && !(i?.istWurzel ?? true)) ...[
                        PopupMenuItem(value: 'umbenennen', child: Text(tr('Umbenennen'))),
                        PopupMenuItem(value: 'verschieben', child: Text(tr('Verschieben'))),
                        PopupMenuItem(value: 'loeschen', child: Text(tr('In den Papierkorb'))),
                      ],
                    ],
                  ),
                ],
              ),
        body: _fehler != null && i == null
            ? FehlerHinweis(meldung: _fehler!, nochmal: _laden)
            : i == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _laden,
                    child: CustomScrollView(slivers: [
                      if (_hochladeText != null)
                        SliverToBoxAdapter(
                          child: Column(children: [
                            const LinearProgressIndicator(),
                            Padding(padding: const EdgeInsets.all(8), child: Text(_hochladeText!)),
                          ]),
                        ),
                      if (i.brotkrumen.length > 1)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                            child: Text(i.brotkrumen.map((b) => anzeigeName(b.name)).join(' › '),
                                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      if (i.unterordner.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                          sliver: SliverGrid.builder(
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 220,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.82,
                            ),
                            itemCount: i.unterordner.length,
                            itemBuilder: (context, k) => _OrdnerKarte(
                              ordner: i.unterordner[k],
                              onTap: () async {
                                final u = i.unterordner[k];
                                await Navigator.push(
                                    context, MaterialPageRoute(builder: (_) => OrdnerSeite(id: u.id, name: u.name)));
                                _laden();
                              },
                            ),
                          ),
                        ),
                      if (i.medien.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          sliver: SliverGrid.builder(
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: _spalten, mainAxisSpacing: 3, crossAxisSpacing: 3),
                            itemCount: i.medien.length,
                            itemBuilder: (context, k) {
                              final m = i.medien[k];
                              return FotoKachel(
                                eintrag: Eintrag.vonNas(m),
                                gewaehlt: _waehlen ? _auswahl.contains(m.id) : null,
                                onTap: () => _waehlen
                                    ? setState(() => _auswahl.contains(m.id) ? _auswahl.remove(m.id) : _auswahl.add(m.id))
                                    : _oeffnen(m),
                                onLongPress: () => setState(() => _auswahl.add(m.id)),
                              );
                            },
                          ),
                        ),
                      if (i.unterordner.isEmpty && i.medien.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Text(
                                i.darfHochladen
                                    ? tr('Dieser Ordner ist leer. Lege oben einen Unterordner an oder lade Fotos vom Handy hoch.')
                                    : tr('Dieser Ordner ist leer.'),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: t.colorScheme.onSurfaceVariant),
                              ),
                            ),
                          ),
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ]),
                  ),
      ),
    );
  }
}

class _OrdnerKarte extends StatelessWidget {
  const _OrdnerKarte({required this.ordner, required this.onTap});
  final Unterordner ordner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final v = ordner.vorschau;
    Widget bild(int n) => n < v.length ? ServerBild(id: v[n]) : ColoredBox(color: t.colorScheme.surfaceContainerHigh);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: v.isEmpty
                ? ColoredBox(
                    color: t.colorScheme.primary.withValues(alpha: 0.12),
                    child: Icon(Icons.folder_rounded, size: 48, color: t.colorScheme.primary.withValues(alpha: 0.7)),
                  )
                : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(flex: 2, child: bild(0)),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Expanded(child: bild(1)),
                        const SizedBox(height: 2),
                        Expanded(child: bild(2)),
                      ]),
                    ),
                  ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ordner.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(ordner.anzahl == 1 ? tr('1 Datei') : tr('{n} Dateien', {'n': ordner.anzahl}),
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}
