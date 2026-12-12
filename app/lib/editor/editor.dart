// Bildbearbeitung: dunkle Seite mit dem Bild oben, darunter die Optionen des aktiven Werkzeugs und
// eine Pillenleiste mit sechs Werkzeugen (Anpassen, Zuschneiden, Filter, Rahmen, Zeichnen, Text).
// Die Vorschau rechnet mit einer Farbmatrix; das fertige Bild entsteht in voller Grösse im Hintergrund.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../sprache.dart';
import 'ansicht.dart';
import 'bausteine.dart';
import 'ebenen.dart';
import 'farbmatrix.dart';
import 'geometrie.dart';
import 'modell.dart';
import 'rendern.dart';

/// Öffnet den Editor im Vollbild. Gibt das bearbeitete Bild als JPEG (Qualität 92) zurück,
/// oder null, wenn abgebrochen wurde.
Future<Uint8List?> bildBearbeiten(BuildContext context, Uint8List original) {
  final ruhig = MediaQuery.of(context).disableAnimations;
  return Navigator.of(context).push<Uint8List>(
    PageRouteBuilder<Uint8List>(
      fullscreenDialog: true,
      opaque: true,
      transitionDuration: ruhig ? Duration.zero : const Duration(milliseconds: 220),
      reverseTransitionDuration: ruhig ? Duration.zero : const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => EditorSeite(original: original),
      transitionsBuilder: (_, anim, _, kind) => FadeTransition(opacity: anim, child: kind),
    ),
  );
}

enum _ZuschnittWahl { drehen, verhaeltnis }

class EditorSeite extends StatefulWidget {
  const EditorSeite({super.key, required this.original});
  final Uint8List original;

  @override
  State<EditorSeite> createState() => _EditorSeiteState();
}

class _EditorSeiteState extends State<EditorSeite> {
  ui.Image? _bild; // Vorschau, höchstens 2048 Pixel lang, richtig ausgerichtet
  ui.Image? _mini; // für die Filterleiste
  ui.Image? _mosaik; // grob verkleinert, für die Vorschau von «Verpixeln»
  int _mosaikBreite = -1;
  Size _vollGroesse = Size.zero; // Original in Pixeln, richtig ausgerichtet
  bool _ladeFehler = false;

  late final Verlauf _verlauf = Verlauf(const Bearbeitung());
  Bearbeitung _b = const Bearbeitung();
  Bearbeitung? _vorZiehen;

  Werkzeug _werkzeug = Werkzeug.anpassen;
  Anpassung _anpassung = Anpassung.belichtung;
  _ZuschnittWahl _zWahl = _ZuschnittWahl.drehen;
  bool _filterRegler = false;
  Pinsel _pinsel = Pinsel.stift;
  Color _farbe = editorPalette[2];
  double _breite = 0.3;
  bool _palette = false;
  Strich? _entwurf;
  int? _text;
  bool _vergleichen = false;
  bool _speichert = false;

  // Zuschnitt und Text ziehen
  Ecke? _ecke;
  bool _schieben = false;
  Offset _startPunkt = Offset.zero;
  TextEbene? _startText;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  @override
  void dispose() {
    _bild?.dispose();
    _mini?.dispose();
    _mosaik?.dispose();
    super.dispose();
  }

  Future<void> _laden() async {
    try {
      final puffer = await ui.ImmutableBuffer.fromUint8List(widget.original);
      var lang = 0;
      var kurz = 0;
      final codec = await ui.instantiateImageCodecWithSize(
        puffer,
        getTargetSize: (w, h) {
          lang = math.max(w, h);
          kurz = math.min(w, h);
          final k = math.min(1.0, 2048 / lang);
          return ui.TargetImageSize(width: math.max(1, (w * k).round()), height: math.max(1, (h * k).round()));
        },
      );
      final bild = (await codec.getNextFrame()).image;
      codec.dispose();
      final mini = await _verkleinern(bild, 160);
      if (!mounted) {
        bild.dispose();
        mini.dispose();
        return;
      }
      setState(() {
        _bild = bild;
        _mini = mini;
        // Die lange Seite bleibt bei jeder Ausrichtung lang
        _vollGroesse = bild.width >= bild.height
            ? Size(lang.toDouble(), kurz.toDouble())
            : Size(kurz.toDouble(), lang.toDouble());
      });
    } catch (_) {
      if (mounted) setState(() => _ladeFehler = true);
    }
  }

