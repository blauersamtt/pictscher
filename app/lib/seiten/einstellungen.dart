// «Mehr»: Profil, Server, Darstellung, Sprache, Speicher (Wann sichern, Platz freigeben), Über Pictscher, Abmelden.
// Aufbau wie die Einstellungen in Apple Fotos: gruppierte Karten mit farbigen Symbolen.
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../backup/dienst.dart';
import '../darstellung.dart';
import '../galerie/handy.dart' show linkOeffnen;
import '../main.dart';
import '../sprache.dart';
import '../ui.dart';
import 'backup.dart';

String _groesse(int bytes) {
  const e = ['B', 'KB', 'MB', 'GB', 'TB'];
  var w = bytes.toDouble();
  var i = 0;
  while (w >= 1024 && i < e.length - 1) {
    w /= 1024;
    i++;
  }
  return '${w.toStringAsFixed(i < 2 ? 0 : 1)} ${e[i]}';
}

String _sprachWert() => spracheEinstellung == 'auto'
    ? tr('Automatisch')
    : sprachNamen[Sprache.values.firstWhere((s) => s.name == spracheEinstellung)]!;

class EinstellungenSeite extends StatefulWidget {
  const EinstellungenSeite({super.key});

  @override
  State<EinstellungenSeite> createState() => _EinstellungenSeiteState();
}

