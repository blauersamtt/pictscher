// Kleine Bausteine, die mehrere Seiten brauchen.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import 'api.dart';
import 'galerie/eintrag.dart';
import 'main.dart';
import 'sprache.dart';

Api apiVon(BuildContext context) => ApiBereich.von(context).api;

/// Vorschaubild vom Server, mit Anmeldung und Zwischenspeicher auf dem Handy.
class ServerBild extends StatelessWidget {
  const ServerBild({super.key, required this.id, this.gross = false, this.fit = BoxFit.cover});
  final String id;
  final bool gross;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final api = apiVon(context);
    final farbe = Theme.of(context).colorScheme.surfaceContainerHigh;
    return CachedNetworkImage(
      imageUrl: api.vorschauUrl(id, gross: gross),
      // Gleiche Datei, egal ob über Heimnetz oder Tailscale geladen
      cacheKey: '$id-${gross ? 'g' : 'k'}',
      httpHeaders: api.kopf,
      fit: fit,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => ColoredBox(color: farbe),
      errorWidget: (_, _, _) => ColoredBox(
        color: farbe,
        child: Icon(Icons.broken_image_outlined, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// Vorschaubild eines Galerie-Eintrags: vom Handy (schnell, auch offline) oder vom NAS.
class EintragBild extends StatelessWidget {
  const EintragBild({super.key, required this.eintrag, this.gross = false, this.fit = BoxFit.cover});
  final Eintrag eintrag;
  final bool gross;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final farbe = Theme.of(context).colorScheme.surfaceContainerHigh;
    final lokal = eintrag.lokal;
    if (lokal != null) {
      return AssetEntityImage(
        lokal,
        isOriginal: false,
        thumbnailSize: gross ? const ThumbnailSize(2160, 2160) : const ThumbnailSize.square(320),
        thumbnailFormat: ThumbnailFormat.jpeg,
        fit: fit,
        errorBuilder: (_, _, _) => ColoredBox(color: farbe),
        frameBuilder: (_, kind, frame, _) => frame == null ? ColoredBox(color: farbe) : kind,
      );
    }
    if (eintrag.nas != null) return ServerBild(id: eintrag.nas!.id, gross: gross, fit: fit);
    if (eintrag.datei != null && !eintrag.istVideo) return Image.file(eintrag.datei!, fit: fit);
    return ColoredBox(color: farbe);
  }
}

/// Eine Kachel im Fotoraster. Auch mit der Fernbedienung (Android TV) wählbar: Pfeile und OK.
/// Mit [zeigeOrt] ein kleines Zeichen oben links: nur auf dem Handy, an beiden Orten, nur auf dem NAS.
class FotoKachel extends StatefulWidget {
  const FotoKachel({
    super.key,
    required this.eintrag,
    required this.onTap,
    this.onLongPress,
    this.gewaehlt,
    this.zeigeOrt = false,
  });
  final Eintrag eintrag;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool? gewaehlt;
  final bool zeigeOrt;

  @override
  State<FotoKachel> createState() => _FotoKachelState();
}

class _FotoKachelState extends State<FotoKachel> {
  bool _fokus = false;

  @override
  Widget build(BuildContext context) {
    final akzent = Theme.of(context).colorScheme.primary;
    final e = widget.eintrag;
    final gewaehlt = widget.gewaehlt;
    final ort = switch (e.ort) {
      Ort.handy => (Icons.cloud_off_outlined, tr('Nur auf dem Handy, noch nicht gesichert')),
      Ort.beide => (Icons.cloud_done_outlined, tr('Auf dem Handy und auf dem NAS')),
      Ort.nas => (Icons.cloud_outlined, tr('Nur auf dem NAS')),
      Ort.datei => (Icons.insert_drive_file_outlined, tr('Datei')),
    };
    return InkWell(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onFocusChange: (f) => setState(() => _fokus = f),
      borderRadius: BorderRadius.circular(4),
      child: AnimatedScale(
        scale: _fokus ? 1.06 : 1,
        duration: const Duration(milliseconds: 120),
        child: Stack(fit: StackFit.expand, children: [
        ClipRRect(borderRadius: BorderRadius.circular(4), child: EintragBild(eintrag: e)),
        if (e.istVideo)
          Positioned(
            right: 4,
            bottom: 4,
            child: _Plakette(
              icon: Icons.play_arrow_rounded,
              text: e.dauerMs == null ? null : dauerText(e.dauerMs!),
            ),
          ),
        if (e.favorit)
          const Positioned(left: 4, bottom: 4, child: Icon(Icons.favorite, size: 16, color: Colors.white)),
        if (widget.zeigeOrt && gewaehlt == null)
          Positioned(
            left: 4,
            top: 4,
            child: Tooltip(
              message: ort.$2,
              child: Icon(ort.$1, size: 16, color: Colors.white, shadows: const [Shadow(blurRadius: 4)]),
            ),
          ),
        if (gewaehlt != null)
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: gewaehlt ? Border.all(color: akzent, width: 3) : null,
              color: gewaehlt ? akzent.withValues(alpha: 0.18) : Colors.transparent,
            ),
            alignment: Alignment.topRight,
            padding: const EdgeInsets.all(4),
            child: Icon(gewaehlt ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 20, color: gewaehlt ? akzent : Colors.white),
          ),
        // Gut sichtbarer Rahmen, wenn die Fernbedienung hier steht
        if (_fokus)
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: akzent, width: 4),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Plakette extends StatelessWidget {
  const _Plakette({required this.icon, this.text});
  final IconData icon;
  final String? text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: Colors.white),
        if (text != null) Text(text!, style: const TextStyle(color: Colors.white, fontSize: 11)),
      ]),
    );
  }
}

String dauerText(int ms) {
  final s = ms ~/ 1000;
  final m = s ~/ 60;
  return '$m:${(s % 60).toString().padLeft(2, '0')}';
}

const _monate = {
  Sprache.de: ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'],
  Sprache.fr: ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'],
  Sprache.en: ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
};

/// Monatsname in der aktuellen Sprache (französisch klein geschrieben, wie im Satz).
String monatName(int m) => _monate[aktuelleSprache.value]![m - 1];

/// «Dezember 2026» als Überschrift, auch auf Französisch mit grossem Anfang.
String monatJahrText(DateTime d) {
  final m = monatName(d.month);
  return '${m[0].toUpperCase()}${m.substring(1)} ${d.year}';
}

/// DE «9. Dezember 2026», FR «9 décembre 2026» (1er für den Ersten), EN «December 9, 2026».
String datumText(DateTime d) => switch (aktuelleSprache.value) {
      Sprache.de => '${d.day}. ${monatName(d.month)} ${d.year}',
      Sprache.fr => '${d.day == 1 ? '1er' : d.day} ${monatName(d.month)} ${d.year}',
      Sprache.en => '${monatName(d.month)} ${d.day}, ${d.year}',
    };

/// Fehlermeldung mit «Nochmal»-Knopf, mitten auf der Seite.
class FehlerHinweis extends StatelessWidget {
  const FehlerHinweis({super.key, required this.meldung, required this.nochmal});
  final String meldung;
  final VoidCallback nochmal;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cloud_off_outlined, size: 40, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(meldung, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: nochmal, child: Text(tr('Nochmal versuchen'))),
        ]),
      ),
    );
  }
}

