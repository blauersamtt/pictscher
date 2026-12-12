// Kacheln selbst anordnen: lange drücken und ziehen. Die Reihenfolge bleibt auf diesem Gerät.
// Am Fernseher mit der Fernbedienung: Menütaste (oder lange OK), dann OK zum Anheben,
// mit den Pfeilen verschieben, OK zum Ablegen.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sprache.dart';

/// Sortiert [elemente] nach der gespeicherten Reihenfolge; Neues kommt ans Ende, in der bisherigen Reihenfolge.
List<T> nachReihenfolge<T>(List<T> elemente, List<String> reihenfolge, String Function(T) schluessel) {
  final rang = {for (var i = 0; i < reihenfolge.length; i++) reihenfolge[i]: i};
  final bekannt = elemente.where((e) => rang.containsKey(schluessel(e))).toList()
    ..sort((a, b) => rang[schluessel(a)]!.compareTo(rang[schluessel(b)]!));
  return [...bekannt, ...elemente.where((e) => !rang.containsKey(schluessel(e)))];
}

/// Verschiebt das Element an [von] nach [nach] (Indizes in der Liste vor dem Verschieben).
List<T> verschoben<T>(List<T> liste, int von, int nach) {
  final neu = [...liste];
  final e = neu.removeAt(von);
  neu.insert(nach.clamp(0, neu.length), e);
  return neu;
}

class AnordnungsRaster<T> extends StatefulWidget {
  const AnordnungsRaster({
    super.key,
    required this.name,
    required this.elemente,
    required this.schluessel,
    required this.kachel,
    required this.onTap,
    required this.maxBreite,
    this.seitenverhaeltnis = 1,
    this.abstand = 12,
    this.entfernen,
  });

  /// Unter diesem Namen merkt sich das Gerät die Reihenfolge.
  final String name;
  final List<T> elemente;
  final String Function(T) schluessel;
  final Widget Function(BuildContext context, T element) kachel;
  final void Function(T element) onTap;
  final double maxBreite, seitenverhaeltnis, abstand;

  /// Wenn gesetzt: Beim Anordnen erscheint auf jeder Kachel ein Knopf zum Entfernen.
  final Future<void> Function(T element)? entfernen;

  @override
  State<AnordnungsRaster<T>> createState() => _AnordnungsRasterState<T>();
}

class _AnordnungsRasterState<T> extends State<AnordnungsRaster<T>> {
  List<String> _reihenfolge = const [];
  bool _anordnen = false;

  /// Mit der Fernbedienung «angehobene» Kachel, die mit den Pfeiltasten wandert.
  String? _angehoben;
  int _spalten = 1;
  final Map<String, FocusNode> _fokus = {};

