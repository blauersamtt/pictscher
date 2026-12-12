// Bedienelemente des Editors: Skalenregler, Keilregler für die Strichbreite, runde Knöpfe,
// die Werkzeugleiste und kleine selbst gezeichnete Symbole.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'geometrie.dart';
import 'modell.dart';

/// Farben des Editors: immer dunkel, egal wie die App eingestellt ist.
class EditorFarben {
  static const grund = Color(0xFF07080A);
  static const flaeche = Color(0xFF16191E);
  static const flaeche2 = Color(0xFF23272E);
  static const linie = Color(0xFF3A3F47);
  static const text = Color(0xFFF2F3EF);
  static const leise = Color(0xFF8E97A3);
  static const akzent = Color(0xFFFF8A3D);
  static const aufAkzent = Color(0xFF0B0D10);
}

Duration editorDauer(BuildContext context, int ms) =>
    MediaQuery.of(context).disableAnimations ? Duration.zero : Duration(milliseconds: ms);

/// Waagrechte Skala wie ein Lineal: der Wert steht über der Mittelmarke, gezogen wird die Skala.
/// Doppeltippen setzt auf [grundWert] zurück. Mit der Fernbedienung: links/rechts ändern den Wert.
class Skala extends StatefulWidget {
  const Skala({
    super.key,
    required this.wert,
    required this.minimum,
    required this.maximum,
    required this.onChanged,
    this.onStart,
    this.onEnde,
    this.grundWert = 0,
    this.einheit = '',
    this.mitVorzeichen = true,
    this.bezeichnung = '',
  });

  final double wert, minimum, maximum, grundWert;
  final ValueChanged<double> onChanged;
  final VoidCallback? onStart, onEnde;
  final String einheit;
  final bool mitVorzeichen;
  final String bezeichnung;

  @override
  State<Skala> createState() => _SkalaState();
}

class _SkalaState extends State<Skala> {
  static const _abstand = 5.0; // Pixel je Einheit
  double _roh = 0;
  bool _fokus = false;

  void _setzen(double v) {
    final neu = v.clamp(widget.minimum, widget.maximum).roundToDouble();
    if (neu == widget.wert) return;
    // Beim Überqueren der Mitte kurz spürbar
    if ((widget.wert - widget.grundWert).sign != (neu - widget.grundWert).sign) HapticFeedback.selectionClick();
    widget.onChanged(neu);
  }

  void _schritt(double d) {
    widget.onStart?.call();
    _setzen(widget.wert + d);
    widget.onEnde?.call();
  }

  String get _text {
    final v = widget.wert.round();
    final vorzeichen = widget.mitVorzeichen && v > 0 ? '+' : '';
    return '$vorzeichen$v${widget.einheit}';
  }