/// Fragt einen Namen ab (neuer Ordner, umbenennen).
Future<String?> nameAbfragen(BuildContext context, {required String titel, String start = '', String? knopf}) {
  final feld = TextEditingController(text: start);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titel),
      content: TextField(
        controller: feld,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: tr('Name')),
        onSubmitted: (v) => Navigator.pop(c, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Abbrechen'))),
        FilledButton(onPressed: () => Navigator.pop(c, feld.text.trim()), child: Text(knopf ?? tr('OK'))),
      ],
    ),
  );
}

Future<bool> bestaetigen(BuildContext context, {required String titel, required String text, String? knopf}) async {
  final ja = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titel),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Abbrechen'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(knopf ?? tr('OK'))),
      ],
    ),
  );
  return ja ?? false;
}

void melden(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Führt eine Server-Aktion aus und zeigt Fehler als Hinweis. Gibt true zurück, wenn es geklappt hat.
Future<bool> versuchen(BuildContext context, Future<void> Function() aktion) async {
  try {
    await aktion();
    return true;
  } on ApiFehler catch (f) {
    if (context.mounted) melden(context, f.meldung);
    return false;
  }
}

// ───────────── Bausteine für Einstellungen (gruppierte Karten wie in Apple Fotos) ─────────────

/// Überschrift und eine Karte mit mehreren Zeilen; zwischen den Zeilen dünne Linien.
class EinstellGruppe extends StatelessWidget {
  const EinstellGruppe({super.key, this.titel, required this.kinder, this.fuss});
  final String? titel;
  final List<Widget> kinder;
  final String? fuss;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (titel != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(titel!.toUpperCase(),
                style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, letterSpacing: 0.8)),
          ),
        DecoratedBox(
          decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Material(
              type: MaterialType.transparency,
              child: Column(children: [
                for (var i = 0; i < kinder.length; i++) ...[
                  if (i > 0) const Divider(indent: 60, height: 1),
                  kinder[i],
                ],
              ]),
            ),
          ),
        ),
        if (fuss != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(fuss!, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ),
      ]),
    );
  }
}