class _EinstellungenSeiteState extends State<EinstellungenSeite> {
  String? _appVersion;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _appVersion = p.version);
    }).catchError((_) {});
  }

  Future<void> _abmelden() async {
    final ok = await bestaetigen(context,
        titel: tr('Abmelden?'),
        text: tr('Das Backup hält an, bis du dich wieder anmeldest. Deine Fotos auf dem NAS bleiben, wie sie sind.'),
        knopf: tr('Abmelden'));
    if (!ok || !mounted) return;
    final bereich = ApiBereich.von(context);
    await bereich.api.abmelden();
    await hintergrundEinrichten(false);
    bereich.anmeldungGeaendert();
  }

  Future<void> _cacheLeeren() async {
    await DefaultCacheManager().emptyCache();
    PaintingBinding.instance.imageCache.clear();
    if (mounted) melden(context, tr('Zwischenspeicher geleert. Vorschaubilder werden neu geladen.'));
  }

  Future<void> _oeffnen(Widget seite) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => seite));
    if (mounted) setState(() {});
  }

  Widget _plaettchen(IconData symbol, Color farbe) => Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: farbe, borderRadius: BorderRadius.circular(9)),
        child: Icon(symbol, size: 19, color: Colors.white),
      );

  @override
  Widget build(BuildContext context) {
    final api = apiVon(context);
    final b = api.speicher.benutzer;
    final t = Theme.of(context);
    final stand = api.speicher.backupStand;
    final verbunden = api.basis != null;
    final leise = t.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Mehr'))),
      body: ListView(padding: const EdgeInsets.only(top: 8, bottom: 32), children: [
        // ── Profil ──
        if (b != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            child: Column(children: [
              CircleAvatar(
                radius: 38,
                backgroundColor: t.colorScheme.primary.withValues(alpha: 0.16),
                child: Text(b.anzeigename.isEmpty ? '?' : b.anzeigename[0].toUpperCase(),
                    style: TextStyle(fontSize: 32, fontWeight: FontWeight.w600, color: t.colorScheme.primary)),
              ),
              const SizedBox(height: 10),
              Text(b.anzeigename, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              Text('@${b.benutzername}${b.istAdmin ? ' · ${tr('Admin')}' : ''}',
                  style: t.textTheme.bodyMedium?.copyWith(color: leise)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.cloud_done_outlined, size: 16, color: leise),
                  const SizedBox(width: 6),
                  Text(
                    stand.gesichert == 0
                        ? tr('Noch kein Backup')
                        : tr('{n} Fotos und Videos gesichert', {'n': stand.gesichert}),
                    style: t.textTheme.bodySmall,
                  ),
                ]),
              ),
            ]),
          ),

        // ── Verbindung ──
        EinstellGruppe(titel: tr('Verbindung'), kinder: [
          EinstellZeile(
            symbol: verbunden ? Icons.dns_outlined : Icons.cloud_off_outlined,
            farbe: verbunden ? Plaettchen.gruen : Plaettchen.grau,
            titel: tr('Server'),
            text: verbunden ? api.basis : tr('Nicht verbunden'),
            onTap: () => _oeffnen(const ServerSeite()),
          ),
        ]),

        // ── Darstellung ──
        EinstellGruppe(titel: tr('Darstellung'), kinder: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                _plaettchen(Icons.contrast, Plaettchen.violett),
                const SizedBox(width: 14),
                Text(tr('Erscheinungsbild'), style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
              ]),
              const SizedBox(height: 12),
              ValueListenableBuilder<ThemeMode>(
                valueListenable: themaModus,
                builder: (context, modus, _) => Row(children: [
                  for (final (m, symbol, name) in [
                    (ThemeMode.system, Icons.phone_android, tr('Wie Handy')),
                    (ThemeMode.light, Icons.light_mode_outlined, tr('Hell')),
                    (ThemeMode.dark, Icons.dark_mode_outlined, tr('Dunkel')),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _ThemaKnopf(gewaehlt: modus == m, symbol: symbol, name: name, onTap: () => themaSetzen(m)),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: ValueListenableBuilder<int>(
              valueListenable: rasterSpalten,
              builder: (context, n, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  _plaettchen(Icons.grid_view_rounded, Plaettchen.blau),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Text(tr('Bildgrösse im Raster'),
                          style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500))),
                  Text(tr('{n} pro Zeile', {'n': n}), style: t.textTheme.bodyMedium?.copyWith(color: leise)),
                ]),
                Row(children: [
                  Icon(Icons.photo_size_select_large, size: 18, color: leise),
                  Expanded(
                    // Nach rechts = grössere Bilder = weniger pro Zeile
                    child: Slider(
                      value: (9 - n).toDouble(),
                      min: 2,
                      max: 7,
                      divisions: 5,
                      onChanged: (v) => spaltenSetzen(9 - v.round()),
                    ),
                  ),
                  Icon(Icons.photo_size_select_actual_outlined, size: 24, color: leise),
                ]),
              ]),
            ),
          ),
          EinstellZeile(
            symbol: Icons.translate,
            farbe: Plaettchen.orange,
            titel: tr('Sprache'),
            wert: _sprachWert(),
            onTap: () => _oeffnen(const SpracheSeite()),
          ),
        ]),

        // ── Speicher ──
        EinstellGruppe(
          titel: tr('Speicher'),
          fuss: tr(
              '«Platz freigeben» entfernt Fotos vom Handy, die nachweislich sicher auf dem NAS liegen. «Zwischenspeicher leeren» löscht nur Vorschaubilder.'),
          kinder: [
            EinstellZeile(
              symbol: Icons.schedule,
              farbe: Plaettchen.blau,
              titel: tr('Wann sichern'),
              onTap: () => _oeffnen(const WannSichernSeite()),
            ),
            EinstellZeile(
              symbol: Icons.phone_android,
              farbe: Plaettchen.gruen,
              titel: tr('Platz freigeben'),
              onTap: () => platzFreigeben(context),
              pfeil: false,
            ),
            EinstellZeile(
              symbol: Icons.cleaning_services_outlined,
              farbe: Plaettchen.tuerkis,
              titel: tr('Zwischenspeicher leeren'),
              onTap: _cacheLeeren,
              pfeil: false,
            ),
          ],
        ),

        // ── Über ──
        EinstellGruppe(titel: tr('Über Pictscher'), kinder: [
          EinstellZeile(symbol: Icons.info_outline, farbe: Plaettchen.grau, titel: tr('App-Version'), wert: _appVersion ?? '…'),
          EinstellZeile(
            symbol: Icons.gavel_outlined,
            farbe: Plaettchen.grau,
            titel: tr('Lizenz'),
            wert: 'AGPL-3.0',
            onTap: () => showLicensePage(context: context, applicationName: 'Pictscher', applicationVersion: _appVersion),
          ),
          InkWell(
            onTap: () => linkOeffnen('https://zerokool.ch'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.asset('assets/zerokool.png', width: 32, height: 32)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(tr('Pictscher · ein zerokool-Projekt'),
                      style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                ),
                Icon(Icons.open_in_new, size: 18, color: leise),
              ]),
            ),
          ),
        ]),

        EinstellGruppe(kinder: [
          EinstellZeile(
            symbol: Icons.logout,
            farbe: Plaettchen.rot,
            titel: tr('Abmelden'),
            gefahr: true,
            pfeil: false,
            onTap: _abmelden,
          ),
        ]),
      ]),
    );
  }
}

class _ThemaKnopf extends StatelessWidget {
  const _ThemaKnopf({required this.gewaehlt, required this.symbol, required this.name, required this.onTap});
  final bool gewaehlt;
  final IconData symbol;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final farbe = gewaehlt ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant;
    return Material(
      color: gewaehlt ? t.colorScheme.primary.withValues(alpha: 0.12) : t.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: gewaehlt ? t.colorScheme.primary : Colors.transparent, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(children: [
            Icon(symbol, color: farbe),
            const SizedBox(height: 6),
            Text(name, style: t.textTheme.labelMedium?.copyWith(color: farbe, fontWeight: gewaehlt ? FontWeight.w700 : null)),
          ]),
        ),
      ),
    );
  }
}

/// Eigenes Menü für den Server: Verbindung, Adressen, Version, Grösse, Update.
class ServerSeite extends StatefulWidget {
  const ServerSeite({super.key});

