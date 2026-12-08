<p align="center"><img src="brand/assets/logo.svg" alt="pictscher" width="320"></p>

<p align="center"><b>Deine Fotos. Deine Ordner. Dein Server.</b></p>

Pictscher ist ein selbst gehostetes Fotosystem für NAS und Heimserver: Weboberfläche, Android-App mit Backup, **echte Ordner und Unterordner direkt im System**, Gesichtserkennung und KI-Suche, alles lokal.

> **Status:** in Arbeit · Stufe 0 (Marke). Noch nicht installierbar.

## Was Pictscher anders macht

- **Ordner zuerst.** Ordner und Unterordner legst du direkt in Pictscher an, verschiebst und benennst sie um. Jeder ist ein echter Ordner auf deinem NAS.
- **Originale bleiben unangetastet.** Änderungen landen in `.xmp`-Begleitdateien, lesbar auch für Lightroom und digiKam.
- **Alles lokal.** Gesichter, Haustiere, Suche in Worten, Text in Bildern, Karte. Nichts geht in die Cloud.
- **Läuft auch auf schwachen NAS.** Mindestens 2 Kerne und 4 GB RAM. Die KI kann auf einen stärkeren PC ausgelagert werden.

## Inhalt

| Ordner | Inhalt |
|---|---|
| [`docs/KONZEPT.md`](docs/KONZEPT.md) | Das vollständige Konzept |
| [`brand/`](brand/) | Brandbook (`brand/index.html`), Logo, App-Icon, Design-Tokens |

Brandbook lokal ansehen:

```sh
python -m http.server 8765
# dann http://localhost:8765/brand/ öffnen
```

## Fahrplan

0. **Marke:** Brandbook, Logo, App-Icon ← *jetzt*
1. **Server und Web:** echte Ordner, Upload, Benutzer und Rechte, Installation, Unraid-Vorlage
2. **Android-App:** Ansehen, Backup, Ordner verwalten
3. **KI:** Gesichter, Haustiere, Suche, Text, Karte, Duplikate
4. **Rest:** PhotoPrism-Import, Alben, Papierkorb, Erinnerungen, Bearbeiten, OIDC

## Lizenz

[AGPL-3.0](LICENSE) © Blauersamt · ein Projekt von [zerokool.ch](https://zerokool.ch)