  /// [bild] verkleinert, die lange Seite [lang] Pixel.
  static Future<ui.Image> _verkleinern(ui.Image bild, int lang, {FilterQuality qualitaet = FilterQuality.medium}) {
    final k = lang / math.max(bild.width, bild.height);
    final w = math.max(1, (bild.width * k).round()), h = math.max(1, (bild.height * k).round());
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(
      bild,
      Rect.fromLTWH(0, 0, bild.width.toDouble(), bild.height.toDouble()),
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..filterQuality = qualitaet,
    );
    return rec.endRecording().toImage(w, h);
  }

  Size get _bildGroesse => Size(_bild!.width.toDouble(), _bild!.height.toDouble());

  /// Grob verkleinertes Bild, damit «Verpixeln» in der Vorschau die Steine zeigt.
  Future<void> _mosaikPruefen() async {
    final bild = _bild;
    if (bild == null) return;
    final braucht = _b.striche.any((s) => s.art == Pinsel.verpixeln) || _entwurf?.art == Pinsel.verpixeln;
    if (!braucht) return;
    final g = _b.geometrie;
    final a = arbeitsGroesse(_bildGroesse, g.vierteldrehungen);
    final p = Size(g.zuschnitt.width * a.width, g.zuschnitt.height * a.height);
    final zoom = zoomFuerDrehung(g.zuschnitt, a.width / a.height, g.winkel);
    final stein = mosaikStein(p) / zoom; // in Pixeln des Vorschaubilds
    final lang = math.max(2, (math.max(bild.width, bild.height) / stein).round());
    if (lang == _mosaikBreite) return;
    _mosaikBreite = lang;
    final neu = await _verkleinern(bild, lang, qualitaet: FilterQuality.low);
    if (!mounted || lang != _mosaikBreite) {
      neu.dispose();
      return;
    }
    setState(() {
      _mosaik?.dispose();
      _mosaik = neu;
    });
  }

  // ---------- Stand ändern ----------

  void _setzen(Bearbeitung neu, {bool merken = true}) {
    setState(() {
      _b = neu;
      if (merken) _verlauf.merken(neu);
      if (_text != null && _text! >= neu.texte.length) _text = null;
    });
    _mosaikPruefen();
  }

  void _ziehStart() => _vorZiehen = _b;

  void _ziehEnde() {
    if (_vorZiehen != null && !identical(_vorZiehen, _b)) _verlauf.merken(_b);
    _vorZiehen = null;
    setState(() {}); // Rückgängig-Knopf
  }

  void _zurueck() {
    if (!_verlauf.kannZurueck) return;
    _setzen(_verlauf.zurueck(), merken: false);
  }

  void _vor() {
    if (!_verlauf.kannVor) return;
    _setzen(_verlauf.vor(), merken: false);
  }

  void _werkzeugWaehlen(Werkzeug w) => setState(() {
        _werkzeug = w;
        _palette = false;
        _filterRegler = false;
        if (w != Werkzeug.text) _text = null;
      });

  // ---------- Abbrechen und Speichern ----------

