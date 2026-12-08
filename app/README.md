# Pictscher für Android

Die App zu Pictscher: Fotos und Videos vom NAS ansehen, Ordner verwalten und das Handy automatisch sichern.

## Was sie kann

- **Ordner:** echte Ordner und Unterordner durchblättern, anlegen, umbenennen, verschieben, löschen; Fotos auswählen, verschieben, löschen und vom Handy hochladen
- **Zeitleiste:** alle Fotos nach Monaten, endlos weiterladend
- **Betrachter:** wischen, zoomen (Doppeltippen), Videos abspielen, Favoriten
- **Backup:** gewählte Alben laufen etwa alle 15 Minuten im Hintergrund aufs NAS, auch bei geschlossener App. Regeln für WLAN und mobile Daten (immer, nur beim Laden, nie). Ziel und Sortierung nach Jahr/Monat pro Album wählbar. Bereits gesicherte Fotos lassen sich auf dem Handy löschen.
- **Verbindung:** merkt sich Heimnetz- und Tailscale-Adresse und nimmt automatisch die, die gerade erreichbar ist

## Installieren

Die APK aus dem neuesten Lauf von *Android-App* unter GitHub Actions herunterladen (Abschnitt *Artifacts*) und auf dem Handy öffnen. Beim ersten Start die Adresse des Servers eingeben, zum Beispiel `192.168.1.165` (Port 3210 wird ergänzt).

## Entwickeln

```sh
flutter pub get
flutter analyze
flutter test
flutter run            # auf Emulator oder angeschlossenem Handy
flutter build apk      # APK in build/app/outputs/flutter-apk/
```

Im Emulator erreicht die App den Entwicklungsserver unter `10.0.2.2`.

Unter Windows mit langen Pfaden hilft ein kurzes Laufwerk: `subst P: <Projektordner>` und dann aus `P:\app` bauen.
