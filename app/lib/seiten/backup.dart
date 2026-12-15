// Backup: ein/aus, Alben und Ziele. Unter «Mehr» liegen «Wann sichern» und «Platz freigeben».
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../api.dart';
import '../backup/dienst.dart';
import '../galerie/handy.dart';
import '../galerie/handy_alben.dart';
import '../speicher.dart';
import '../sprache.dart';
import '../ui.dart';
import 'ordner_wahl.dart';

class BackupSeite extends StatefulWidget {
  const BackupSeite({super.key});

  @override
  State<BackupSeite> createState() => _BackupSeiteState();
}

class _BackupSeiteState extends State<BackupSeite> with WidgetsBindingObserver {
  BackupEinstellungen? _e;
  List<AssetPathEntity> _alben = [];
  final Map<String, int> _anzahl = {};
  bool _recht = false;
  Fortschritt? _fortschritt;
  bool _laeuft = false;
  Timer? _anzeige;

  Speicher get _speicher => apiVon(context).speicher;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _laden());
    // Der Hintergrund-Dienst schreibt seinen Stand: ab und zu neu anzeigen
    _anzeige = Timer.periodic(const Duration(seconds: 10), (_) async {
      await _speicher.neuLaden();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _anzeige?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Zurück aus den Android-Einstellungen: Berechtigung neu prüfen
    if (state == AppLifecycleState.resumed) _laden();
  }

  Future<void> _laden() async {
    await _speicher.neuLaden();
    final recht = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(
            androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true)));
    var alben = <AssetPathEntity>[];
    if (recht.hasAccess) {
      alben = await PhotoManager.getAssetPathList(type: RequestType.common, hasAll: false);
      for (final a in alben) {
        _anzahl[a.id] = await a.assetCountAsync;
      }
      // Kamera zuerst, dann nach Grösse
      alben.sort((x, y) {
        final kx = _istKamera(x), ky = _istKamera(y);
        if (kx != ky) return kx ? -1 : 1;
        return (_anzahl[y.id] ?? 0).compareTo(_anzahl[x.id] ?? 0);
      });
    }
    if (!mounted) return;
    setState(() {
      _recht = recht.hasAccess;
      _alben = alben;
      _e = _speicher.backup;
    });
  }

  static bool _istKamera(AssetPathEntity a) => a.name.toLowerCase() == 'camera' || a.name.toLowerCase() == 'kamera';

  Future<void> _berechtigen() async {
    final r = await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
            androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true)));
    if (!r.hasAccess) await PhotoManager.openSetting();
    await _laden();
  }

  Future<void> _speichern() async {
    // «Wann sichern» wird unter «Mehr» eingestellt: diese Regeln frisch übernehmen
    final frisch = _speicher.backup;
    _e!
      ..fotos = frisch.fotos
      ..videos = frisch.videos
      ..nurZuZeiten = frisch.nurZuZeiten
      ..zeiten = frisch.zeiten;
    await _speicher.backupSpeichern(_e!);
    setState(() {});
  }

  Future<void> _einschalten(bool an) async {
    final e = _e!;
    if (an && !_recht) {
      await _berechtigen();
      if (!_recht) return;
    }
    // Beim ersten Einschalten die Kamera vorwählen
    if (an && !e.alben.values.any((a) => a.aktiv)) {
      for (final a in _alben.where(_istKamera)) {
        e.alben[a.id] = AlbumWahl(aktiv: true);
      }
    }
    e.aktiv = an;
    await _speichern();
    await hintergrundEinrichten(an);
    if (an) _jetzt();
  }

  Future<void> _jetzt() async {
    if (_laeuft) return;
    setState(() => _laeuft = true);
    try {
      final meldung = await BackupDienst(apiVon(context)).laufen(
        manuell: true,
        fortschritt: (f) {
          if (mounted) setState(() => _fortschritt = f);
        },
      );
      if (mounted && meldung.isNotEmpty) melden(context, meldung);
    } catch (f) {
      if (mounted) melden(context, tr('Backup fehlgeschlagen: {fehler}', {'fehler': f}));
    } finally {
      if (mounted) {
        setState(() {
          _laeuft = false;
          _fortschritt = null;
        });
      }
    }
  }

  Future<void> _albumEinstellen(AssetPathEntity album) async {
    final e = _e!;
    final w = e.alben.putIfAbsent(album.id, () => AlbumWahl());
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, neuZeichnen) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(albumName(album), style: Theme.of(c).textTheme.titleLarge),
            ),
            SwitchListTile(
              title: Text(tr('Dieses Album sichern')),
              value: w.aktiv,
              onChanged: (v) {
                w.aktiv = v;
                neuZeichnen(() {});
                _speichern();
              },
            ),
            ListTile(
              title: Text(tr('Ziel auf dem NAS')),
              subtitle: Text(_zielText(w)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final z = await ordnerWaehlen(c, titel: tr('Ziel für {album}', {'album': albumName(album)}));
                if (z == null) return;
                w
                  ..zielId = z.id
                  ..zielName = z.name;
                neuZeichnen(() {});
                _speichern();
              },
            ),
            if (w.zielId != null)
              ListTile(
                leading: const Icon(Icons.restart_alt),
                title: Text(tr('Zurück zum Standard ({ziel})', {'ziel': _standardZiel})),
                onTap: () {
                  w
                    ..zielId = null
                    ..zielName = null;
                  neuZeichnen(() {});
                  _speichern();
                },
              ),
            SwitchListTile(
              title: Text(tr('Nach Jahr und Monat ordnen')),
              subtitle: Text(tr('z. B. …/2026/12')),
              value: w.nachMonat,
              onChanged: (v) {
                w.nachMonat = v;
                neuZeichnen(() {});
                _speichern();
              },
            ),
            const SizedBox(height: 12),
          ]),
        ),
      ),
    );
  }

  /// Standardziel des Backups. «Handy» ist der echte Ordnername auf dem NAS und bleibt deutsch.
  static String get _standardZiel => 'Backup › ${tr('dein Ordner')}';

  String _zielText(AlbumWahl w) {
    final basis = w.zielId == null ? _standardZiel : (w.zielName ?? tr('Gewählter Ordner'));
    return w.nachMonat ? tr('{ziel} › Jahr › Monat', {'ziel': basis}) : basis;
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final t = Theme.of(context);
    final stand = _speicher.backupStand;
    final f = _fortschritt;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Backup'))),
      body: e == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _laden,
              child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Icon(e.aktiv ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                              color: e.aktiv ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(e.aktiv ? tr('Automatisches Backup ist an') : tr('Automatisches Backup ist aus'),
                                style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                          ),
                          Switch(value: e.aktiv, onChanged: _einschalten),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                          e.aktiv
                              ? tr('Neue Fotos aus den gewählten Alben landen etwa alle 15 Minuten auf dem NAS, auch wenn die App zu ist. Was du auf dem Handy löschst, bleibt auf dem NAS.')
                              : tr('Schalte das Backup ein, damit neue Fotos von selbst auf dem NAS landen.'),
                          style: TextStyle(color: t.colorScheme.onSurfaceVariant),
                        ),
                        if (stand.zeit != null) ...[
                          const Divider(height: 24),
                          Text(tr('Zuletzt: {zeit}', {'zeit': _zeitText(stand.zeit!)}), style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(stand.meldung),
                          const SizedBox(height: 2),
                          Text('${tr('{n} gesichert', {'n': stand.gesichert})}${stand.offen > 0 ? ' · ${tr('{n} noch offen', {'n': stand.offen})}' : ''}',
                              style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
                        ],
                        if (f != null && f.gesamt > 0) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(value: f.erledigt / f.gesamt),
                          const SizedBox(height: 6),
                          Text('${tr('{i} von {n}', {'i': f.erledigt, 'n': f.gesamt})}${f.datei.isEmpty ? '' : ' · ${f.datei}'}',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _laeuft || !_recht ? null : _jetzt,
                          icon: _laeuft
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.backup_outlined),
                          label: Text(_laeuft ? tr('Sichert …') : tr('Jetzt sichern')),
                        ),
                      ]),
                    ),
                  ),
                ),
                if (!_recht)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Card(
                      child: ListTile(
                        leading: const Icon(Icons.lock_outline),
                        title: Text(tr('Zugriff auf Fotos erlauben')),
                        subtitle: Text(tr('Pictscher braucht Zugriff auf deine Fotos und Videos, um sie zu sichern.')),
                        onTap: _berechtigen,
                      ),
                    ),
                  ),
                if (_recht) ...[
                  _Titel(tr('Alben')),
                  for (final a in _alben)
                    CheckboxListTile(
                      value: e.alben[a.id]?.aktiv ?? false,
                      onChanged: (v) {
                        e.alben.putIfAbsent(a.id, () => AlbumWahl()).aktiv = v ?? false;
                        _speichern();
                      },
                      title: Text(albumName(a)),
                      subtitle: Text(
                          '${_dateien(_anzahl[a.id] ?? 0)}${(e.alben[a.id]?.aktiv ?? false) ? ' → ${_zielText(e.alben[a.id]!)}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      secondary: IconButton(
                          tooltip: tr('Ziel und Ordnung'), icon: const Icon(Icons.tune), onPressed: () => _albumEinstellen(a)),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                ],
              ]),
            ),
    );
  }

  static String _zeitText(DateTime z) {
    final d = DateTime.now().difference(z);
    if (d.inMinutes < 1) return tr('gerade eben');
    if (d.inMinutes < 60) return tr('vor {n} Min.', {'n': d.inMinutes});
    if (d.inHours < 24) return tr('vor {n} Std.', {'n': d.inHours});
    return datumText(z);
  }

  static String _dateien(int n) => n == 1 ? tr('1 Datei') : tr('{n} Dateien', {'n': n});
}

