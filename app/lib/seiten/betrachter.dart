// Grosser Betrachter: wischen, zoomen, Videos abspielen, Favorit setzen, teilen, löschen.
// Zeigt Fotos vom NAS, vom Handy und Dateien, die eine andere App geöffnet hat.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'package:photo_manager/photo_manager.dart';

import '../api.dart';
import '../editor/editor.dart';
import '../editor/exif.dart';
import '../galerie/eintrag.dart';
import '../galerie/handy.dart';
import '../modelle.dart';
import '../speicher.dart';
import '../sprache.dart';
import '../ui.dart';

class Betrachter extends StatefulWidget {
  const Betrachter({
    super.key,
    required this.eintraege,
    required this.start,
    this.nachladen,
    this.geaendert,
  });

  /// Dieselbe Liste wie in der Ansicht dahinter: wächst mit, wenn [nachladen] mehr holt.
  final List<Eintrag> eintraege;
  final int start;
  final Future<void> Function()? nachladen;

  /// Etwas wurde gelöscht oder gesichert: die Ansicht dahinter neu zeichnen.
  final VoidCallback? geaendert;

  @override
  State<Betrachter> createState() => _BetrachterState();
}

class _BetrachterState extends State<Betrachter> {
  late final PageController _seiten = PageController(initialPage: widget.start);
  late int _index = widget.start;
  bool _leisten = true;
  bool _gezoomt = false;

  /// Finger auf dem Bildschirm. Ab zwei wird gezoomt, dann darf das Wischen zum nächsten Foto nicht dazwischenfunken.
  int _finger = 0;

  void _fingerZaehlen(int delta) {
    final vorher = _finger >= 2;
    _finger = (_finger + delta).clamp(0, 10);
    if ((_finger >= 2) != vorher) setState(() {});
  }
  final _fokus = FocusNode(debugLabel: 'Betrachter');

  // Diashow: alle paar Sekunden weiter, Videos laufen ganz durch; der Bildschirm bleibt an.
  static const _diaSekunden = 6;
  bool _dia = false;
  Timer? _diaUhr;

  void _diaStarten() {
    setState(() {
      _dia = true;
      _leisten = false;
    });
    WakelockPlus.enable();
    _diaPlanen();
  }

  void _diaBeenden() {
    _diaUhr?.cancel();
    WakelockPlus.disable();
    setState(() {
      _dia = false;
      _leisten = true;
    });
  }

  void _diaPlanen() {
    _diaUhr?.cancel();
    if (!_dia || _aktuell.istVideo) {
      return; // Videos melden sich, wenn sie fertig sind
    }
    _diaUhr = Timer(const Duration(seconds: _diaSekunden), _diaWeiter);
  }

  void _diaWeiter() {
    if (!_dia || !mounted) return;
    final naechste = _index + 1 < widget.eintraege.length ? _index + 1 : 0;
    if (naechste == 0) {
      _seiten.jumpToPage(0);
    } else {
      _seiten.animateToPage(
        naechste,
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeInOut,
      );
    }
  }