  String get _speicherName => 'reihenfolge_${widget.name}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _reihenfolge = p.getStringList(_speicherName) ?? const []);
    });
  }

  @override
  void dispose() {
    for (final f in _fokus.values) {
      f.dispose();
    }
    super.dispose();
  }

  List<T> get _sortiert => nachReihenfolge(widget.elemente, _reihenfolge, widget.schluessel);

  Future<void> _speichern(List<T> liste) async {
    final r = liste.map(widget.schluessel).toList();
    setState(() => _reihenfolge = r);
    await (await SharedPreferences.getInstance()).setStringList(_speicherName, r);
  }

  void _starten([String? schluessel]) {
    HapticFeedback.mediumImpact();
    setState(() {
      _anordnen = true;
      _angehoben = schluessel;
    });
  }

  void _beenden() {
    setState(() {
      _anordnen = false;
      _angehoben = null;
    });
    _speichern(_sortiert);
  }

  /// Fernbedienung und Tastatur.
  KeyEventResult _taste(String s, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.contextMenu) {
      _anordnen ? _beenden() : _starten(s);
      return KeyEventResult.handled;
    }
    if (!_anordnen) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.gameButtonA) {
      setState(() => _angehoben = _angehoben == s ? null : s);
      if (_angehoben == null) _speichern(_sortiert);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
      _beenden();
      return KeyEventResult.handled;
    }
    if (_angehoben != s) return KeyEventResult.ignored;
    final schritt = switch (k) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowUp => -_spalten,
      LogicalKeyboardKey.arrowDown => _spalten,
      _ => 0,
    };
    if (schritt == 0) return KeyEventResult.ignored;
    final liste = _sortiert;
    final von = liste.indexWhere((x) => widget.schluessel(x) == s);
    final nach = (von + schritt).clamp(0, liste.length - 1);
    if (nach != von) {
      _speichern(verschoben(liste, von, nach));
      WidgetsBinding.instance.addPostFrameCallback((_) => _fokus[s]?.requestFocus());
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final liste = _sortiert;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AnimatedSize(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
        child: !_anordnen
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: t.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                    child: Row(children: [
                      const Icon(Icons.open_with_rounded, size: 20),
                      const SizedBox(width: 10),
                      Expanded(child: Text(tr('Zum Verschieben ziehen. Mit der Fernbedienung: OK, dann Pfeiltasten.'))),
                      FilledButton.tonal(onPressed: _beenden, child: Text(tr('Fertig'))),
                    ]),
                  ),
                ),
              ),
      ),
      LayoutBuilder(builder: (context, c) {
        _spalten = ((c.maxWidth + widget.abstand) / (widget.maxBreite + widget.abstand)).ceil().clamp(1, 99);
        final breite = (c.maxWidth - (_spalten - 1) * widget.abstand) / _spalten;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: widget.maxBreite,
            mainAxisSpacing: widget.abstand,
            crossAxisSpacing: widget.abstand,
            childAspectRatio: widget.seitenverhaeltnis,
          ),
          itemCount: liste.length,
          itemBuilder: (context, i) => _kachel(context, liste[i], breite),
        );
      }),
    ]);
  }

  Widget _kachel(BuildContext context, T e, double breite) {
    final t = Theme.of(context);
    final s = widget.schluessel(e);
    final fokus = _fokus.putIfAbsent(s, FocusNode.new);
    final angehoben = _angehoben == s;
    final inhalt = widget.kachel(context, e);
    final ruhig = MediaQuery.disableAnimationsOf(context);

    final kachel = AnimatedScale(
      scale: angehoben ? 1.06 : (_anordnen ? 0.95 : 1),
      duration: ruhig ? Duration.zero : const Duration(milliseconds: 160),
      child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
        inhalt,
        if (angehoben)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: t.colorScheme.primary, width: 3),
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
        if (_anordnen && widget.entfernen != null)
          Positioned(
            top: -6,
            left: -6,
            child: Material(
              color: t.colorScheme.error,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => widget.entfernen!(e),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.remove_rounded, size: 18, color: t.colorScheme.onError, semanticLabel: tr('Entfernen')),
                ),
              ),
            ),
          ),
      ]),
    );

    final bedienbar = Focus(
      focusNode: fokus,
      onKeyEvent: (_, k) => _taste(s, k),
      child: Builder(builder: (context) {
        final hatFokus = Focus.of(context).hasFocus;
        return GestureDetector(
          onTap: _anordnen ? null : () => widget.onTap(e),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              boxShadow: hatFokus ? [BoxShadow(color: t.colorScheme.primary, spreadRadius: 3)] : null,
            ),
            child: kachel,
          ),
        );
      }),
    );

    final ziehbar = LongPressDraggable<String>(
      data: s,
      // Im Anordnen-Modus fast sofort ziehen, sonst erst nach langem Drücken
      delay: _anordnen ? const Duration(milliseconds: 120) : const Duration(milliseconds: 500),
      hapticFeedbackOnStart: true,
      onDragStarted: () {
        if (!_anordnen) _starten();
      },
      onDragEnd: (_) => _speichern(_sortiert),
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: breite,
          height: breite / widget.seitenverhaeltnis,
          child: Transform.scale(scale: 1.06, child: Opacity(opacity: 0.92, child: inhalt)),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.25, child: inhalt),
      child: bedienbar,
    );

    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != s,
      onMove: (d) {
        // Während des Ziehens laufend Platz machen
        final aktuell = _sortiert;
        final von = aktuell.indexWhere((x) => widget.schluessel(x) == d.data);
        final nach = aktuell.indexWhere((x) => widget.schluessel(x) == s);
        if (von >= 0 && nach >= 0 && von != nach) {
          setState(() => _reihenfolge = verschoben(aktuell, von, nach).map(widget.schluessel).toList());
        }
      },
      builder: (context, _, _) => ziehbar,
    );
  }
}
