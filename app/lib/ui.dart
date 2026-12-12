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
      // Das grosse Bild liegt im Betrachter über dem kleinen: solange es lädt, bleibt das kleine sichtbar
      // (keine dunkle Fläche dazwischen, die beim Öffnen flackert)
      placeholder: (_, _) => gross ? const SizedBox.shrink() : ColoredBox(color: farbe),
      errorWidget: (_, _, _) => gross ? const SizedBox.shrink() : ColoredBox(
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
        frameBuilder: (_, kind, frame, _) =>
            frame != null ? kind : (gross ? const SizedBox.shrink() : ColoredBox(color: farbe)),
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

/// Öffnet den Betrachter aus der angetippten Kachel heraus: Das Vorschaubild fliegt von seiner
/// Stelle im Raster an seinen Platz im Vollbild und wächst dabei. Liegt die Kachel unten, geht es
/// nach oben auf, liegt sie links, nach rechts. Beim Schliessen blendet die Seite sanft aus.
///
/// Bewusst ohne Zuschneiden oder Durchsichtigkeit der ganzen Seite: Bewegt wird nur ein Bild,
/// das schon im Zwischenspeicher liegt. Das bleibt auch auf älteren Handys flüssig.
class TrichterRoute<T> extends PageRoute<T> {
  TrichterRoute({required BuildContext kachel, required this.builder, this.eintrag}) : _start = _rechteck(kachel);

  final WidgetBuilder builder;
  final Eintrag? eintrag;
  final Rect? _start;

  static Rect? _rechteck(BuildContext c) {
    final box = c.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  bool get opaque => false;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      builder(context);

  /// Seitenverhältnis des Fotos (Breite / Höhe), damit das Bild genau dort landet, wo es im Betrachter steht.
  double get _verhaeltnis {
    final e = eintrag;
    final l = e?.lokal;
    if (l != null) {
      final g = l.orientatedSize;
      if (g.width > 0 && g.height > 0) return g.width / g.height;
    }
    final n = e?.nas;
    if (n != null && (n.breite ?? 0) > 0 && (n.hoehe ?? 0) > 0) return n.breite! / n.hoehe!;
    return 1;
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> _, Widget child) {
    final start = _start;
    final e = eintrag;
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final verhaeltnis = _verhaeltnis;
    // Immer derselbe Aufbau, damit der Betrachter während der Animation nicht neu entsteht
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, seite) {
        final v = animation.value;
        final fliegen = start != null && e != null && animation.status != AnimationStatus.reverse && v < 1;
        final weich = Curves.easeOutCubic.transform(v);
        Rect? r;
        if (fliegen) {
          final g = MediaQuery.sizeOf(context);
          final breit = verhaeltnis > g.width / g.height;
          final ziel = Rect.fromCenter(
            center: g.center(Offset.zero),
            width: breit ? g.width : g.height * verhaeltnis,
            height: breit ? g.width / verhaeltnis : g.height,
          );
          r = Rect.lerp(start, ziel, weich);
        }
        // Beim Öffnen erscheint die echte Seite erst am Schluss, wenn das Bild schon an seinem Platz liegt.
        // Beim Schliessen (oder ohne Startpunkt) blendet sie einfach sanft aus bzw. ein.
        final sichtbar = fliegen ? ((v - 0.85) / 0.15).clamp(0.0, 1.0) : (v >= 1 ? 1.0 : weich);
        final massstab = fliegen || v >= 1 ? 1.0 : 0.94 + 0.06 * weich;
        return Stack(fit: StackFit.expand, children: [
          Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: fliegen ? weich : 0))),
          Positioned.fromRect(
            rect: r ?? Rect.zero,
            child: r == null
                ? const SizedBox.shrink()
                : ClipRRect(borderRadius: BorderRadius.circular(12 * (1 - weich)), child: EintragBild(eintrag: e!)),
          ),
          Positioned.fill(
            child: Transform.scale(scale: massstab, child: Opacity(opacity: sichtbar, child: seite)),
          ),
        ]);
      },
    );
  }
}
