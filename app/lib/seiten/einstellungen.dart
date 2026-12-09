// «Mehr»: Konto, Verbindung, Sprache, Abmelden.
import 'package:material_ui/material_ui.dart';

import '../galerie/handy.dart' show linkOeffnen;
import '../backup/dienst.dart';
import '../main.dart';
import '../sprache.dart';
import '../ui.dart';

class EinstellungenSeite extends StatefulWidget {
  const EinstellungenSeite({super.key});

  @override
  State<EinstellungenSeite> createState() => _EinstellungenSeiteState();
}

class _EinstellungenSeiteState extends State<EinstellungenSeite> {
  bool _prueft = false;

  Future<void> _verbindungPruefen() async {
    setState(() => _prueft = true);
    final api = apiVon(context);
    await api.verbindungFinden();
    await api.adressenAbgleichen();
    if (mounted) setState(() => _prueft = false);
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

  Future<void> _spracheWaehlen(String? wahl) async {
    if (wahl == null) return;
    await spracheEinstellen(wahl);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final api = apiVon(context);
    final b = api.speicher.benutzer;
    final t = Theme.of(context);
    final adressen = api.speicher.adressen;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Mehr'))),
      body: ListView(children: [
        if (b != null)
          ListTile(
            leading: CircleAvatar(child: Text(b.anzeigename.isEmpty ? '?' : b.anzeigename[0].toUpperCase())),
            title: Text(b.anzeigename, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('@${b.benutzername}${b.istAdmin ? ' · ${tr('Admin')}' : ''}'),
          ),
        const Divider(),
        ListTile(
          leading: Icon(api.basis == null ? Icons.cloud_off_outlined : Icons.lan_outlined),
          title: Text(api.basis == null ? tr('Nicht verbunden') : tr('Verbunden')),
          subtitle: Text(api.basis ?? tr('Weder Heimnetz noch Tailscale erreichbar')),
          trailing: _prueft
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : IconButton(tooltip: tr('Neu verbinden'), icon: const Icon(Icons.refresh), onPressed: _verbindungPruefen),
        ),
        if (adressen.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
            child: Text('${tr('Bekannte Adressen:')}\n${adressen.join('\n')}',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.translate),
          title: Text(tr('Sprache')),
          trailing: DropdownButton<String>(
            value: spracheEinstellung,
            underline: const SizedBox.shrink(),
            onChanged: _spracheWaehlen,
            items: [
              DropdownMenuItem(value: 'auto', child: Text(tr('Automatisch'))),
              // Jede Sprache in ihr selbst benannt: so findet man sie auch, wenn man die aktuelle nicht versteht
              for (final s in Sprache.values) DropdownMenuItem(value: s.name, child: Text(sprachNamen[s]!)),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.logout),
          title: Text(tr('Abmelden')),
          onTap: _abmelden,
        ),
        const SizedBox(height: 24),
        Center(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => linkOeffnen('https://zerokool.ch'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.asset('assets/zerokool.png', width: 18, height: 18)),
                const SizedBox(width: 6),
                Text(tr('Pictscher · ein zerokool-Projekt'),
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
