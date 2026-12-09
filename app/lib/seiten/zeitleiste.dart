// Zeitleiste: alle Fotos, die ich sehen darf, neueste zuerst, nach Monat gruppiert.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../modelle.dart';
import '../ui.dart';
import 'betrachter.dart';

class ZeitleisteSeite extends StatefulWidget {
  const ZeitleisteSeite({super.key});

  @override
  State<ZeitleisteSeite> createState() => _ZeitleisteSeiteState();
}

class _ZeitleisteSeiteState extends State<ZeitleisteSeite> {
  final List<Medium> _medien = [];
  bool _mehr = true, _laedt = false, _gestartet = false;
  String? _fehler;
  final _scroll = ScrollController();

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
      _weiter();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _neu() async {
    setState(() {
      _medien.clear();
      _mehr = true;
      _fehler = null;
    });
    await _weiter();
  }

  Future<void> _weiter() async {
    if (_laedt || !_mehr) return;
    _laedt = true;
    try {
      final api = apiVon(context);
      if (api.basis == null) await api.verbindungFinden();
      final r = await api.zeitleiste(nach: _medien.isEmpty ? null : _medien.last);
      if (!mounted) return;
      setState(() {
        _medien.addAll(r.medien);
        _mehr = r.mehr && r.medien.isNotEmpty;
        _fehler = null;
      });
    } on ApiFehler catch (f) {
      if (mounted) setState(() => _fehler = f.meldung);
    } finally {
      _laedt = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    // Nach Monat gruppieren (Fotos ohne Datum ganz am Ende)
    final gruppen = <String, List<Medium>>{};
    for (final m in _medien) {
      final d = m.aufgenommen;
      gruppen.putIfAbsent(d == null ? 'Ohne Datum' : '${monatName(d.month)} ${d.year}', () => []).add(m);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Zeitleiste')),
      body: _fehler != null && _medien.isEmpty
          ? FehlerHinweis(meldung: _fehler!, nochmal: _neu)
          : _medien.isEmpty && _mehr
              ? const Center(child: CircularProgressIndicator())
              : _medien.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text('Noch keine Fotos. Lade welche hoch oder schalte das Backup ein.',
                            textAlign: TextAlign.center, style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _neu,
                      child: CustomScrollView(controller: _scroll, slivers: [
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
                                  crossAxisCount: math.max(4, MediaQuery.sizeOf(context).width ~/ 200),
                                  mainAxisSpacing: 3,
                                  crossAxisSpacing: 3),
                              itemCount: g.value.length,
                              itemBuilder: (context, i) {
                                final m = g.value[i];
                                return FotoKachel(
                                  medium: m,
                                  onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
                                    builder: (_) => Betrachter(medien: _medien, start: _medien.indexOf(m), nachladen: _weiter),
                                  )),
                                );
                              },
                            ),
                          ),
                        ],
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Center(
                              child: _mehr ? const CircularProgressIndicator() : Text('${_medien.length} Fotos und Videos',
                                  style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
                            ),
                          ),
                        ),
                      ]),
                    ),
    );
  }
}
