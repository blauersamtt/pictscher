<p align="center"><img src="brand/assets/logo.svg" alt="pictscher" width="320"></p>

<p align="center"><b>Deine Fotos. Deine Ordner. Dein Server.</b></p>

<p align="center"><a href="README.md">English</a> · <b>Deutsch</b></p>

Pictscher ist ein selbst gehostetes Fotosystem für NAS und Heimserver: Weboberfläche, Android-App mit Backup, **echte Ordner und Unterordner direkt im System**, Gesichtserkennung und KI-Suche, alles lokal.

<p align="center">
  <a href="https://github.com/blauersamtt/pictscher/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/blauersamtt/pictscher?label=release&color=FF8A3D"></a>
  <a href="LICENSE"><img alt="Lizenz: AGPL-3.0" src="https://img.shields.io/badge/lizenz-AGPL--3.0-blue"></a>
  <img alt="Plattformen" src="https://img.shields.io/badge/plattformen-NAS%20%C2%B7%20Web%20%C2%B7%20Android-555">
  <a href="https://zerokool.ch/projekte/pictscher/"><img alt="Projektseite" src="https://img.shields.io/badge/zerokool.ch-projektseite-36D6FF"></a>
</p>

> **Status:** live und im Alltag in Gebrauch · Stufe 3 (KI). Aktuelle Version unter [Releases](https://github.com/blauersamtt/pictscher/releases/latest).

<p align="center">
  <img src="docs/bilder/pictscher-ordner.webp" width="62%" alt="Ordner links wie im Explorer, oben der Pfad">
  <img src="docs/bilder/pictscher-anmelden.webp" width="34%" alt="Anmeldung in der Weboberfläche">
</p>

## Was Pictscher anders macht

- **Ordner zuerst.** Ordner und Unterordner legst du direkt in Pictscher an, verschiebst und benennst sie um. Jeder ist ein echter Ordner auf deinem NAS.
- **Originale bleiben unangetastet.** Änderungen landen in `.xmp`-Begleitdateien, lesbar auch für Lightroom und digiKam.
- **Alles lokal.** Gesichter, Haustiere, Suche in Worten, Text in Bildern, Karte. Nichts geht in die Cloud.
- **Läuft auch auf schwachen NAS.** Mindestens 2 Kerne und 4 GB RAM. Im Hintergrund rechnet Pictscher sanft mit Pausen, Videos wandelt die Grafikeinheit um (Intel QuickSync, AMD). Die KI kann auf einen stärkeren PC ausgelagert werden.
- **Fernseher und Beamer.** Diashow mit Überblendung in 4K, Bedienung mit der Fernbedienung, Android-App auch auf Android TV.

## Herunterladen

| | |
|---|---|
| **Android-App** | [Pictscher-APK](https://zerokool.ch/pictscher.apk) oder aus dem [neuesten Release](https://github.com/blauersamtt/pictscher/releases/latest) |
| **Server fürs NAS** | Docker-Images `ghcr.io/blauersamtt/pictscher` und `ghcr.io/blauersamtt/pictscher-ki`, Installation siehe unten |
| **Alles an einem Ort** | [zerokool.ch/projekte/pictscher](https://zerokool.ch/projekte/pictscher/) mit Prüfsummen und Anleitung |

## Installieren

Pictscher ist nur im Heimnetz und über ein VPN wie Tailscale erreichbar, nie offen im Internet.

**Mit Docker** (Synology, TrueNAS, jeder Linux-Server):

```sh
curl -fsSL https://raw.githubusercontent.com/blauersamtt/pictscher/main/docker/install.sh | sh
```

Das Skript fragt nach dem Fotoordner, legt [`docker-compose.yml`](docker/docker-compose.yml) samt `.env` an und startet Pictscher mit seiner Datenbank. Danach `http://<NAS-Adresse>:3210` öffnen: Ein Assistent führt durch die Einrichtung.

**Unraid:** Schritt-für-Schritt-Anleitung in [`docs/UNRAID.md`](docs/UNRAID.md), Vorlagen in [`docker/unraid/`](docker/unraid/).

**KI:** Gesichter erkennt Pictscher auch ohne KI selbst (lädt dafür einmal rund 40 MB Modelle). Die Suche in Worten, Text in Bildern und die genauere Gesichtserkennung (auch kleine Gesichter in Gruppenfotos) übernimmt der Zusatz-Container `pictscher-ki` (in der Compose-Datei schon dabei). Er lädt beim ersten Start rund 1 GB Modelle und braucht danach kein Internet. Mit Nvidia-Grafikkarte das Image `pictscher-ki:latest-gpu` nehmen. Mehrere KI-Adressen in `PZ_KI_URL` (mit Komma) erlauben einen stärkeren PC als Helfer: Ist er an, rechnet er, sonst das NAS.

**Sicherheit:** `install.sh` erzeugt einen zufälligen `PZ_KI_SCHLUESSEL`, damit nur Pictscher die KI benutzen kann; bei Installation von Hand in beiden Containern denselben Schlüssel setzen (Unraid: Feld *KI-Schlüssel*). Wird die erste Einrichtung von ausserhalb des Heimnetzes oder über einen Proxy geöffnet, fragt Pictscher nach einem Einmal-Code aus dem Server-Protokoll (`docker logs pictscher`). Hochgeladene Dateien sind auf `PZ_MAX_DATEI_GB` (Standard 20) begrenzt.

**Aktualisieren:** `docker compose pull && docker compose up -d`. Pictscher meldet neue Versionen in den Einstellungen.

## Inhalt

| Ordner | Inhalt |
|---|---|
| [`server/`](server/) | Server (TypeScript, Fastify, PostgreSQL) |
| [`web/`](web/) | Weboberfläche (SvelteKit) |
| [`ki/`](ki/) | KI-Dienst (Python, ONNX): Gesichter, Bildsuche, Texterkennung |
| [`app/`](app/) | Android-App (Flutter) |
| [`docker/`](docker/) | Compose-Datei, Installationsskript, Unraid-Vorlage |
| [`docs/KONZEPT.md`](docs/KONZEPT.md) | Das vollständige Konzept |
| [`brand/`](brand/) | Brandbook (`brand/index.html`), Logo, App-Icon, Design-Tokens |

## Entwickeln

```sh
npm install
npm run dev:db       # lokale Postgres-Datenbank ohne Docker
npm run dev:server   # Server auf Port 3210
npm run dev:web      # Weboberfläche mit Hot-Reload auf Port 5173
npm run orte -w server   # Ortsliste (GeoNames) einmal herunterladen
# KI: cd ki && python -m venv .venv && .venv/bin/pip install -r requirements.txt
#     PZ_KI_MODELLE=../.dev/modelle .venv/bin/python -m pictscher_ki.main   (Port 3003, PZ_KI_URL=http://localhost:3003)
npm test             # Tests (API-Tests mit PZ_TEST_DATENBANK_URL)
```

Brandbook lokal ansehen:

```sh
python -m http.server 8765
# dann http://localhost:8765/brand/ öffnen
```

## Fahrplan

0. **Marke:** Brandbook, Logo, App-Icon ✓
1. **Server und Web:** echte Ordner, Upload, Benutzer und Rechte, Installation, Unraid-Vorlage ✓
2. **Android-App:** Ansehen, Backup, Ordner verwalten ✓
3. **KI:** Gesichter, Suche in Worten, Text, Karte, Orte, Duplikate, KI-Helfer ← *jetzt* (Haustiere als eigene Gruppen folgen)
4. **Rest:** PhotoPrism-Import, Alben, Papierkorb, Erinnerungen, Bearbeiten, OIDC

## Lizenz

[AGPL-3.0](LICENSE) © Blauersamt · ein Projekt von [zerokool.ch](https://zerokool.ch)

Verwendete Modelle und Daten (alle frei nutzbar, auch kommerziell):

| Was | Quelle | Lizenz |
|---|---|---|
| Bildsuche (mehrsprachiges CLIP, XLM-RoBERTa ViT-B/32) | LAION / OpenCLIP, ONNX-Fassung von Immich | MIT |
| Gesichter finden (YuNet) | OpenCV Zoo | MIT |
| Gesichter erkennen (SFace) | OpenCV Zoo | Apache 2.0 |
| Text in Bildern (RapidOCR / PP-OCR) | RapidAI, PaddleOCR | Apache 2.0 |
| Ortsnamen (cities1000) | [GeoNames](https://www.geonames.org) | CC BY 4.0 |
| Karte | © [OpenStreetMap](https://www.openstreetmap.org/copyright)-Mitwirkende, [Leaflet](https://leafletjs.com) | ODbL, BSD-2 |