  void _blaettern(int r) {
    final ziel = _index + r;
    if (ziel < 0 || ziel >= widget.eintraege.length) return;
    _seiten.animateToPage(
      ziel,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  /// Fernbedienung und Tastatur: links/rechts blättern, OK zeigt/versteckt die Leisten (in der Diashow: Pause).
  KeyEventResult _taste(FocusNode knoten, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (!knoten.hasPrimaryFocus) {
      return KeyEventResult.ignored; // ein Knopf oben hat den Fokus
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.mediaTrackNext) {
      _blaettern(1);
    } else if (k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.mediaTrackPrevious) {
      _blaettern(-1);
    } else if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.mediaPlayPause) {
      if (_dia) {
        _diaBeenden();
      } else {
        setState(() => _leisten = !_leisten);
      }
    } else if (k == LogicalKeyboardKey.arrowUp && !_leisten) {
      setState(() => _leisten = true);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _diaUhr?.cancel();
    if (_dia) WakelockPlus.disable();
    _fokus.dispose();
    _seiten.dispose();
    super.dispose();
  }

  Eintrag get _aktuell => widget.eintraege[_index];

  Future<void> _favorit() async {
    final m = _aktuell.nas;
    if (m == null) return;
    final neu = !m.favorit;
    setState(() => m.favorit = neu);
    try {
      await apiVon(context).favoritSetzen(m.id, neu);
    } on ApiFehler catch (f) {
      setState(() => m.favorit = !neu);
      if (mounted) melden(context, f.meldung);
    }
  }

  bool _beschaeftigt = false;

  static String _ortText(Ort o) => switch (o) {
        Ort.handy => tr('nur Handy'),
        Ort.beide => tr('Handy und NAS'),
        Ort.nas => tr('NAS'),
        Ort.datei => tr('Datei'),
      };

  /// Teilt das Original: vom Handy direkt, vom NAS erst herunterladen.
  Future<void> _teilen() async {
    final e = _aktuell;
    final api = apiVon(context);
    setState(() => _beschaeftigt = true);
    try {
      File? datei = e.datei ?? await e.lokal?.originFile;
      if (datei == null && e.nas != null) {
        final r = await http.get(Uri.parse(api.originalUrl(e.nas!.id)), headers: api.kopf);
        if (r.statusCode != 200) throw ApiFehler(tr('Das Original liess sich nicht laden.'));
        final ordner = await getTemporaryDirectory();
        datei = File('${ordner.path}/${e.nas!.dateiname}');
        await datei.writeAsBytes(r.bodyBytes, flush: true);
      }
      if (datei != null) await teilen([datei]);
    } catch (f) {
      if (mounted) melden(context, f is ApiFehler ? f.meldung : tr('Teilen hat nicht geklappt.'));
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
  }

  Future<void> _aktion(String was) async {
    final e = _aktuell;
    switch (was) {
      case 'bearbeiten':
        if (!await bearbeitenMit(e.lokal!) && mounted) melden(context, tr('Keine App zum Bearbeiten gefunden.'));
      case 'sichern':
        setState(() => _beschaeftigt = true);
        try {
          await einzelnSichern(apiVon(context), e.lokal!);
          e.gesichert = true;
          if (mounted) melden(context, tr('Auf dem NAS gesichert.'));
          widget.geaendert?.call();
        } on ApiFehler catch (f) {
          if (mounted) melden(context, f.meldung);
        } finally {
          if (mounted) setState(() => _beschaeftigt = false);
        }
      case 'handy':
        // Android fragt selbst nach; ab Android 11 landet das Foto 30 Tage im Papierkorb
        final weg = await handyLoeschen([e.lokal!]);
        if (weg.isEmpty) return;
        await Speicher.gesichertVergessen(weg);
        e.lokal = null;
        e.gesichert = false;
        _entfernenWennLeer(e);
      case 'nas':
        final ja = await bestaetigen(context,
            titel: tr('Vom NAS löschen?'),
            text: e.lokal != null
                ? tr('Das Foto kommt auf dem NAS in den Papierkorb. Auf dem Handy bleibt es.')
                : tr('Das Foto kommt auf dem NAS in den Papierkorb und lässt sich dort 30 Tage lang zurückholen.'),
            knopf: tr('Löschen'));
        if (!ja || !mounted) return;
        if (!await versuchen(context, () => apiVon(context).medienLoeschen([e.nas!.id]))) return;
        e.nas = null;
        e.gesichert = false;
        _entfernenWennLeer(e);
    }
  }

  /// Eigener Editor. Danach fragt die App, ob das Original ersetzt oder eine Kopie daneben angelegt wird:
  /// auf dem Handy im selben Album, sonst im selben Ordner auf dem NAS.
  Future<void> _bearbeiten(Eintrag e) async {
    final api = apiVon(context);
    setState(() => _beschaeftigt = true);
    Uint8List? original;
    try {
      original = await e.lokal?.originBytes ?? await e.datei?.readAsBytes();
      if (original == null && e.nas != null) {
        final r = await http.get(Uri.parse(api.originalUrl(e.nas!.id)), headers: api.kopf);
        if (r.statusCode != 200) throw ApiFehler(tr('Das Original liess sich nicht laden.'));
        original = r.bodyBytes;
      }
    } catch (f) {
      if (mounted) melden(context, f is ApiFehler ? f.meldung : tr('Das Original liess sich nicht laden.'));
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
    if (original == null || !mounted) return;
    final bearbeitet = await bildBearbeiten(context, original);
    if (bearbeitet == null || !mounted) return;
    // Datum, Ort und Kamera vom Original mitnehmen, damit das Bild in der Zeitleiste am selben Platz bleibt
    final neu = exifUebernehmen(original, bearbeitet);

    final handy = e.lokal != null || e.datei != null;
    setState(() => _beschaeftigt = true);
    String wo;
    String? ordnerId;
    try {
      if (handy) {
        final pfad = (e.lokal?.relativePath ?? '').replaceAll(RegExp(r'/+$'), '');
        wo = pfad.isEmpty ? tr('Auf dem Handy') : '${tr('Handy')} › ${pfad.replaceAll('/', ' › ')}';
      } else {
        final info = await api.get('/medien/${e.nas!.id}') as Map;
        final ordner = info['ordner'] as Map;
        ordnerId = ordner['id'] as String;
        final kette = [for (final b in (ordner['brotkrumen'] as List? ?? const [])) anzeigeName((b as Map)['name'] as String)];
        wo = 'NAS › ${kette.join(' › ')}';
      }
    } catch (f) {
      if (mounted) melden(context, f is ApiFehler ? f.meldung : tr('Das Bild liess sich nicht speichern.'));
      return;
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
    if (!mounted) return;
    final wahl = await _speichernFragen(wo, handy: handy, nurDatei: e.lokal == null && e.datei != null);
    if (wahl == null || !mounted) return;
    final ersetzen = wahl == 'ersetzen';

    final basis = e.name.contains('.') ? e.name.substring(0, e.name.lastIndexOf('.')) : e.name;
    final name = ersetzen ? '$basis.jpg' : '${basis}_bearbeitet.jpg';
    setState(() => _beschaeftigt = true);
    try {
      if (handy) {
        final alt = e.lokal;
        final lat = alt?.latitude, lon = alt?.longitude;
        final mitOrt = lat != null && lon != null && (lat != 0 || lon != 0);
        Future<AssetEntity> speichern(String dateiname) async {
          final g = await PhotoManager.editor.saveImage(
            neu,
            filename: dateiname,
            title: dateiname,
            relativePath: alt?.relativePath,
            creationDate: alt?.createDateTime,
            latitude: mitOrt ? lat : null,
            longitude: mitOrt ? lon : null,
          );
          // Android liest die Datei nach dem Speichern neu ein und vergisst dabei manchmal das Datum:
          // nochmals setzen, damit das Bild in der Zeitleiste neben dem Original bleibt.
          if (alt == null) return g;
          try {
            return await PhotoManager.editor.android.updateCreationDate(entity: g, creationDate: alt.createDateTime);
          } catch (_) {
            return g;
          }
        }
        if (ersetzen && alt != null) {
          // Ab Android 11 zuerst das Original in den Papierkorb (Android fragt selbst, 30 Tage zurückholbar),
          // damit die neue Version seinen Namen bekommt. Ältere Android: erst speichern, dann löschen.
          Set<String>? weg;
          try {
            weg = (await PhotoManager.editor.android.moveToTrash([alt])).toSet();
          } catch (_) {
            weg = null;
          }
          if (weg == null) {
            final gespeichert = await speichern(name);
            weg = (await PhotoManager.editor.deleteWithIds([alt.id])).toSet();
            if (weg.isEmpty) {
              if (mounted) melden(context, tr('Das Original bleibt. Die bearbeitete Version liegt daneben: {wo}', {'wo': wo}));
            } else {
              await Speicher.gesichertVergessen(weg);
              e.lokal = gespeichert;
              e.gesichert = false;
              if (mounted) melden(context, tr('Original ersetzt: {wo}', {'wo': wo}));
            }
          } else if (weg.isEmpty) {
            // Löschen abgelehnt: dann wenigstens als Kopie behalten
            await speichern('${basis}_bearbeitet.jpg');
            if (mounted) melden(context, tr('Das Original bleibt. Die bearbeitete Version liegt daneben: {wo}', {'wo': wo}));
          } else {
            await Speicher.gesichertVergessen(weg);
            try {
              e.lokal = await speichern(name);
            } catch (_) {
              e.lokal = null;
              if (mounted) melden(context, tr('Das Bild liess sich nicht speichern. Das Original liegt im Papierkorb des Handys.'));
              _entfernenWennLeer(e);
              return;
            }
            e.gesichert = false;
            if (mounted) melden(context, tr('Original ersetzt: {wo}', {'wo': wo}));
          }
        } else {
          await speichern(name);
          if (mounted) melden(context, tr('Kopie gespeichert: {wo}', {'wo': wo}));
        }
      } else {
        final temp = File('${(await getTemporaryDirectory()).path}/$name');
        await temp.writeAsBytes(neu, flush: true);
        // Zuerst das Original in den Papierkorb, damit die neue Version seinen Namen bekommt
        if (ersetzen) await api.medienLoeschen([e.nas!.id]);
        final hoch = await api.hochladen(ordnerId!, temp, name);
        await temp.delete().catchError((_) => temp);
        if (ersetzen) {
          final id = hoch.id;
          if (id != null) {
            final j = await api.get('/medien/$id') as Map;
            e.nas = Medium.aus((j['medium'] as Map).cast<String, dynamic>());
          }
          if (mounted) melden(context, tr('Original ersetzt: {wo}', {'wo': wo}));
        } else {
          if (mounted) melden(context, tr('Kopie gespeichert: {wo}', {'wo': wo}));
        }
      }
      widget.geaendert?.call();
    } catch (f) {
      if (mounted) {
        melden(
          context,
          ersetzen && !handy
              ? tr('Das Bild liess sich nicht speichern. Das Original liegt im Papierkorb des NAS und lässt sich dort zurückholen.')
              : (f is ApiFehler ? f.meldung : tr('Das Bild liess sich nicht speichern.')),
        );
      }
    } finally {
      if (mounted) setState(() => _beschaeftigt = false);
    }
  }

  /// Nach dem Bearbeiten: Original ersetzen, Kopie anlegen oder verwerfen? Zeigt auch, wo gespeichert wird.
  Future<String?> _speichernFragen(String wo, {required bool handy, required bool nurDatei}) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: Text(tr('Wie speichern?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(handy ? Icons.phone_android : Icons.dns_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(wo, style: const TextStyle(fontWeight: FontWeight.w600))),
              ],
            ),
            const SizedBox(height: 12),
            Text(handy
                ? tr('Beim Ersetzen fragt Android, ob das Original weg darf. Es liegt danach 30 Tage im Papierkorb des Handys.')
                : tr('Beim Ersetzen kommt das Original in den Papierkorb des NAS und lässt sich dort 30 Tage lang zurückholen.')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Verwerfen'))),
          if (!nurDatei) TextButton(onPressed: () => Navigator.pop(d, 'ersetzen'), child: Text(tr('Original ersetzen'))),
          FilledButton(onPressed: () => Navigator.pop(d, 'kopie'), child: Text(tr('Als Kopie speichern'))),
        ],
      ),
    );
  }

  /// Löschen-Knopf unten. Liegt das Foto auf dem Handy und auf dem NAS, wählt man, wo es weg soll.
  Future<void> _loeschen() async {
    final e = _aktuell;
    if (e.lokal == null || e.nas == null) {
      return _aktion(e.lokal != null ? 'handy' : 'nas');
    }
    final wo = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (b) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(tr('Wo löschen?'), style: Theme.of(b).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.phone_android),
              title: Text(tr('Nur vom Handy')),
              subtitle: Text(tr('Auf dem NAS bleibt es gesichert.')),
              onTap: () => Navigator.pop(b, 'handy'),
            ),
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(tr('Nur vom NAS')),
              subtitle: Text(tr('Auf dem Handy bleibt es.')),
              onTap: () => Navigator.pop(b, 'nas'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined, color: Colors.redAccent),
              title: Text(tr('Vom Handy und vom NAS'), style: const TextStyle(color: Colors.redAccent)),
              subtitle: Text(tr('Beides kommt in den Papierkorb und lässt sich 30 Tage lang zurückholen.')),
              onTap: () => Navigator.pop(b, 'beide'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (wo == null || !mounted) return;
    if (wo != 'beide') return _aktion(wo);
    // Beide Orte: Android fragt fürs Handy selbst nach, die Auswahl oben war die Bestätigung fürs NAS
    final weg = await handyLoeschen([e.lokal!]);
    if (weg.isEmpty || !mounted) return;
    await Speicher.gesichertVergessen(weg);
    e.lokal = null;
    e.gesichert = false;
    if (!mounted) return;
    if (await versuchen(context, () => apiVon(context).medienLoeschen([e.nas!.id]))) e.nas = null;
    _entfernenWennLeer(e);
  }

  /// Ist das Foto nirgends mehr, verschwindet es aus der Liste.
  void _entfernenWennLeer(Eintrag e) {
    if (e.lokal == null && e.nas == null && e.datei == null) {
      widget.eintraege.remove(e);
      if (widget.eintraege.isEmpty) {
        widget.geaendert?.call();
        Navigator.of(context).pop();
        return;
      }
      _index = _index.clamp(0, widget.eintraege.length - 1);
    }
    widget.geaendert?.call();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final m = _aktuell;
    final zeit = m.zeit;
    return PopScope(
      // Zurück-Taste in der Diashow: erst die Diashow beenden
      canPop: !_dia,
      onPopInvokedWithResult: (hatSchon, _) {
        if (!hatSchon && _dia) _diaBeenden();
      },
      child: Focus(
        focusNode: _fokus,
        autofocus: true,
        onKeyEvent: _taste,
        child: Theme(
          data: ThemeData.dark(),
          child: Scaffold(
            backgroundColor: Colors.black,
            extendBodyBehindAppBar: true,
            appBar: _leisten
                ? AppBar(
                    backgroundColor: Colors.black45,
                    foregroundColor: Colors.white,
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          zeit == null ? m.name : datumText(zeit),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          zeit == null
                              ? tr('{i} von {n}', {'i': _index + 1, 'n': widget.eintraege.length})
                              : '${zeit.hour.toString().padLeft(2, '0')}:${zeit.minute.toString().padLeft(2, '0')} · ${m.name} · ${_ortText(m.ort)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        tooltip: tr('Diashow'),
                        icon: const Icon(Icons.slideshow_outlined),
                        onPressed: _diaStarten,
                      ),
                      if (m.nas != null)
                        IconButton(
                          tooltip: m.favorit ? tr('Kein Favorit mehr') : tr('Favorit'),
                          icon: Icon(
                            m.favorit ? Icons.favorite : Icons.favorite_border,
                          ),
                          onPressed: _favorit,
                        ),
                      PopupMenuButton<String>(
                        tooltip: tr('Mehr'),
                        onSelected: _aktion,
                        itemBuilder: (_) => [
                          if (m.lokal != null)
                            PopupMenuItem(value: 'bearbeiten', child: ListTile(leading: const Icon(Icons.edit_outlined), title: Text(tr('Bearbeiten mit …')))),
                          if (m.ort == Ort.handy)
                            PopupMenuItem(value: 'sichern', child: ListTile(leading: const Icon(Icons.backup_outlined), title: Text(tr('Jetzt aufs NAS sichern')))),
                          if (m.lokal != null)
                            PopupMenuItem(value: 'handy', child: ListTile(leading: const Icon(Icons.phone_android), title: Text(tr('Vom Handy löschen')))),
                          if (m.nas != null)
                            PopupMenuItem(value: 'nas', child: ListTile(leading: const Icon(Icons.delete_outline), title: Text(tr('Vom NAS löschen')))),
                        ],
                      ),
                    ],
                  )
                : null,
            // Wichtigste Aktionen unten in der Mitte, gut mit dem Daumen erreichbar
            extendBody: true,
            bottomNavigationBar: _leisten && !_dia
                ? _UntereLeiste(
                    knoepfe: [
                      _LeistenKnopf(
                        symbol: Icons.share_outlined,
                        text: tr('Teilen'),
                        onPressed: _beschaeftigt ? null : _teilen,
                      ),
                      if (!m.istVideo)
                        _LeistenKnopf(
                          symbol: Icons.tune_rounded,
                          text: tr('Bearbeiten'),
                          onPressed: _beschaeftigt ? null : () => _bearbeiten(m),
                        ),
                      if (m.lokal != null || m.nas != null)
                        _LeistenKnopf(
                          symbol: Icons.delete_outline,
                          text: tr('Löschen'),
                          onPressed: _beschaeftigt ? null : _loeschen,
                        ),
                    ],
                  )
                : null,
            body: Listener(
              onPointerDown: (_) => _fingerZaehlen(1),
              onPointerUp: (_) => _fingerZaehlen(-1),
              onPointerCancel: (_) => _fingerZaehlen(-1),
              child: PageView.builder(
              controller: _seiten,
              physics: _gezoomt || _finger >= 2 ? const NeverScrollableScrollPhysics() : null,
              itemCount: widget.eintraege.length,
              onPageChanged: (i) {
                setState(() {
                  _index = i;
                  _gezoomt = false;
                });
                _diaPlanen();
                if (i > widget.eintraege.length - 10) {
                  widget.nachladen?.call().then(
                    (_) => mounted ? setState(() {}) : null,
                  );
                }
              },
              itemBuilder: (context, i) {
                final x = widget.eintraege[i];
                return GestureDetector(
                  // Auch Tipper auf die schwarze Fläche neben dem Video zählen
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _dia
                      ? _diaBeenden()
                      : setState(() => _leisten = !_leisten),
                  child: x.istVideo
                      ? _Video(
                          key: ValueKey(x.schluessel),
                          eintrag: x,
                          aktiv: i == _index,
                          amEnde: i == _index && _dia ? _diaWeiter : null,
                          abstandUnten: _leisten && !_dia ? 96 : 32,
                          steuerung: _leisten && !_dia,
                          ausblenden: _dia ? null : () => setState(() => _leisten = false),
                        )
                      : _Foto(
                          key: ValueKey(x.schluessel),
                          eintrag: x,
                          gezoomt: (z) => setState(() => _gezoomt = z),
                        ),
                );
              },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Halbdurchsichtige Leiste unten mit den Knöpfen in der Mitte.
class _UntereLeiste extends StatelessWidget {
  const _UntereLeiste({required this.knoepfe});
  final List<Widget> knoepfe;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < knoepfe.length; i++) ...[
                if (i > 0) const SizedBox(width: 40),
                knoepfe[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Knopf mit Symbol und kurzer Beschriftung darunter.
class _LeistenKnopf extends StatelessWidget {
  const _LeistenKnopf({required this.symbol, required this.text, this.onPressed});
  final IconData symbol;
  final String text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final farbe = onPressed == null ? Colors.white38 : Colors.white;
    return Tooltip(
      message: text,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(symbol, color: farbe, size: 26),
              const SizedBox(height: 4),
              Text(text, style: TextStyle(color: farbe, fontSize: 12, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Foto extends StatefulWidget {
  const _Foto({super.key, required this.eintrag, required this.gezoomt});
  final Eintrag eintrag;
  final ValueChanged<bool> gezoomt;

  @override
  State<_Foto> createState() => _FotoState();
}

class _FotoState extends State<_Foto> {
  final _zoom = TransformationController();

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: () {
        final gross = _zoom.value.getMaxScaleOnAxis() > 1.01;
        _zoom.value = gross
            ? Matrix4.identity()
            : (Matrix4.identity()..scaleByDouble(2.5, 2.5, 1, 1));
        widget.gezoomt(!gross);
      },
      child: InteractiveViewer(
        transformationController: _zoom,
        maxScale: 6,
        onInteractionEnd: (_) =>
            widget.gezoomt(_zoom.value.getMaxScaleOnAxis() > 1.01),
        child: SizedBox.expand(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Erst das kleine Bild (meist schon im Zwischenspeicher), darüber das grosse
              EintragBild(eintrag: widget.eintrag, fit: BoxFit.contain),
              EintragBild(eintrag: widget.eintrag, gross: true, fit: BoxFit.contain),
            ],
          ),
        ),
      ),
    );
  }
}

class _Video extends StatefulWidget {
  const _Video({
    super.key,
    required this.eintrag,
    required this.aktiv,
    this.amEnde,
    this.abstandUnten = 32,
    this.steuerung = true,
    this.ausblenden,
  });
  final Eintrag eintrag;
  final bool aktiv;

  /// Leisten sind eingeblendet: dann auch Knopf und Zeitleiste zeigen.
  final bool steuerung;

  /// Blendet die Leisten aus, wenn das Video ein paar Sekunden läuft.
  final VoidCallback? ausblenden;

  /// Platz über der unteren Knopfleiste für die Zeitleiste des Videos.
  final double abstandUnten;

  /// Wird gerufen, wenn das Video zu Ende gespielt hat (Diashow geht dann weiter).
  final VoidCallback? amEnde;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> {
  VideoPlayerController? _spieler;
  String? _fehler;
  bool _gemeldet = false;

  bool _gestartet = false;
  bool _spielteVorher = false;
  Timer? _uhr;

  /// Läuft das Video und sind die Leisten sichtbar, nach 3 Sekunden ausblenden.
  void _ausblendenPlanen() {
    _uhr?.cancel();
    final s = _spieler;
    if (s == null || !widget.aktiv || !widget.steuerung || widget.ausblenden == null) return;
    if (!s.value.isPlaying) return;
    _uhr = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.aktiv && widget.steuerung && _spieler?.value.isPlaying == true) {
        widget.ausblenden?.call();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_gestartet) {
      _gestartet = true;
      _starten();
    }
  }

  /// Auf Android zeigt das System das Video direkt an (SurfaceView). Über die Textur von Flutter
  /// ruckelte es auf manchen Handys, weil jedes Bild zusätzlich durch die Flutter-Darstellung musste.
  static final _ansicht = Platform.isAndroid ? VideoViewType.platformView : VideoViewType.textureView;

  /// Zustand, der das Bild verändert (Laufzeit und Fortschritt zeichnen sich selbst neu).
  (bool, bool, bool, bool)? _letzterZustand;

  /// Vom Handy oder aus einer Datei direkt abspielen, sonst vom NAS streamen.
  Future<void> _starten() async {
    final e = widget.eintrag;
    final api = apiVon(context);
    VideoPlayerController s;
    try {
      final datei = e.datei ?? await e.lokal?.file;
      if (datei != null) {
        s = VideoPlayerController.file(datei, viewType: _ansicht);
      } else if (e.nas != null) {
        s = VideoPlayerController.networkUrl(Uri.parse(api.videoUrl(e.nas!.id)), httpHeaders: api.kopf, viewType: _ansicht);
      } else {
        throw StateError('keine Quelle');
      }
    } catch (_) {
      if (mounted) setState(() => _fehler = tr('Dieses Video lässt sich hier nicht abspielen.'));
      return;
    }
    if (!mounted) return;
    _spieler = s;
    s.addListener(() {
      if (!mounted) return;
      final w = s.value;
      // Nur neu zeichnen, wenn sich wirklich etwas ändert, nicht bei jeder neuen Abspielposition
      final zustand = (w.isInitialized, w.isPlaying, w.isBuffering, w.hasError);
      if (zustand != _letzterZustand) {
        _letzterZustand = zustand;
        setState(() {});
      }
      if (w.isPlaying != _spielteVorher) {
        _spielteVorher = w.isPlaying;
        _ausblendenPlanen();
      }
      if (w.isInitialized && !w.isPlaying && w.duration > Duration.zero && w.position >= w.duration && !_gemeldet) {
        _gemeldet = true;
        widget.amEnde?.call();
      }
    });
    try {
      await s.initialize();
      if (!mounted) return;
      setState(() {});
      if (widget.aktiv) s.play();
    } catch (_) {
      if (mounted) setState(() => _fehler = tr('Dieses Video lässt sich hier nicht abspielen.'));
    }
  }

  @override
  void didUpdateWidget(_Video alt) {
    super.didUpdateWidget(alt);
    if (!widget.aktiv) _spieler?.pause();
    if (widget.aktiv && !alt.aktiv) {
      _gemeldet = false;
      // In der Diashow startet das Video von selbst
      if (widget.amEnde != null && _spieler?.value.isInitialized == true) {
        _spieler!.play();
      }
    }
    if (widget.steuerung != alt.steuerung || widget.aktiv != alt.aktiv) _ausblendenPlanen();
  }

  @override
  void dispose() {
    _uhr?.cancel();
    _spieler?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _spieler;
    if (_fehler != null) {
      return Center(
        child: Text(_fehler!, style: const TextStyle(color: Colors.white70)),
      );
    }
    if (s == null || !s.value.isInitialized) {
      return Stack(
        fit: StackFit.expand,
        children: [
          EintragBild(eintrag: widget.eintrag, gross: true, fit: BoxFit.contain),
          const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    // Beim Abspielen verschwinden Knopf und Zeitleiste mit den Leisten
    final sichtbar = widget.steuerung || !s.value.isPlaying;
    return Stack(
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: s.value.aspectRatio,
            child: VideoPlayer(s),
          ),
        ),
        Positioned.fill(
          child: Center(
            child: _Einblenden(
              sichtbar: sichtbar,
              child: IconButton.filledTonal(
              iconSize: 40,
              icon: Icon(s.value.isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: () async {
                if (s.value.isPlaying) return s.pause();
                // Am Ende: von vorne beginnen statt stumm stehen zu bleiben.
                if (s.value.position >= s.value.duration) {
                  await s.seekTo(Duration.zero);
                }
                await s.play();
              },
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: widget.abstandUnten,
          child: _Einblenden(
            sichtbar: sichtbar,
            child: SafeArea(
            child: Row(
              children: [
                ValueListenableBuilder(
                  valueListenable: s,
                  builder: (_, w, _) => Text(
                    dauerText(w.position.inMilliseconds),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: VideoProgressIndicator(
                    s,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  dauerText(s.value.duration.inMilliseconds),
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Blendet sanft ein und aus; unsichtbar lässt es Tipper durch.
class _Einblenden extends StatelessWidget {
  const _Einblenden({required this.sichtbar, required this.child});
  final bool sichtbar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !sichtbar,
      child: AnimatedOpacity(
        opacity: sichtbar ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        child: child,
      ),
    );
  }
}