  Future<void> _abbrechen() async {
    if (_speichert) return;
    if (_b.unveraendert) {
      Navigator.of(context).pop();
      return;
    }
    final verwerfen = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Änderungen verwerfen?')),
        content: Text(tr('Die Bearbeitung geht verloren.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Weiter bearbeiten'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Verwerfen'))),
        ],
      ),
    );
    if (verwerfen == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _speichern() async {
    if (_speichert || _bild == null || _b.unveraendert) return;
    setState(() => _speichert = true);
    try {
      final jpeg = await endbildErstellen(widget.original, _b, _vollGroesse);
      if (mounted) Navigator.of(context).pop(jpeg);
    } catch (_) {
      if (!mounted) return;
      setState(() => _speichert = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Das Bild liess sich nicht speichern.'))));
    }
  }

  // ---------- Aufbau ----------

  @override
  Widget build(BuildContext context) {
    final thema = Theme.of(context);
    final dunkel = thema.copyWith(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: EditorFarben.grund,
      colorScheme: const ColorScheme.dark(
        primary: EditorFarben.akzent,
        onPrimary: EditorFarben.aufAkzent,
        surface: EditorFarben.flaeche,
        onSurface: EditorFarben.text,
        onSurfaceVariant: EditorFarben.leise,
        surfaceContainerHigh: EditorFarben.flaeche2,
        outline: EditorFarben.linie,
      ),
      dialogTheme: const DialogThemeData(backgroundColor: EditorFarben.flaeche),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: EditorFarben.text)),
      iconTheme: const IconThemeData(color: EditorFarben.text),
    );
    return Theme(
      data: dunkel,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: EditorFarben.grund,
        ),
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (geschafft, _) {
            if (!geschafft) _abbrechen();
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _zurueck,
              const SingleActivator(LogicalKeyboardKey.keyY, control: true): _vor,
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): _vor,
            },
            child: Scaffold(
              backgroundColor: EditorFarben.grund,
              body: SafeArea(
                child: Stack(
                  children: [
                    Positioned.fill(child: _inhalt()),
                    if (_speichert) _speichernAnzeige(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _speichernAnzeige() => Positioned.fill(
        child: ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(tr('Bild wird gespeichert …'), style: const TextStyle(color: EditorFarben.text)),
              ],
            ),
          ),
        ),
      );

  Widget _inhalt() {
    return LayoutBuilder(builder: (context, grenzen) {
      final quer = grenzen.maxWidth > grenzen.maxHeight && grenzen.maxHeight < 700;
      final kopf = _kopf();
      if (_ladeFehler) {
        return Column(children: [
          kopf,
          Expanded(
            child: Center(
              child: Text(tr('Das Bild lässt sich nicht öffnen.'), style: const TextStyle(color: EditorFarben.leise)),
            ),
          ),
        ]);
      }
      if (_bild == null) {
        return Column(children: [kopf, const Expanded(child: Center(child: CircularProgressIndicator()))]);
      }
      final bild = Semantics(
        image: true,
        label: tr('Bild'),
        child: LayoutBuilder(builder: (_, g) => _bildBereich(g.biggest)),
      );
      if (quer) {
        return Column(children: [
          kopf,
          Expanded(
            child: Row(children: [
              Expanded(child: bild),
              SizedBox(
                width: 380,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [_steuerung(), const SizedBox(height: 8)],
                ),
              ),
            ]),
          ),
        ]);
      }
      return Column(children: [kopf, Expanded(child: bild), _steuerung(), const SizedBox(height: 10)]);
    });
  }