  @override
  State<ServerSeite> createState() => _ServerSeiteState();
}

class _ServerSeiteState extends State<ServerSeite> {
  bool _prueft = false, _geladen = false;
  ({String version, int medien, int bytes, String? update})? _status;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_geladen) {
      _geladen = true;
      _statusLaden();
    }
  }

  Future<void> _statusLaden() async {
    try {
      final s = await apiVon(context).status();
      if (mounted) setState(() => _status = s);
    } catch (_) {}
  }

  Future<void> _verbindungPruefen() async {
    setState(() => _prueft = true);
    final api = apiVon(context);
    await api.verbindungFinden();
    await api.adressenAbgleichen();
    await _statusLaden();
    if (mounted) setState(() => _prueft = false);
  }

  @override
  Widget build(BuildContext context) {
    final api = apiVon(context);
    final t = Theme.of(context);
    final verbunden = api.basis != null;
    final farbe = verbunden ? Plaettchen.gruen : Plaettchen.grau;
    final s = _status;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Server'))),
      body: RefreshIndicator(
        onRefresh: _verbindungPruefen,
        child: ListView(padding: const EdgeInsets.only(top: 8, bottom: 32), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(color: farbe.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(22)),
                child: Icon(verbunden ? Icons.dns_rounded : Icons.cloud_off_rounded, size: 38, color: farbe),
              ),
              const SizedBox(height: 10),
              Text(verbunden ? tr('Verbunden') : tr('Nicht verbunden'),
                  style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text(api.basis ?? tr('Weder Heimnetz noch Tailscale erreichbar'),
                  textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: _prueft ? null : _verbindungPruefen,
                icon: _prueft
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
                label: Text(tr('Neu verbinden')),
              ),
            ]),
          ),
          if (s != null)
            EinstellGruppe(titel: tr('Auf dem NAS'), kinder: [
              EinstellZeile(symbol: Icons.dns_outlined, farbe: Plaettchen.blau, titel: tr('Server-Version'), wert: s.version),
              EinstellZeile(
                  symbol: Icons.photo_library_outlined, farbe: Plaettchen.rosa, titel: tr('Fotos und Videos'), wert: '${s.medien}'),
              EinstellZeile(symbol: Icons.storage_outlined, farbe: Plaettchen.tuerkis, titel: tr('Belegt'), wert: _groesse(s.bytes)),
              if (s.update != null)
                EinstellZeile(
                  symbol: Icons.system_update_outlined,
                  farbe: Plaettchen.orange,
                  titel: tr('Update verfügbar'),
                  text: tr('Version {v}: in Unraid beim Container auf «Update» tippen.', {'v': s.update}),
                ),
            ]),
          EinstellGruppe(
            titel: tr('Adressen'),
            fuss: tr('Pictscher probiert diese Adressen der Reihe nach: zuerst im Heimnetz, unterwegs über Tailscale.'),
            kinder: [
              for (final a in api.speicher.adressen)
                EinstellZeile(
                  symbol: a == api.basis ? Icons.check_rounded : Icons.link,
                  farbe: a == api.basis ? Plaettchen.gruen : Plaettchen.grau,
                  titel: a,
                  text: a == api.basis ? tr('Wird gerade benutzt') : null,
                ),
            ],
          ),
          if (verbunden)
            EinstellGruppe(kinder: [
              EinstellZeile(
                symbol: Icons.open_in_browser,
                farbe: Plaettchen.blau,
                titel: tr('Im Browser öffnen'),
                text: tr('Alle Funktionen, auch für Admins'),
                onTap: () => linkOeffnen(api.basis!),
              ),
            ]),
        ]),
      ),
    );
  }
}

/// Sprache wählen. Jede Sprache in ihr selbst benannt: so findet man sie auch,
/// wenn man die aktuelle nicht versteht.
class SpracheSeite extends StatefulWidget {
  const SpracheSeite({super.key});

  @override
  State<SpracheSeite> createState() => _SpracheSeiteState();
}

class _SpracheSeiteState extends State<SpracheSeite> {
  Future<void> _waehlen(String wahl) async {
    await spracheEinstellen(wahl);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget zeile(String wert, String name, String? text) => InkWell(
          onTap: () => _waehlen(wert),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                  if (text != null)
                    Text(text, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ]),
              ),
              if (spracheEinstellung == wert) Icon(Icons.check_rounded, color: t.colorScheme.primary),
            ]),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr('Sprache'))),
      body: ListView(padding: const EdgeInsets.only(top: 8), children: [
        EinstellGruppe(kinder: [
          zeile('auto', tr('Automatisch'), tr('Wie das Handy eingestellt ist')),
          for (final s in Sprache.values) zeile(s.name, sprachNamen[s]!, null),
        ]),
      ]),
    );
  }
}
