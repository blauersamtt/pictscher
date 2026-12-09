// Backup-Einstellungen: ein/aus, Alben und Ziele, Regeln für WLAN und mobile Daten, Speicher freigeben.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../api.dart';
import '../backup/dienst.dart';
import '../galerie/handy.dart';
import '../galerie/handy_alben.dart';
import '../speicher.dart';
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
      if (mounted) melden(context, 'Backup fehlgeschlagen: $f');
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
              title: const Text('Dieses Album sichern'),
              value: w.aktiv,
              onChanged: (v) {
                w.aktiv = v;
                neuZeichnen(() {});
                _speichern();
              },
            ),
            ListTile(
              title: const Text('Ziel auf dem NAS'),
              subtitle: Text(_zielText(w)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final z = await ordnerWaehlen(c, titel: 'Ziel für ${albumName(album)}');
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
                title: const Text('Zurück zum Standard (Meine Fotos › Handy)'),
                onTap: () {
                  w
                    ..zielId = null
                    ..zielName = null;
                  neuZeichnen(() {});
                  _speichern();
                },
              ),
            SwitchListTile(
              title: const Text('Nach Jahr und Monat ordnen'),
              subtitle: const Text('z. B. …/2026/12'),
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

  String _zielText(AlbumWahl w) {
    final basis = w.zielId == null ? 'Meine Fotos › Handy' : (w.zielName ?? 'Gewählter Ordner');
    return w.nachMonat ? '$basis › Jahr › Monat' : basis;
  }

  /// Platz freigeben: entfernt vom Handy nur, was nachweislich auf dem NAS liegt.
  /// Jede Datei wird geprüft (gleicher Fingerabdruck wie auf dem Server), nicht nur das Backup-Gedächtnis.
  Future<void> _speicherFreigeben() async {
    final api = apiVon(context);
    final stand = ValueNotifier<String>('Suche gesicherte Fotos …');
    var abbrechen = false;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Platz freigeben'),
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
              child: const Text('Abbrechen')),
        ],
      ),
    ));
    final sicher = <AssetEntity>[];
    var bytes = 0;
    String? fehler;
    try {
      if (api.basis == null && await api.verbindungFinden() == null) {
        throw ApiFehler('Das NAS ist gerade nicht erreichbar. Platz freigeben geht nur, wenn Pictscher nachsehen kann.');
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
          stand.value = 'Prüfe ${math.min(kandidaten.length, i + paket.length + 1)} von ${kandidaten.length} …';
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
      fehler = 'Das Prüfen hat nicht geklappt: $f';
    }
    if (!mounted) return;
    if (abbrechen) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (fehler != null) {
      melden(context, fehler);
      return;
    }
    if (sicher.isEmpty) {
      melden(context, 'Auf dem Handy liegen keine Fotos, die schon sicher auf dem NAS sind.');
      return;
    }
    final ok = await bestaetigen(context,
        titel: 'Platz freigeben?',
        text: '${sicher.length == 1 ? 'Ein Foto' : '${sicher.length} Fotos und Videos'} (${_groesse(bytes)}) ${sicher.length == 1 ? 'liegt' : 'liegen'} sicher auf dem NAS. '
            'Sie werden vom Handy entfernt und bleiben auf dem NAS. Android fragt gleich noch einmal nach; '
            'ab Android 11 lassen sie sich 30 Tage lang aus dem Papierkorb des Handys zurückholen.',
        knopf: 'Vom Handy entfernen');
    if (!ok) return;
    final weg = await handyLoeschen(sicher);
    await Speicher.gesichertVergessen(weg);
    if (mounted) melden(context, '${weg.length} vom Handy entfernt.');
    _laden();
  }

  static String _groesse(int bytes) {
    if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
    if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
    return '${(bytes / 1024).round()} KB';
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final t = Theme.of(context);
    final stand = _speicher.backupStand;
    final f = _fortschritt;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup')),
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
                            child: Text(e.aktiv ? 'Automatisches Backup ist an' : 'Automatisches Backup ist aus',
                                style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                          ),
                          Switch(value: e.aktiv, onChanged: _einschalten),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                          e.aktiv
                              ? 'Neue Fotos aus den gewählten Alben landen etwa alle 15 Minuten auf dem NAS, auch wenn die App zu ist. Was du auf dem Handy löschst, bleibt auf dem NAS.'
                              : 'Schalte das Backup ein, damit neue Fotos von selbst auf dem NAS landen.',
                          style: TextStyle(color: t.colorScheme.onSurfaceVariant),
                        ),
                        if (stand.zeit != null) ...[
                          const Divider(height: 24),
                          Text('Zuletzt: ${_zeitText(stand.zeit!)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(stand.meldung),
                          const SizedBox(height: 2),
                          Text('${stand.gesichert} gesichert${stand.offen > 0 ? ' · ${stand.offen} noch offen' : ''}',
                              style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
                        ],
                        if (f != null && f.gesamt > 0) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(value: f.erledigt / f.gesamt),
                          const SizedBox(height: 6),
                          Text('${f.erledigt} von ${f.gesamt}${f.datei.isEmpty ? '' : ' · ${f.datei}'}',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _laeuft || !_recht ? null : _jetzt,
                          icon: _laeuft
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.backup_outlined),
                          label: Text(_laeuft ? 'Sichert …' : 'Jetzt sichern'),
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
                        title: const Text('Zugriff auf Fotos erlauben'),
                        subtitle: const Text('Pictscher braucht Zugriff auf deine Fotos und Videos, um sie zu sichern.'),
                        onTap: _berechtigen,
                      ),
                    ),
                  ),
                if (_recht) ...[
                  _Titel('Alben'),
                  for (final a in _alben)
                    CheckboxListTile(
                      value: e.alben[a.id]?.aktiv ?? false,
                      onChanged: (v) {
                        e.alben.putIfAbsent(a.id, () => AlbumWahl()).aktiv = v ?? false;
                        _speichern();
                      },
                      title: Text(albumName(a)),
                      subtitle: Text(
                          '${_anzahl[a.id] ?? 0} Dateien${(e.alben[a.id]?.aktiv ?? false) ? ' → ${_zielText(e.alben[a.id]!)}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      secondary: IconButton(
                          tooltip: 'Ziel und Ordnung', icon: const Icon(Icons.tune), onPressed: () => _albumEinstellen(a)),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  _Titel('Wann sichern'),
                  _RegelZeile(titel: 'Fotos', regel: e.fotos, geaendert: _speichern),
                  _RegelZeile(titel: 'Videos', regel: e.videos, geaendert: _speichern),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Text('«Beim Laden»: nur wenn das Handy am Ladekabel hängt. So schonst du Akku und Datenvolumen.',
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ),
                  _Titel('Speicher'),
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('Platz freigeben'),
                    subtitle: const Text('Entfernt Fotos vom Handy, die nachweislich sicher auf dem NAS liegen.'),
                    onTap: _speicherFreigeben,
                  ),
                ],
              ]),
            ),
    );
  }

  static String _zeitText(DateTime z) {
    final d = DateTime.now().difference(z);
    if (d.inMinutes < 1) return 'gerade eben';
    if (d.inMinutes < 60) return 'vor ${d.inMinutes} Min.';
    if (d.inHours < 24) return 'vor ${d.inHours} Std.';
    return datumText(z);
  }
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

  static const _texte = {Wann.immer: 'Immer', Wann.laden: 'Beim Laden', Wann.nie: 'Nie'};

  Widget _wahl(String label, Wann wert, ValueChanged<Wann> setzen) => Expanded(
        child: DropdownButtonFormField<Wann>(
          initialValue: wert,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [for (final w in Wann.values) DropdownMenuItem(value: w, child: Text(_texte[w]!))],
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
            _wahl('WLAN', regel.wlan, (w) => regel.wlan = w),
            const SizedBox(width: 12),
            _wahl('Mobile Daten', regel.mobil, (w) => regel.mobil = w),
          ]),
        ]),
      );
}