  @override
  Widget build(BuildContext context) {
    final geaendert = widget.wert != widget.grundWert;
    return Semantics(
      label: widget.bezeichnung,
      value: _text,
      increasedValue: '${(widget.wert + 1).clamp(widget.minimum, widget.maximum).round()}',
      decreasedValue: '${(widget.wert - 1).clamp(widget.minimum, widget.maximum).round()}',
      onIncrease: () => _schritt(1),
      onDecrease: () => _schritt(-1),
      child: Focus(
        onFocusChange: (f) => setState(() => _fokus = f),
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
          final gross = HardwareKeyboard.instance.isShiftPressed ? 10.0 : 1.0;
          if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _schritt(-gross);
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
            _schritt(gross);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored; // hoch/runter wandern weiter
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            _roh = widget.wert;
            widget.onStart?.call();
          },
          onHorizontalDragUpdate: (d) {
            _roh -= d.delta.dx / _abstand;
            _setzen(_roh);
          },
          onHorizontalDragEnd: (_) => widget.onEnde?.call(),
          onHorizontalDragCancel: () => widget.onEnde?.call(),
          onDoubleTap: () {
            widget.onStart?.call();
            widget.onChanged(widget.grundWert);
            widget.onEnde?.call();
          },
          child: Container(
            height: 68,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _fokus ? EditorFarben.akzent : Colors.transparent, width: 1.5),
            ),
            child: Column(
              children: [
                const SizedBox(height: 4),
                Text(
                  _text,
                  style: TextStyle(
                    color: geaendert ? EditorFarben.akzent : EditorFarben.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
                      stops: [0, 0.18, 0.82, 1],
                    ).createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _SkalaMaler(
                        wert: widget.wert,
                        minimum: widget.minimum,
                        maximum: widget.maximum,
                        grund: widget.grundWert,
                        abstand: _abstand,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SkalaMaler extends CustomPainter {
  _SkalaMaler({required this.wert, required this.minimum, required this.maximum, required this.grund, required this.abstand});
  final double wert, minimum, maximum, grund, abstand;

  @override
  void paint(Canvas c, Size s) {
    final mitte = s.width / 2;
    final unten = s.height - 6;
    final strich = Paint()..strokeCap = StrokeCap.round;
    for (var v = minimum; v <= maximum; v++) {
      if (v % 5 != 0) continue;
      final x = mitte + (v - wert) * abstand;
      if (x < -2 || x > s.width + 2) continue;
      final lang = v % 25 == 0;
      final null_ = v == grund;
      strich
        ..color = null_ ? EditorFarben.text : EditorFarben.leise.withValues(alpha: lang ? 0.9 : 0.55)
        ..strokeWidth = null_ ? 2 : 1.2;
      final hoehe = null_ ? 18.0 : (lang ? 13.0 : 8.0);
      c.drawLine(Offset(x, unten - hoehe), Offset(x, unten), strich);
    }
    // Strecke von der Null bis zum Wert hervorheben
    if (wert != grund) {
      final x0 = mitte + (grund - wert) * abstand;
      c.drawLine(
        Offset(x0.clamp(0, s.width), unten + 4),
        Offset(mitte, unten + 4),
        Paint()
          ..color = EditorFarben.akzent.withValues(alpha: 0.7)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    // Feste Marke in der Mitte
    final marke = Paint()
      ..color = EditorFarben.akzent
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(mitte, unten - 24), Offset(mitte, unten + 1), marke);
    c.drawPath(
      Path()
        ..moveTo(mitte - 5, unten - 28)
        ..lineTo(mitte + 5, unten - 28)
        ..lineTo(mitte, unten - 23)
        ..close(),
      Paint()..color = EditorFarben.akzent,
    );
  }

  @override
  bool shouldRepaint(_SkalaMaler alt) => alt.wert != wert || alt.minimum != minimum || alt.maximum != maximum;
}

/// Keilförmiger Regler für die Strichbreite: links dünn, rechts dick. [wert] 0..1.
class KeilRegler extends StatefulWidget {
  const KeilRegler({super.key, required this.wert, required this.onChanged, required this.farbe, this.bezeichnung = ''});
  final double wert;
  final ValueChanged<double> onChanged;
  final Color farbe;
  final String bezeichnung;

  @override
  State<KeilRegler> createState() => _KeilReglerState();
}

class _KeilReglerState extends State<KeilRegler> {
  bool _fokus = false;
  static const _rand = 16.0;

  void _aus(Offset p, double breite) => widget.onChanged(((p.dx - _rand) / (breite - 2 * _rand)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.bezeichnung,
      value: '${(widget.wert * 100).round()} %',
      increasedValue: '${((widget.wert + 0.05).clamp(0, 1) * 100).round()} %',
      decreasedValue: '${((widget.wert - 0.05).clamp(0, 1) * 100).round()} %',
      onIncrease: () => widget.onChanged((widget.wert + 0.05).clamp(0, 1)),
      onDecrease: () => widget.onChanged((widget.wert - 0.05).clamp(0, 1)),
      child: Focus(
        onFocusChange: (f) => setState(() => _fokus = f),
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
          if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
            widget.onChanged((widget.wert - 0.05).clamp(0, 1));
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
            widget.onChanged((widget.wert + 0.05).clamp(0, 1));
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: LayoutBuilder(
          builder: (context, grenzen) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _aus(d.localPosition, grenzen.maxWidth),
            onHorizontalDragUpdate: (d) => _aus(d.localPosition, grenzen.maxWidth),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _fokus ? EditorFarben.akzent : Colors.transparent, width: 1.5),
              ),
              child: CustomPaint(
                size: Size.infinite,
                painter: _KeilMaler(widget.wert, widget.farbe, _rand),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeilMaler extends CustomPainter {
  _KeilMaler(this.wert, this.farbe, this.rand);
  final double wert, rand;
  final Color farbe;

  @override
  void paint(Canvas c, Size s) {
    final m = s.height / 2;
    final l = rand, r = s.width - rand;
    final keil = Path()
      ..moveTo(l, m - 1)
      ..lineTo(r, m - 9)
      ..arcToPoint(Offset(r, m + 9), radius: const Radius.circular(9))
      ..lineTo(l, m + 1)
      ..close();
    c.drawPath(keil, Paint()..color = EditorFarben.flaeche2);
    final x = l + (r - l) * wert;
    c.save();
    c.clipRect(Rect.fromLTRB(0, 0, x, s.height));
    c.drawPath(keil, Paint()..color = EditorFarben.leise.withValues(alpha: 0.7));
    c.restore();
    final dicke = 1 + 8 * wert;
    c.drawCircle(Offset(x, m), dicke + 6, Paint()..color = Colors.white);
    c.drawCircle(Offset(x, m), dicke + 3, Paint()..color = farbe);
  }

  @override
  bool shouldRepaint(_KeilMaler alt) => alt.wert != wert || alt.farbe != farbe;
}

/// Runder Knopf mit Beschriftung darunter: aktiv gefüllt, ein Punkt zeigt «geändert».
class RundKnopf extends StatelessWidget {
  const RundKnopf({
    super.key,
    required this.beschriftung,
    required this.onTap,
    this.symbol,
    this.inhalt,
    this.aktiv = false,
    this.markiert = false,
    this.breite = 68,
  });
  final String beschriftung;
  final IconData? symbol;
  final Widget? inhalt;
  final bool aktiv, markiert;
  final VoidCallback onTap;
  final double breite;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: aktiv,
      label: beschriftung,
      excludeSemantics: true,
      child: SizedBox(
        width: breite,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          focusColor: EditorFarben.akzent.withValues(alpha: 0.22),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 6,
                  child: markiert
                      ? Container(
                          width: 5,
                          height: 5,
                          decoration: const BoxDecoration(color: EditorFarben.akzent, shape: BoxShape.circle),
                        )
                      : null,
                ),
                const SizedBox(height: 2),
                AnimatedContainer(
                  duration: editorDauer(context, 160),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: aktiv ? EditorFarben.text : EditorFarben.flaeche,
                    border: Border.all(color: aktiv ? EditorFarben.text : EditorFarben.linie),
                  ),
                  child: IconTheme(
                    data: IconThemeData(color: aktiv ? EditorFarben.aufAkzent : EditorFarben.text, size: 22),
                    child: Center(child: inhalt ?? Icon(symbol)),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  beschriftung,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: aktiv ? EditorFarben.text : EditorFarben.leise,
                    fontWeight: aktiv ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pillenförmige Leiste mit den sechs Werkzeugen; das aktive sitzt in einem gefüllten Kreis.
class Werkzeugleiste extends StatelessWidget {
  const Werkzeugleiste({super.key, required this.aktiv, required this.onWahl});
  final Werkzeug aktiv;
  final ValueChanged<Werkzeug> onWahl;

  static IconData symbol(Werkzeug w) => switch (w) {
        Werkzeug.anpassen => Icons.tune_rounded,
        Werkzeug.zuschneiden => Icons.crop_rotate_rounded,
        Werkzeug.filter => Icons.auto_awesome_outlined,
        Werkzeug.rahmen => Icons.filter_frames_outlined,
        Werkzeug.zeichnen => Icons.gesture_rounded,
        Werkzeug.text => Icons.title_rounded,
      };

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: const ShapeDecoration(color: EditorFarben.flaeche, shape: StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final w in Werkzeug.values)
              Tooltip(
                message: werkzeugName(w),
                child: Semantics(
                  button: true,
                  selected: w == aktiv,
                  label: werkzeugName(w),
                  excludeSemantics: true,
                  child: InkResponse(
                    onTap: () => onWahl(w),
                    radius: 26,
                    focusColor: EditorFarben.akzent.withValues(alpha: 0.3),
                    child: AnimatedContainer(
                      duration: editorDauer(context, 180),
                      width: 48,
                      height: 48,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: w == aktiv ? EditorFarben.akzent : Colors.transparent,
                      ),
                      child: Icon(
                        symbol(w),
                        size: 23,
                        color: w == aktiv ? EditorFarben.aufAkzent : EditorFarben.text,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Kleines Bild eines Rahmens: ein Kärtchen mit dem Bild als dunkler Fläche darin.
class RahmenSymbol extends StatelessWidget {
  const RahmenSymbol(this.rahmen, {super.key, this.farbe = EditorFarben.text});
  final Rahmen rahmen;
  final Color farbe;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(24, 28), painter: _RahmenMaler(rahmen, farbe));
}

class _RahmenMaler extends CustomPainter {
  _RahmenMaler(this.rahmen, this.farbe);
  final Rahmen rahmen;
  final Color farbe;

  @override
  void paint(Canvas c, Size s) {
    final aussen = Offset.zero & s;
    final linie = Paint()
      ..color = farbe
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final flaeche = Paint()..color = farbe.withValues(alpha: 0.45);
    if (rahmen == Rahmen.ohne) {
      c.drawRect(aussen.deflate(1), flaeche);
      c.drawLine(aussen.bottomLeft + const Offset(2, -2), aussen.topRight + const Offset(-2, 2), linie);
      return;
    }
    // Massstab wie im echten Rahmen, nur etwas kräftiger, damit man ihn erkennt
    final m = rahmenMasse(rahmen, const Size(20, 20));
    const k = 1.6;
    if (rahmen == Rahmen.linie) {
      c.drawRect(aussen.deflate(1), flaeche);
      c.drawRect(aussen.deflate(5), linie..strokeWidth = 1.2);
      return;
    }
    c.drawRRect(RRect.fromRectAndRadius(aussen.deflate(0.8), const Radius.circular(2)), linie);
    final innen = Rect.fromLTRB(
      m.links * k + 1.5,
      m.oben * k + 1.5,
      s.width - m.rechts * k - 1.5,
      s.height - m.unten * k - 1.5,
    );
    c.drawRRect(RRect.fromRectAndRadius(innen, Radius.circular(math.min(4, m.radius * k))), flaeche);
  }

  @override
  bool shouldRepaint(_RahmenMaler alt) => alt.rahmen != rahmen || alt.farbe != farbe;
}

/// Ein Farbpunkt (für die Palette und die Farbwahl).
class FarbPunkt extends StatelessWidget {
  const FarbPunkt({super.key, required this.farbe, required this.onTap, this.gewaehlt = false, this.groesse = 32, this.bezeichnung = ''});
  final Color farbe;
  final VoidCallback onTap;
  final bool gewaehlt;
  final double groesse;
  final String bezeichnung;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: gewaehlt,
      label: bezeichnung,
      child: InkResponse(
        onTap: onTap,
        radius: groesse / 2 + 6,
        focusColor: EditorFarben.akzent.withValues(alpha: 0.35),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Container(
            width: groesse,
            height: groesse,
            decoration: BoxDecoration(
              color: farbe,
              shape: BoxShape.circle,
              border: Border.all(color: gewaehlt ? Colors.white : Colors.white24, width: gewaehlt ? 3 : 1),
            ),
          ),
        ),
      ),
    );
  }
}

/// Farben für Stift und Text.
const editorPalette = [
  Color(0xFFFFFFFF),
  Color(0xFF111111),
  Color(0xFFFF4D3D),
  Color(0xFFFF8A3D),
  Color(0xFFFFD43B),
  Color(0xFF3DDC84),
  Color(0xFF2EC4F0),
  Color(0xFF3D6BFF),
  Color(0xFF9B5CFF),
  Color(0xFFFF5FA8),
  Color(0xFF8A5A3B),
  Color(0xFF8E97A3),
];
