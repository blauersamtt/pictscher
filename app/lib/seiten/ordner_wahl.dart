// Zielordner auswählen (zum Verschieben und als Backup-Ziel). Man klickt sich durch die Ordner
// und tippt unten auf «Hierhin».
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../modelle.dart';
import '../sprache.dart';
import '../ui.dart';

class Ziel {
  Ziel(this.id, this.name);
  final String id, name;
}

/// Öffnet die Auswahl. [ohne]: dieser Ordner (und was darin liegt) ist kein gültiges Ziel.
Future<Ziel?> ordnerWaehlen(BuildContext context, {required String titel, String? ohne}) =>
    Navigator.of(context, rootNavigator: true)
        .push<Ziel>(MaterialPageRoute(builder: (_) => _Wahl(titel: titel, ohne: ohne), fullscreenDialog: true));

class _Ebene {
  _Ebene(this.id, this.name, this.stufe, this.kinder);
  final String? id; // null = Übersicht der Bereiche
  final String name;
  final int stufe;
  final List<({String id, String name, int stufe})> kinder;
}

class _Wahl extends StatefulWidget {
  const _Wahl({required this.titel, this.ohne});
  final String titel;
  final String? ohne;

  @override
  State<_Wahl> createState() => _WahlState();
}

class _WahlState extends State<_Wahl> {
  final List<_Ebene> _stapel = [];
  String? _fehler;
  bool _laedt = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bereiche());
  }

  Future<void> _bereiche() async {
    try {
      final b = await apiVon(context).bereiche();
      setState(() {
        _stapel
          ..clear()
          ..add(_Ebene(null, tr('Ordner'), 0, [for (final x in b) (id: x.ordnerId, name: x.name, stufe: x.stufe)]));
        _laedt = false;
      });
    } on ApiFehler catch (f) {
      setState(() => _fehler = f.meldung);
    }
  }

  Future<void> _hinein(({String id, String name, int stufe}) o) async {
    setState(() => _laedt = true);
    try {
      final kinder = await apiVon(context).unterordner(o.id);
      setState(() {
        _stapel.add(_Ebene(o.id, o.name, o.stufe, [
          for (final k in kinder)
            if (k.id != widget.ohne) (id: k.id, name: k.name, stufe: o.stufe),
        ]));
        _laedt = false;
      });
    } on ApiFehler catch (f) {
      setState(() {
        _fehler = f.meldung;
        _laedt = false;
      });
    }
  }

  Future<void> _neuerOrdner(_Ebene e) async {
    final name = await nameAbfragen(context, titel: tr('Neuer Ordner'), knopf: tr('Anlegen'));
    if (name == null || name.isEmpty || !mounted) return;
    if (await versuchen(context, () => apiVon(context).ordnerAnlegen(e.id!, name))) {
      _stapel.removeLast();
      await _hinein((id: e.id!, name: e.name, stufe: e.stufe));
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _stapel.isEmpty ? null : _stapel.last;
    final darfHierhin = e?.id != null && e!.stufe >= hochladen;
    return PopScope(
      canPop: _stapel.length <= 1,
      onPopInvokedWithResult: (gepoppt, _) {
        if (!gepoppt) setState(_stapel.removeLast);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.titel),
          bottom: e == null || e.id == null
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(28),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(_stapel.skip(1).map((s) => s.name).join(' › '), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ),
          actions: [
            if (darfHierhin)
              IconButton(tooltip: tr('Neuer Ordner'), icon: const Icon(Icons.create_new_folder_outlined), onPressed: () => _neuerOrdner(e)),
          ],
        ),
        body: _fehler != null
            ? FehlerHinweis(meldung: _fehler!, nochmal: () {
                setState(() => _fehler = null);
                _bereiche();
              })
            : _laedt || e == null
                ? const Center(child: CircularProgressIndicator())
                : e.kinder.isEmpty
                    ? Center(child: Text(tr('Keine Unterordner.')))
                    : ListView(children: [
                        for (final k in e.kinder)
                          ListTile(
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(k.name),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _hinein(k),
                          ),
                      ]),
        bottomNavigationBar: e?.id == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: darfHierhin ? () => Navigator.pop(context, Ziel(e.id!, e.name)) : null,
                    child: Text(darfHierhin ? tr('Hierhin: {name}', {'name': e.name}) : tr('Hier darfst du nichts ablegen')),
                  ),
                ),
              ),
      ),
    );
  }
}