class _Titel extends StatelessWidget {
  const _Titel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w600,
                )),
      );
}

class _RegelZeile extends StatelessWidget {
  const _RegelZeile({required this.titel, required this.regel, required this.geaendert});
  final String titel;
  final Regel regel;
  final VoidCallback geaendert;

  static String _text(Wann w) => switch (w) {
        Wann.immer => tr('Immer'),
        Wann.laden => tr('Beim Laden'),
        Wann.nie => tr('Nie'),
      };

  Widget _wahl(String label, Wann wert, ValueChanged<Wann> setzen) => Expanded(
        child: DropdownButtonFormField<Wann>(
          initialValue: wert,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [for (final w in Wann.values) DropdownMenuItem(value: w, child: Text(_text(w)))],
          onChanged: (w) {
            if (w == null) return;
            setzen(w);
            geaendert();
          },
        ),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titel, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(children: [
            _wahl(tr('WLAN'), regel.wlan, (w) => regel.wlan = w),
            const SizedBox(width: 12),
            _wahl(tr('Mobile Daten'), regel.mobil, (w) => regel.mobil = w),
          ]),
        ]),
      );
}

/// Platz freigeben: entfernt vom Handy nur, was nachweislich auf dem NAS liegt.
/// Jede Datei wird geprüft (gleicher Fingerabdruck wie auf dem Server), nicht nur das Backup-Gedächtnis.
Future<void> platzFreigeben(BuildContext context) async {
  final api = apiVon(context);
  final stand = ValueNotifier<String>(tr('Suche gesicherte Fotos …'));
  var abbrechen = false;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: Text(tr('Platz freigeben')),
      content: Row(children: [
        const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
        const SizedBox(width: 16),
        Expanded(child: ValueListenableBuilder(valueListenable: stand, builder: (_, s, _) => Text(s))),
      ]),
      actions: [
        TextButton(
            onPressed: () {
              abbrechen = true;
              Navigator.pop(c);
            },
            child: Text(tr('Abbrechen'))),
      ],
    ),
  ));
  final sicher = <AssetEntity>[];
  var bytes = 0;
  String? fehler;
  try {
    if (api.basis == null && await api.verbindungFinden() == null) {
      throw ApiFehler(tr('Das NAS ist gerade nicht erreichbar. Platz freigeben geht nur, wenn Pictscher nachsehen kann.'));
    }
    final kandidaten = <AssetEntity>[];
    for (final id in await Speicher.gesichertLesen()) {
      final a = await AssetEntity.fromId(id);
      if (a != null) kandidaten.add(a);
    }
    // In Paketen: Fingerabdruck berechnen, dann den Server fragen
    for (var i = 0; i < kandidaten.length && !abbrechen; i += 100) {
      final paket = <String, ({AssetEntity a, int bytes})>{};
      for (final a in kandidaten.skip(i).take(100)) {
        if (abbrechen) break;
        stand.value = tr('Prüfe {i} von {n} …', {'i': math.min(kandidaten.length, i + paket.length + 1), 'n': kandidaten.length});
        final d = await handyAbdruck(a);
        if (d != null) paket[d.abdruck] = (a: a, bytes: d.bytes);
      }
      if (paket.isEmpty || abbrechen) continue;
      final vorhanden = await api.abdrueckePruefen(paket.keys.toList());
      for (final abdruck in vorhanden.keys) {
        final p = paket[abdruck];
        if (p == null) continue;
        sicher.add(p.a);
        bytes += p.bytes;
      }
    }
  } on ApiFehler catch (f) {
    fehler = f.meldung;
  } catch (f) {
    fehler = tr('Das Prüfen hat nicht geklappt: {fehler}', {'fehler': f});
  }
  if (!context.mounted) return;
  if (abbrechen) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (fehler != null) {
    melden(context, fehler);
    return;
  }
  if (sicher.isEmpty) {
    melden(context, tr('Auf dem Handy liegen keine Fotos, die schon sicher auf dem NAS sind.'));
    return;
  }
  final ok = await bestaetigen(context,
      titel: tr('Platz freigeben?'),
      text: sicher.length == 1
          ? tr('Ein Foto ({groesse}) liegt sicher auf dem NAS. Es wird vom Handy entfernt und bleibt auf dem NAS. Android fragt gleich noch einmal nach; ab Android 11 lässt es sich 30 Tage lang aus dem Papierkorb des Handys zurückholen.',
              {'groesse': _groesse(bytes)})
          : tr('{n} Fotos und Videos ({groesse}) liegen sicher auf dem NAS. Sie werden vom Handy entfernt und bleiben auf dem NAS. Android fragt gleich noch einmal nach; ab Android 11 lassen sie sich 30 Tage lang aus dem Papierkorb des Handys zurückholen.',
              {'n': sicher.length, 'groesse': _groesse(bytes)}),
      knopf: tr('Vom Handy entfernen'));
  if (!ok) return;
  final weg = await handyLoeschen(sicher);
  await Speicher.gesichertVergessen(weg);
  if (context.mounted) melden(context, tr('{n} vom Handy entfernt.', {'n': weg.length}));
}

