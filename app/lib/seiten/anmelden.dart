// Erster Start: Server-Adresse, Benutzername, Passwort.
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../sprache.dart';
import '../ui.dart';

class AnmeldeSeite extends StatefulWidget {
  const AnmeldeSeite({super.key, required this.angemeldet});
  final VoidCallback angemeldet;

  @override
  State<AnmeldeSeite> createState() => _AnmeldeSeiteState();
}

class _AnmeldeSeiteState extends State<AnmeldeSeite> {
  final _adresse = TextEditingController();
  final _name = TextEditingController();
  final _passwort = TextEditingController();
  bool _laeuft = false;
  String? _fehler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bekannt = apiVon(context).speicher.adressen;
    if (_adresse.text.isEmpty && bekannt.isNotEmpty) _adresse.text = bekannt.first;
  }

  Future<void> _anmelden() async {
    if (_adresse.text.trim().isEmpty || _name.text.trim().isEmpty || _passwort.text.isEmpty) {
      setState(() => _fehler = tr('Bitte alle drei Felder ausfüllen.'));
      return;
    }
    setState(() {
      _laeuft = true;
      _fehler = null;
    });
    try {
      await apiVon(context).anmelden(_adresse.text, _name.text.trim(), _passwort.text);
      widget.angemeldet();
    } on ApiFehler catch (f) {
      setState(() => _fehler = f.meldung);
    } finally {
      if (mounted) setState(() => _laeuft = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset('assets/zeichen.png', width: 56, height: 56),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(tr('Willkommen bei Pictscher'),
                      style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(tr('Verbinde die App mit deinem NAS. Die Adresse ist dieselbe, mit der du Pictscher im Browser öffnest.'),
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _adresse,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: tr('Adresse'), hintText: '192.168.1.20:3210'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _name,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.username],
                    decoration: InputDecoration(labelText: tr('Benutzername')),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passwort,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(labelText: tr('Passwort')),
                    onSubmitted: (_) => _anmelden(),
                  ),
                  if (_fehler != null) ...[
                    const SizedBox(height: 12),
                    Text(_fehler!, style: TextStyle(color: t.colorScheme.error)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _laeuft ? null : _anmelden,
                    child: _laeuft
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(tr('Anmelden')),
                  ),
                  const SizedBox(height: 16),
                  Text(
                      tr('Unterwegs verbindet sich die App automatisch über Tailscale, wenn die Adresse in Pictscher unter Einstellungen › Erreichbarkeit eingetragen ist.'),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