/// Eine Zeile mit farbigem Symbol-Plättchen, Titel, optionalem Text und Wert rechts.
class EinstellZeile extends StatelessWidget {
  const EinstellZeile({
    super.key,
    required this.symbol,
    required this.farbe,
    required this.titel,
    this.text,
    this.wert,
    this.rechts,
    this.onTap,
    this.pfeil = true,
    this.gefahr = false,
  });
  final IconData symbol;
  final Color farbe;
  final String titel;
  final String? text, wert;
  final Widget? rechts;
  final VoidCallback? onTap;
  final bool pfeil, gefahr;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final leise = t.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: farbe, borderRadius: BorderRadius.circular(9)),
            child: Icon(symbol, size: 19, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titel,
                  style: t.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500, color: gefahr ? t.colorScheme.error : null)),
              if (text != null) Text(text!, style: t.textTheme.bodySmall?.copyWith(color: leise)),
            ]),
          ),
          if (wert != null) ...[
            const SizedBox(width: 8),
            Text(wert!, style: t.textTheme.bodyMedium?.copyWith(color: leise)),
          ],
          if (rechts != null) ...[const SizedBox(width: 8), rechts!],
          if (onTap != null && pfeil && rechts == null) Icon(Icons.chevron_right, color: leise),
        ]),
      ),
    );
  }
}

/// Farben der Symbol-Plättchen: freundlich, aber nicht grell.
class Plaettchen {
  static const blau = Color(0xFF3D7BFF);
  static const gruen = Color(0xFF2FB36B);
  static const orange = Color(0xFFFF8A3D);
  static const violett = Color(0xFF8B5CF6);
  static const rosa = Color(0xFFEC4899);
  static const grau = Color(0xFF7A828C);
  static const rot = Color(0xFFE5484D);
  static const tuerkis = Color(0xFF14B8A6);
}

/// Öffnet eine Seite trichterförmig aus einer Kachel heraus: Die Ecken weit weg von der Kachel
/// laufen voraus, die nahen folgen. Liegt das Foto unten, geht es nach oben auf; liegt es links,
/// nach rechts – und beim Schliessen genau umgekehrt zurück in die Kachel.
class TrichterRoute<T> extends PageRouteBuilder<T> {
  TrichterRoute({required BuildContext kachel, required WidgetBuilder builder})
      : _start = _rechteck(kachel),
        super(
          opaque: false,
          barrierColor: null,
          transitionDuration: const Duration(milliseconds: 420),
          reverseTransitionDuration: const Duration(milliseconds: 340),
          pageBuilder: (context, _, _) => builder(context),
        );

  final Rect? _start;

  static Rect? _rechteck(BuildContext c) {
    final box = c.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> _, Widget child) {
    final start = _start;
    if (start == null || MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: animation, child: child);
    }
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        final groesse = MediaQuery.sizeOf(context);
        return Stack(children: [
          // Hintergrund dunkelt ab, während das Foto aufgeht
          Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: Curves.easeOut.transform(t)))),
          Positioned.fill(
            child: ClipPath(
              clipper: _TrichterForm(start, Offset.zero & groesse, t),
              child: Opacity(opacity: Curves.easeOut.transform((t * 1.6).clamp(0, 1)), child: child),
            ),
          ),
        ]);
      },
    );
  }
}

class _TrichterForm extends CustomClipper<Path> {
  _TrichterForm(this.von, this.nach, this.t);
  final Rect von, nach;
  final double t;

  @override
  Path getClip(Size size) {
    final mitte = von.center;
    final ecken = [(von.topLeft, nach.topLeft), (von.topRight, nach.topRight), (von.bottomRight, nach.bottomRight), (von.bottomLeft, nach.bottomLeft)];
    final weiteste = ecken.map((e) => (e.$2 - mitte).distance).reduce((a, b) => a > b ? a : b);
    final punkte = [
      for (final (a, b) in ecken)
        // Ferne Ecken (w nahe 1) laufen voraus, nahe Ecken (w klein) hinken etwas nach
        Offset.lerp(a, b, _verlauf(t, (b - mitte).distance / weiteste))!,
    ];
    final p = Path()..addPolygon(punkte, true);
    // Kurz vor dem Ende auf das ganze Bild runden, damit nichts abgeschnitten bleibt
    return t > 0.995 ? (Path()..addRect(nach)) : p;
  }

  static double _verlauf(double t, double w) {
    final verzoegerung = (1 - w) * 0.28;
    final lokal = ((t - verzoegerung) / (1 - verzoegerung)).clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(lokal);
  }

  @override
  bool shouldReclip(_TrichterForm alt) => alt.t != t || alt.von != von || alt.nach != nach;
}
