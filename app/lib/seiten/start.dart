// Hauptansicht mit vier Reitern: Fotos (Handy und NAS), Ordner, Backup, Mehr.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../sprache.dart';
import 'backup.dart';
import 'einstellungen.dart';
import 'ordner.dart';
import 'zeitleiste.dart';

class StartSeite extends StatefulWidget {
  const StartSeite({super.key});

  @override
  State<StartSeite> createState() => _StartSeiteState();
}

class _StartSeiteState extends State<StartSeite> {
  int _reiter = 0;
  final _ordnerNavigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Zurück-Taste: erst im Ordner-Stapel zurück, dann zum ersten Reiter, dann App schliessen
      canPop: false,
      onPopInvokedWithResult: (hatGepoppt, _) {
        if (hatGepoppt) return;
        if (_reiter == 1 && (_ordnerNavigator.currentState?.canPop() ?? false)) {
          _ordnerNavigator.currentState!.pop();
        } else if (_reiter != 0) {
          setState(() => _reiter = 0);
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: IndexedStack(index: _reiter, children: [
          const ZeitleisteSeite(),
          Navigator(
            key: _ordnerNavigator,
            onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const BereicheSeite()),
          ),
          const BackupSeite(),
          const EinstellungenSeite(),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _reiter,
          onDestinationSelected: (i) {
            // Nochmal auf «Ordner» tippen: zurück zur Übersicht
            if (i == 1 && _reiter == 1) _ordnerNavigator.currentState?.popUntil((r) => r.isFirst);
            setState(() => _reiter = i);
          },
          destinations: [
            NavigationDestination(icon: const Icon(Icons.photo_library_outlined), selectedIcon: const Icon(Icons.photo_library), label: tr('Fotos')),
            NavigationDestination(icon: const Icon(Icons.folder_outlined), selectedIcon: const Icon(Icons.folder), label: tr('Ordner')),
            NavigationDestination(icon: const Icon(Icons.backup_outlined), selectedIcon: const Icon(Icons.backup), label: tr('Backup')),
            NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings), label: tr('Mehr')),
          ],
        ),
      ),
    );
  }
}