String _groesse(int bytes) {
  if (bytes >= 1 << 30) return tr('{n} GB', {'n': (bytes / (1 << 30)).toStringAsFixed(1)});
  if (bytes >= 1 << 20) return tr('{n} MB', {'n': (bytes / (1 << 20)).round()});
  return tr('{n} KB', {'n': (bytes / 1024).round()});
}

/// «Mehr › Wann sichern»: wann das Backup über WLAN und mobile Daten laufen darf, und zu welchen Zeiten.
class WannSichernSeite extends StatefulWidget {
  const WannSichernSeite({super.key});

  @override
  State<WannSichernSeite> createState() => _WannSichernSeiteState();
}

class _WannSichernSeiteState extends State<WannSichernSeite> {
  BackupEinstellungen? _e;

  Speicher get _speicher => apiVon(context).speicher;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _speicher.neuLaden();
      if (mounted) setState(() => _e = _speicher.backup);
    });
  }

  /// Nur die Regeln ändern, den Rest (Alben, ein/aus) frisch lassen.
  Future<void> _speichern() async {
    final frisch = _speicher.backup
      ..fotos = _e!.fotos
      ..videos = _e!.videos
      ..nurZuZeiten = _e!.nurZuZeiten
      ..zeiten = _e!.zeiten;
    await _speicher.backupSpeichern(frisch);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Wann sichern'))),
      body: e == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(top: 8, bottom: 32), children: [
              _RegelZeile(titel: tr('Fotos'), regel: e.fotos, geaendert: _speichern),
              _RegelZeile(titel: tr('Videos'), regel: e.videos, geaendert: _speichern),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(tr('«Beim Laden»: nur wenn das Handy am Ladekabel hängt. So schonst du Akku und Datenvolumen.'),
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
              const SizedBox(height: 16),
              const Divider(),
              ..._zeiten(e, t),
            ]),
    );
  }

  // ── Backup-Zeiten ──

  static String tageText(Set<int> tage) {
    if (tage.length == 7) return tr('Jeden Tag');
    if (tage.isEmpty) return tr('Kein Tag gewählt');
    if (tage.length == 5 && tage.containsAll([1, 2, 3, 4, 5])) return tr('Montag bis Freitag');
    if (tage.length == 2 && tage.containsAll([6, 7])) return tr('Am Wochenende');
    return (tage.toList()..sort()).map(wochentagKurz).join(', ');
  }

  static String fensterText(Zeitfenster z) {
    final zeit = '${uhrzeit(z.von)} – ${uhrzeit(z.bis)}';
    return z.bis <= z.von ? tr('{zeit} (über Nacht)', {'zeit': zeit}) : zeit;
  }

  List<Widget> _zeiten(BackupEinstellungen e, ThemeData t) {
    final leise = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    final jetzt = DateTime.now();
    return [
      SwitchListTile(
        title: Text(tr('Nur zu bestimmten Zeiten')),
        subtitle: Text(e.nurZuZeiten
            ? (e.zeitErlaubt(jetzt) ? tr('Gerade ist Backup-Zeit.') : wartetText(e, jetzt))
            : tr('Aus: Pictscher sichert jederzeit, etwa alle 15 Minuten.')),
        value: e.nurZuZeiten,
        onChanged: (an) {
          e.nurZuZeiten = an;
          // Beim ersten Einschalten ein sinnvolles Fenster vorschlagen: nachts
          if (an && e.zeiten.isEmpty) e.zeiten.add(Zeitfenster());
          _speichern();
        },
      ),
      if (e.nurZuZeiten) ...[
        for (final (i, z) in e.zeiten.indexed)
          ListTile(
            leading: const Icon(Icons.schedule),
            title: Text(fensterText(z)),
            subtitle: Text(tageText(z.tage)),
            onTap: () => _fensterBearbeiten(e, z),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: tr('Zeit entfernen'),
              onPressed: () {
                e.zeiten.removeAt(i);
                _speichern();
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(tr('Zeit hinzufügen')),
              onPressed: () async {
                final z = Zeitfenster(von: 12 * 60, bis: 13 * 60);
                e.zeiten.add(z);
                await _speichern();
                if (mounted) await _fensterBearbeiten(e, z);
              },
            ),
          ),
        ),
        if (e.zeiten.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(tr('Keine Zeit eingetragen: Pictscher sichert jederzeit.'), style: leise),
          ),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
            tr('«Jetzt sichern» auf der Backup-Seite geht immer. In den Backup-Zeiten startet Android das Backup etwa alle 15 Minuten; im Stromsparmodus kann es etwas später werden. Was in einem Fenster nicht fertig wird, kommt im nächsten.'),
            style: leise),
      ),
    ];
  }

  Future<void> _fensterBearbeiten(BackupEinstellungen e, Zeitfenster z) async {
    Future<int?> waehlen(BuildContext c, int minuten) async {
      final zeit = await showTimePicker(
        context: c,
        initialTime: TimeOfDay(hour: minuten ~/ 60, minute: minuten % 60),
        builder: (c, kind) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: kind!),
      );
      return zeit == null ? null : zeit.hour * 60 + zeit.minute;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, neuZeichnen) {
          void geaendert() {
            neuZeichnen(() {});
            _speichern();
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('Backup-Zeit'), style: Theme.of(c).textTheme.titleLarge),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final m = await waehlen(c, z.von);
                        if (m == null) return;
                        z.von = m;
                        geaendert();
                      },
                      child: Text(tr('Von {zeit}', {'zeit': uhrzeit(z.von)})),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final m = await waehlen(c, z.bis);
                        if (m == null) return;
                        z.bis = m;
                        geaendert();
                      },
                      child: Text(tr('Bis {zeit}', {'zeit': uhrzeit(z.bis)})),
                    ),
                  ),
                ]),
                if (z.bis <= z.von)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        z.bis == z.von
                            ? tr('Gleiche Zeit: das Backup darf den ganzen Tag laufen.')
                            : tr('Endet am nächsten Morgen.'),
                        style: Theme.of(c).textTheme.bodySmall),
                  ),
                const SizedBox(height: 16),
                Text(tr('An diesen Tagen')),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var tag = 1; tag <= 7; tag++)
                    FilterChip(
                      label: Text(wochentagKurz(tag)),
                      selected: z.tage.contains(tag),
                      onSelected: (an) {
                        an ? z.tage.add(tag) : z.tage.remove(tag);
                        geaendert();
                      },
                    ),
                ]),
                const SizedBox(height: 8),
                Text(tageText(z.tage), style: Theme.of(c).textTheme.bodySmall),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('Fertig'))),
              ]),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }
}