  Widget _kopf() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      child: FocusTraversalGroup(
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _speichert ? null : _abbrechen,
                  child: Text(tr('Abbrechen'), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
            IconButton(
              tooltip: tr('Rückgängig'),
              onPressed: _verlauf.kannZurueck ? _zurueck : null,
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              tooltip: tr('Wiederholen'),
              onPressed: _verlauf.kannVor ? _vor : null,
              icon: const Icon(Icons.redo_rounded),
            ),
            _HalteKnopf(
              bezeichnung: tr('Vergleichen'),
              aktiv: _vergleichen,
              onWechsel: (v) => setState(() => _vergleichen = v),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: const StadiumBorder(),
                  backgroundColor: EditorFarben.akzent,
                  foregroundColor: EditorFarben.aufAkzent,
                ),
                onPressed: _bild == null || _b.unveraendert || _speichert ? null : _speichern,
                child: Text(tr('Speichern'), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Bild und Gesten ----------

  AnsichtLayout _layout(Size platz) =>
      layoutBerechnen(platz, _bildGroesse, _b, zuschneiden: _werkzeug == Werkzeug.zuschneiden);

  Widget _bildBereich(Size platz) {
    final maler = CustomPaint(
      size: platz,
      painter: BildMaler(
        bild: _bild!,
        mosaik: _mosaik,
        bearbeitung: _b,
        zuschneiden: _werkzeug == Werkzeug.zuschneiden && !_vergleichen,
        entwurf: _entwurf,
        gewaehlterText: _werkzeug == Werkzeug.text ? _text : null,
        vergleichen: _vergleichen,
      ),
    );
    final Widget gesten = switch (_werkzeug) {
      Werkzeug.zuschneiden => GestureDetector(
          onPanStart: (d) => _zuschnittStart(platz, d.localPosition),
          onPanUpdate: (d) => _zuschnittZiehen(platz, d.delta),
          onPanEnd: (_) => _ziehEnde(),
          onPanCancel: _ziehEnde,
          child: maler,
        ),
      Werkzeug.zeichnen => GestureDetector(
          onPanStart: (d) => _zeichnenStart(platz, d.localPosition),
          onPanUpdate: (d) => _zeichnenWeiter(platz, d.localPosition),
          onPanEnd: (_) => _zeichnenEnde(),
          onPanCancel: _zeichnenEnde,
          child: maler,
        ),
      Werkzeug.text => GestureDetector(
          onTapUp: (d) => setState(() => _text = _textBei(platz, d.localPosition)),
          onDoubleTap: () {
            if (_text != null) _textBearbeiten(_text!);
          },
          onScaleStart: (d) => _textZiehStart(platz, d.localFocalPoint),
          onScaleUpdate: (d) => _textZiehen(platz, d),
          onScaleEnd: (_) {
            if (_startText != null) _ziehEnde();
            _startText = null;
          },
          child: maler,
        ),
      _ => GestureDetector(
          onLongPressStart: (_) => setState(() => _vergleichen = true),
          onLongPressEnd: (_) => setState(() => _vergleichen = false),
          onLongPressCancel: () => setState(() => _vergleichen = false),
          child: maler,
        ),
    };
    return RepaintBoundary(child: ClipRect(child: gesten));
  }

  void _zuschnittStart(Size platz, Offset p) {
    final z = _layout(platz).bild;
    _ecke = null;
    _schieben = false;
    const greif = 36.0;
    for (final (ecke, punkt) in [
      (Ecke.obenLinks, z.topLeft),
      (Ecke.obenRechts, z.topRight),
      (Ecke.untenLinks, z.bottomLeft),
      (Ecke.untenRechts, z.bottomRight),
    ]) {
      if ((p - punkt).distance < greif) _ecke = ecke;
    }
    if (_ecke == null) _schieben = z.contains(p);
    if (_ecke != null || _schieben) _ziehStart();
  }

  void _zuschnittZiehen(Size platz, Offset delta) {
    if (_ecke == null && !_schieben) return;
    final l = _layout(platz);
    final g = _b.geometrie;
    final a = arbeitsGroesse(_bildGroesse, g.vierteldrehungen);
    final d = Offset(delta.dx / l.arbeit.width, delta.dy / l.arbeit.height);
    final neu = _ecke != null
        ? eckeZiehen(g.zuschnitt, _ecke!, d, verhaeltnis: g.verhaeltnis, seiten: a.width / a.height)
        : verschieben(g.zuschnitt, d);
    _setzen(_b.copyWith(geometrie: g.copyWith(zuschnitt: neu)), merken: false);
  }

  double get _strichBreite => 0.004 + _breite * _breite * 0.07;

  void _zeichnenStart(Size platz, Offset p) {
    final q = _layout(platz).anteil(p);
    setState(() => _entwurf = Strich(
          art: _pinsel,
          farbe: _farbe,
          breite: _strichBreite,
          punkte: istForm(_pinsel) ? [q, q] : [q],
        ));
    _mosaikPruefen();
  }

  void _zeichnenWeiter(Size platz, Offset p) {
    final e = _entwurf;
    if (e == null) return;
    final q = _layout(platz).anteil(p);
    if (istForm(e.art)) {
      setState(() => _entwurf = e.mitPunkten([e.punkte.first, q]));
    } else if ((q - e.punkte.last).distance > 0.002) {
      setState(() => _entwurf = e.mitPunkten([...e.punkte, q]));
    }
  }

  void _zeichnenEnde() {
    final e = _entwurf;
    if (e == null) return;
    _entwurf = null;
    final leer = istForm(e.art) && (e.punkte.first - e.punkte.last).distance < 0.005;
    if (leer) {
      setState(() {});
      return;
    }
    _setzen(_b.copyWith(striche: [..._b.striche, e]));
  }

  int? _textBei(Size platz, Offset p) {
    final bild = _layout(platz).bild;
    for (var i = _b.texte.length - 1; i >= 0; i--) {
      if (textRechteck(_b.texte[i], bild).inflate(10).contains(p)) return i;
    }
    return null;
  }

  void _textZiehStart(Size platz, Offset p) {
    final i = _textBei(platz, p) ?? _text;
    if (i == null) return;
    setState(() => _text = i);
    _startText = _b.texte[i];
    _startPunkt = p;
    _ziehStart();
  }

  void _textZiehen(Size platz, ScaleUpdateDetails d) {
    final start = _startText;
    final i = _text;
    if (start == null || i == null || i >= _b.texte.length) return;
    final bild = _layout(platz).bild;
    final weg = d.localFocalPoint - _startPunkt;
    final neu = start.copyWith(
      mitte: Offset(
        (start.mitte.dx + weg.dx / bild.width).clamp(0.0, 1.0),
        (start.mitte.dy + weg.dy / bild.height).clamp(0.0, 1.0),
      ),
      groesse: (start.groesse * d.scale).clamp(0.02, 0.5),
    );
    _textErsetzen(i, neu, merken: false);
  }

  void _textErsetzen(int i, TextEbene neu, {bool merken = true}) {
    final texte = [..._b.texte];
    texte[i] = neu;
    _setzen(_b.copyWith(texte: texte), merken: merken);
  }

  Future<String?> _textFragen(String start) {
    final feld = TextEditingController(text: start);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(start.isEmpty ? tr('Text hinzufügen') : tr('Text bearbeiten')),
        content: TextField(
          controller: feld,
          autofocus: true,
          maxLines: 4,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: tr('Dein Text')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Abbrechen'))),
          FilledButton(onPressed: () => Navigator.pop(c, feld.text.trim()), child: Text(tr('Fertig'))),
        ],
      ),
    ).whenComplete(feld.dispose);
  }

  Future<void> _textHinzufuegen() async {
    final t = await _textFragen('');
    if (t == null || t.isEmpty || !mounted) return;
    _setzen(_b.copyWith(texte: [..._b.texte, TextEbene(text: t, farbe: _farbe)]));
    setState(() => _text = _b.texte.length - 1);
  }

  Future<void> _textBearbeiten(int i) async {
    final t = await _textFragen(_b.texte[i].text);
    if (t == null || !mounted || i >= _b.texte.length) return;
    if (t.isEmpty) {
      _textLoeschen(i);
    } else {
      _textErsetzen(i, _b.texte[i].copyWith(text: t));
    }
  }

  void _textLoeschen(int i) {
    setState(() => _text = null);
    _setzen(_b.copyWith(texte: [..._b.texte]..removeAt(i)));
  }

  // ---------- Steuerung unten ----------

  Widget _steuerung() {
    final kopfzeile = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _titel(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: EditorFarben.leise, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: _b.veraendert(_werkzeug)
                ? () {
                    setState(() => _text = null);
                    _setzen(_b.zuruecksetzen(_werkzeug));
                  }
                : null,
            child: Text(tr('Zurücksetzen')),
          ),
        ],
      ),
    );
    return FocusTraversalGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          kopfzeile,
          SizedBox(
            height: 76,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: AnimatedSwitcher(duration: editorDauer(context, 150), child: _oben()),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(height: 100, child: _optionen()),
          const SizedBox(height: 8),
          Werkzeugleiste(aktiv: _werkzeug, onWahl: _werkzeugWaehlen),
        ],
      ),
    );
  }

  String _titel() => switch (_werkzeug) {
        Werkzeug.anpassen => '${werkzeugName(_werkzeug)} · ${anpassungName(_anpassung)}',
        Werkzeug.zuschneiden => _zWahl == _ZuschnittWahl.drehen
            ? '${werkzeugName(_werkzeug)} · ${tr('Drehen')}'
            : '${werkzeugName(_werkzeug)} · ${tr('Seitenverhältnis')}',
        Werkzeug.filter => '${werkzeugName(_werkzeug)} · ${filterName(_b.filter)}',
        Werkzeug.rahmen => '${werkzeugName(_werkzeug)} · ${rahmenName(_b.rahmen)}',
        Werkzeug.zeichnen => '${werkzeugName(_werkzeug)} · ${pinselName(_pinsel)}',
        Werkzeug.text => werkzeugName(_werkzeug),
      };

  /// Der obere Teil: Regler, Farben oder Seitenverhältnisse.
  Widget _oben() {
    switch (_werkzeug) {
      case Werkzeug.anpassen:
        final a = _anpassung;
        return Skala(
          key: ValueKey(a),
          bezeichnung: anpassungName(a),
          wert: _b.wert(a),
          minimum: a.minimum,
          maximum: a.maximum,
          onStart: _ziehStart,
          onEnde: _ziehEnde,
          onChanged: (v) => _setzen(_b.mitWert(a, v), merken: false),
        );
      case Werkzeug.zuschneiden:
        if (_zWahl == _ZuschnittWahl.verhaeltnis) return _verhaeltnisLeiste();
        return Skala(
          key: const ValueKey('winkel'),
          bezeichnung: tr('Drehen'),
          wert: _b.geometrie.winkel,
          minimum: -45,
          maximum: 45,
          einheit: '°',
          onStart: _ziehStart,
          onEnde: _ziehEnde,
          onChanged: (v) => _setzen(_b.copyWith(geometrie: _b.geometrie.copyWith(winkel: v)), merken: false),
        );
      case Werkzeug.filter:
        if (_filterRegler && _b.filter != Filter.ohne) {
          return Skala(
            key: const ValueKey('filter'),
            bezeichnung: tr('Stärke'),
            wert: (_b.filterStaerke * 100).roundToDouble(),
            minimum: 0,
            maximum: 100,
            grundWert: 100,
            mitVorzeichen: false,
            onStart: _ziehStart,
            onEnde: _ziehEnde,
            onChanged: (v) => _setzen(_b.copyWith(filterStaerke: v / 100), merken: false),
          );
        }
        return Center(
          key: const ValueKey('filterhinweis'),
          child: Text(
            _b.filter == Filter.ohne ? tr('Wähle einen Look.') : tr('Nochmals tippen für die Stärke.'),
            style: const TextStyle(color: EditorFarben.leise, fontSize: 13),
          ),
        );
      case Werkzeug.rahmen:
        return const SizedBox.shrink();
      case Werkzeug.zeichnen:
        if (_palette) return _farbLeiste(_farbe, (f) => setState(() => _farbe = f));
        return Center(
          key: const ValueKey('keil'),
          child: KeilRegler(
            bezeichnung: tr('Strichbreite'),
            wert: _breite,
            farbe: _pinsel == Pinsel.verpixeln ? EditorFarben.leise : _farbe,
            onChanged: (v) => setState(() => _breite = v),
          ),
        );
      case Werkzeug.text:
        final i = _text;
        if (i == null || i >= _b.texte.length) {
          return Center(
            key: const ValueKey('texthinweis'),
            child: Text(
              _b.texte.isEmpty ? tr('Füge einen Text hinzu.') : tr('Tippe auf einen Text, um ihn zu ändern.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: EditorFarben.leise, fontSize: 13),
            ),
          );
        }
        return _farbLeiste(_b.texte[i].farbe, (f) {
          _farbe = f;
          _textErsetzen(i, _b.texte[i].copyWith(farbe: f));
        });
    }
  }

  Widget _farbLeiste(Color aktiv, ValueChanged<Color> wahl) => ListView(
        key: const ValueKey('farben'),
        scrollDirection: Axis.horizontal,
        children: [
          for (final f in editorPalette)
            Center(
              child: FarbPunkt(
                farbe: f,
                gewaehlt: f == aktiv,
                bezeichnung: tr('Farbe'),
                onTap: () => wahl(f),
              ),
            ),
        ],
      );

  Widget _verhaeltnisLeiste() {
    final g = _b.geometrie;
    return ListView(
      key: const ValueKey('verhaeltnis'),
      scrollDirection: Axis.horizontal,
      children: [
        for (final s in Seitenverhaeltnis.values)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _Pille(
                text: verhaeltnisName(s),
                aktiv: g.wahl == s,
                onTap: () => _verhaeltnisWaehlen(s),
              ),
            ),
          ),
      ],
    );
  }

  void _verhaeltnisWaehlen(Seitenverhaeltnis s) {
    final g = _b.geometrie;
    final a = arbeitsGroesse(_bildGroesse, g.vierteldrehungen);
    final seiten = a.width / a.height;
    final wert = verhaeltnisWert(s, seiten);
    _setzen(_b.copyWith(
      geometrie: g.copyWith(
        wahl: s,
        verhaeltnis: () => wert,
        zuschnitt: wert == null ? g.zuschnitt : verhaeltnisAnwenden(g.zuschnitt, wert, seiten),
      ),
    ));
  }

  /// Die Reihe runder Knöpfe des aktiven Werkzeugs.
  Widget _optionen() {
    final List<Widget> knoepfe;
    switch (_werkzeug) {
      case Werkzeug.anpassen:
        knoepfe = [
          for (final a in Anpassung.values)
            RundKnopf(
              beschriftung: anpassungName(a),
              symbol: _anpassungSymbol(a),
              aktiv: a == _anpassung,
              markiert: _b.wert(a) != 0,
              onTap: () => setState(() => _anpassung = a),
            ),
        ];
      case Werkzeug.zuschneiden:
        final g = _b.geometrie;
        knoepfe = [
          RundKnopf(
            beschriftung: tr('Drehen'),
            symbol: Icons.straighten_rounded,
            aktiv: _zWahl == _ZuschnittWahl.drehen,
            markiert: g.winkel != 0,
            onTap: () => setState(() => _zWahl = _ZuschnittWahl.drehen),
          ),
          RundKnopf(
            beschriftung: tr('Spiegeln'),
            symbol: Icons.flip_rounded,
            markiert: g.gespiegelt,
            onTap: () => _setzen(_b.copyWith(geometrie: spiegeln(g))),
          ),
          RundKnopf(
            beschriftung: tr('90° drehen'),
            symbol: Icons.rotate_90_degrees_cw_outlined,
            markiert: g.vierteldrehungen != 0,
            onTap: () => _setzen(_b.copyWith(geometrie: vierteldrehen(g))),
          ),
          RundKnopf(
            beschriftung: tr('Seitenverhältnis'),
            symbol: Icons.aspect_ratio_rounded,
            aktiv: _zWahl == _ZuschnittWahl.verhaeltnis,
            markiert: g.wahl != Seitenverhaeltnis.frei,
            onTap: () => setState(() => _zWahl = _ZuschnittWahl.verhaeltnis),
          ),
        ];
      case Werkzeug.filter:
        return _filterLeiste();
      case Werkzeug.rahmen:
        knoepfe = [
          for (final r in Rahmen.values)
            RundKnopf(
              beschriftung: rahmenName(r),
              inhalt: RahmenSymbol(r, farbe: r == _b.rahmen ? EditorFarben.aufAkzent : EditorFarben.text),
              aktiv: r == _b.rahmen,
              breite: 76,
              onTap: () => _setzen(_b.copyWith(rahmen: r)),
            ),
        ];
      case Werkzeug.zeichnen:
        knoepfe = [
          RundKnopf(
            beschriftung: tr('Farbe'),
            inhalt: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: _farbe,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white54),
              ),
            ),
            aktiv: _palette,
            onTap: () => setState(() => _palette = !_palette),
          ),
          for (final p in Pinsel.values)
            RundKnopf(
              beschriftung: pinselName(p),
              symbol: _pinselSymbol(p),
              aktiv: p == _pinsel,
              onTap: () => setState(() {
                _pinsel = p;
                _palette = false;
              }),
            ),
        ];
      case Werkzeug.text:
        final i = _text;
        final t = i != null && i < _b.texte.length ? _b.texte[i] : null;
        knoepfe = [
          RundKnopf(beschriftung: tr('Hinzufügen'), symbol: Icons.add_rounded, onTap: _textHinzufuegen),
          if (t != null) ...[
            RundKnopf(beschriftung: tr('Bearbeiten'), symbol: Icons.edit_outlined, onTap: () => _textBearbeiten(i!)),
            RundKnopf(
              beschriftung: tr('Hintergrund'),
              symbol: Icons.rectangle_rounded,
              aktiv: t.hintergrund,
              onTap: () => _textErsetzen(i!, t.copyWith(hintergrund: !t.hintergrund)),
            ),
            RundKnopf(beschriftung: tr('Löschen'), symbol: Icons.delete_outline_rounded, onTap: () => _textLoeschen(i!)),
          ],
        ];
    }
    return Center(
      child: ListView(
        shrinkWrap: true,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: knoepfe,
      ),
    );
  }

  Widget _filterLeiste() {
    final mini = _mini;
    final g = _b.geometrie;
    final anpassung = anpassungsMatrix(_b.werte);
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      children: [
        for (final f in Filter.values)
          SizedBox(
            width: 72,
            child: Semantics(
              button: true,
              selected: f == _b.filter,
              label: filterName(f),
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                focusColor: EditorFarben.akzent.withValues(alpha: 0.25),
                onTap: () {
                  if (f == _b.filter) {
                    setState(() => _filterRegler = f != Filter.ohne && !_filterRegler);
                  } else {
                    setState(() => _filterRegler = false);
                    _setzen(_b.copyWith(filter: f, filterStaerke: 1));
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: editorDauer(context, 150),
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: f == _b.filter ? EditorFarben.akzent : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: mini == null
                              ? const SizedBox(width: 56, height: 56)
                              : Transform.flip(
                                  flipX: g.gespiegelt,
                                  child: RotatedBox(
                                    quarterTurns: g.vierteldrehungen,
                                    child: FilterVorschau(
                                      bild: mini,
                                      matrix: verketten(filterMatrix(f, 1), anpassung),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        filterName(f),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: f == _b.filter ? EditorFarben.text : EditorFarben.leise,
                          fontWeight: f == _b.filter ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static IconData _anpassungSymbol(Anpassung a) => switch (a) {
        Anpassung.belichtung => Icons.exposure_rounded,
        Anpassung.kontrast => Icons.contrast_rounded,
        Anpassung.helligkeit => Icons.brightness_6_outlined,
        Anpassung.saettigung => Icons.water_drop_outlined,
        Anpassung.lichter => Icons.wb_sunny_outlined,
        Anpassung.schatten => Icons.nights_stay_outlined,
        Anpassung.waerme => Icons.thermostat_rounded,
        Anpassung.toenung => Icons.palette_outlined,
        Anpassung.schaerfen => Icons.change_history_rounded,
        Anpassung.weisspunkt => Icons.radio_button_unchecked_rounded,
        Anpassung.schwarzpunkt => Icons.circle,
        Anpassung.vignette => Icons.vignette_outlined,
      };

  static IconData _pinselSymbol(Pinsel p) => switch (p) {
        Pinsel.stift => Icons.edit_rounded,
        Pinsel.marker => Icons.border_color_outlined,
        Pinsel.verpixeln => Icons.grid_on_rounded,
        Pinsel.rechteck => Icons.crop_square_rounded,
        Pinsel.kreis => Icons.circle_outlined,
        Pinsel.pfeil => Icons.north_east_rounded,
        Pinsel.linie => Icons.horizontal_rule_rounded,
      };
}

/// Ein Knopf, der wirkt, solange er gedrückt ist (Vergleichen). Mit der Fernbedienung: OK halten.
class _HalteKnopf extends StatefulWidget {
  const _HalteKnopf({required this.bezeichnung, required this.aktiv, required this.onWechsel});
  final String bezeichnung;
  final bool aktiv;
  final ValueChanged<bool> onWechsel;

  @override
  State<_HalteKnopf> createState() => _HalteKnopfState();
}

class _HalteKnopfState extends State<_HalteKnopf> {
  bool _fokus = false;

  static final _tasten = {LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.space};

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.bezeichnung,
      child: Semantics(
        button: true,
        label: widget.bezeichnung,
        child: Focus(
          onFocusChange: (f) => setState(() => _fokus = f),
          onKeyEvent: (_, e) {
            if (!_tasten.contains(e.logicalKey)) return KeyEventResult.ignored;
            if (e is KeyDownEvent) widget.onWechsel(true);
            if (e is KeyUpEvent) widget.onWechsel(false);
            return KeyEventResult.handled;
          },
          child: GestureDetector(
            onTapDown: (_) => widget.onWechsel(true),
            onTapUp: (_) => widget.onWechsel(false),
            onTapCancel: () => widget.onWechsel(false),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.aktiv
                    ? EditorFarben.text
                    : (_fokus ? EditorFarben.akzent.withValues(alpha: 0.25) : Colors.transparent),
              ),
              child: Icon(
                Icons.compare_rounded,
                color: widget.aktiv ? EditorFarben.aufAkzent : EditorFarben.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Kleine Pille für die Seitenverhältnisse.
class _Pille extends StatelessWidget {
  const _Pille({required this.text, required this.aktiv, required this.onTap});
  final String text;
  final bool aktiv;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: aktiv,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        focusColor: EditorFarben.akzent.withValues(alpha: 0.3),
        child: AnimatedContainer(
          duration: editorDauer(context, 140),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(
            shape: StadiumBorder(side: BorderSide(color: aktiv ? EditorFarben.text : EditorFarben.linie)),
            color: aktiv ? EditorFarben.text : EditorFarben.flaeche,
          ),
          child: Text(
            text,
            style: TextStyle(
              color: aktiv ? EditorFarben.aufAkzent : EditorFarben.text,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}
