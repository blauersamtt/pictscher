<p align="center"><img src="brand/assets/logo.svg" alt="pictscher" width="320"></p>

<p align="center"><b>Deine Fotos. Deine Ordner. Dein Server.</b></p>

Pictscher ist ein selbst gehostetes Fotosystem für NAS und Heimserver: Weboberfläche, Android-App mit Backup, **echte Ordner und Unterordner direkt im System**, Gesichtserkennung und KI-Suche, alles lokal.

> **Status:** in Arbeit · Stufe 1 (Server und Web). Erste Testversion, noch kein offizielles Release.

## Was Pictscher anders macht

- **Ordner zuerst.** Ordner und Unterordner legst du direkt in Pictscher an, verschiebst und benennst sie um. Jeder ist ein echter Ordner auf deinem NAS.
- **Originale bleiben unangetastet.** Änderungen landen in `.xmp`-Begleitdateien, lesbar auch für Lightroom und digiKam.
- **Alles lokal.** Gesichter, Haustiere, Suche in Worten, Text in Bildern, Karte. Nichts geht in die Cloud.
- **Läuft auch auf schwachen NAS.** Mindestens 2 Kerne und 4 GB RAM. Die KI kann auf einen stärkeren PC ausgelagert werden.

## Installieren

Pictscher ist nur im Heimnetz und über ein VPN wie Tailscale erreichbar, nie offen im Internet.

**Mit Docker** (Synology, TrueNAS, jeder Linux-Server):

```sh
curl -fsSL https://raw.githubusercontent.com/blauersamtt/pictscher/main/docker/install.sh | sh
```

Das Skript fragt nach dem Fotoordner, legt [`docker-compose.yml`](docker/docker-compose.yml) samt `.env` an und startet Pictscher mit seiner Datenbank. Danach `http://<NAS-Adresse>:3210` öffnen: Ein Assistent führt durch die Einrichtung.

**Unraid:** Schritt-für-Schritt-Anleitung in [`docs/UNRAID.md`](docs/UNRAID.md), Vorlage in [`docker/unraid/pictscher.xml`](docker/unraid/pictscher.xml).

**Aktualisieren:** `docker compose pull && docker compose up -d`. Pictscher meldet neue Versionen in den Einstellungen.

## Inhalt

| Ordner | Inhalt |
|---|---|
| [`server/`](server/) | Server (TypeScript, Fastify, PostgreSQL) |
| [`web/`](web/) | Weboberfläche (SvelteKit) |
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
2. **Android-App:** Ansehen, Backup, Ordner verwalten ← *jetzt*
3. **KI:** Gesichter, Haustiere, Suche, Text, Karte, Duplikate
4. **Rest:** PhotoPrism-Import, Alben, Papierkorb, Erinnerungen, Bearbeiten, OIDC

## Lizenz

[AGPL-3.0](LICENSE) © Blauersamt · ein Projekt von [zerokool.ch](https://zerokool.ch)
