<p align="center"><img src="brand/assets/logo.svg" alt="pictscher" width="320"></p>

<p align="center"><b>Your photos. Your folders. Your server.</b></p>

<p align="center"><b>English</b> · <a href="README.de.md">Deutsch</a></p>

Pictscher is a self-hosted photo system for NAS and home servers: web interface, Android app with backup, **real folders and subfolders right on disk**, face recognition and AI search, all running locally.

<p align="center">
  <a href="https://github.com/blauersamtt/pictscher/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/blauersamtt/pictscher?label=release&color=FF8A3D"></a>
  <a href="LICENSE"><img alt="License: AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-NAS%20%C2%B7%20Web%20%C2%B7%20Android-555">
  <a href="https://zerokool.ch/en/projekte/pictscher/"><img alt="Project page" src="https://img.shields.io/badge/zerokool.ch-project%20page-36D6FF"></a>
</p>

> **Status:** live and in daily use · stage 3 (AI). Latest version under [Releases](https://github.com/blauersamtt/pictscher/releases/latest).

<p align="center">
  <img src="docs/bilder/pictscher-ordner.webp" width="62%" alt="Folders on the left like in Explorer, the path at the top">
  <img src="docs/bilder/pictscher-anmelden.webp" width="34%" alt="Sign-in on the web interface">
</p>

## What makes Pictscher different

- **Folders first.** Create, move and rename folders and subfolders right in Pictscher. Each one is a real folder on your NAS.
- **Originals stay untouched.** Edits go into `.xmp` sidecar files that Lightroom and digiKam can read too.
- **Everything local.** Faces, pets, search in plain words, text in images, map. Nothing goes to the cloud.
- **Runs on modest NAS too.** At least 2 cores and 4 GB RAM. In the background Pictscher works gently with pauses, videos are converted by the graphics unit (Intel QuickSync, AMD). The AI can be moved to a stronger PC.
- **TV and projector.** Slideshow with crossfades in 4K, controlled with the remote, Android app on Android TV too.

## Download

| | |
|---|---|
| **Android app** | [Pictscher APK](https://zerokool.ch/pictscher.apk) or from the [latest release](https://github.com/blauersamtt/pictscher/releases/latest) |
| **Server for your NAS** | Docker images `ghcr.io/blauersamtt/pictscher` and `ghcr.io/blauersamtt/pictscher-ki`, see installation below |
| **Everything in one place** | [zerokool.ch/en/projekte/pictscher](https://zerokool.ch/en/projekte/pictscher/) with checksums and a guide |

## Install

Pictscher is only reachable on your home network and through a VPN like Tailscale, never openly on the internet.

**With Docker** (Synology, TrueNAS, any Linux server):

```sh
curl -fsSL https://raw.githubusercontent.com/blauersamtt/pictscher/main/docker/install.sh | sh
```

The script asks for your photo folder, creates [`docker-compose.yml`](docker/docker-compose.yml) plus `.env` and starts Pictscher. The database is built into the Pictscher container (stored in the data folder), so there is no separate database container. Then open `http://<NAS-address>:3210`: a wizard guides you through the setup.

**Unraid:** step-by-step guide in [`docs/UNRAID.md`](docs/UNRAID.md) (German), templates in [`docker/unraid/`](docker/unraid/).

**AI:** Pictscher recognizes faces on its own, even without AI (it downloads about 40 MB of models once). Search in plain words, text in images and more accurate face recognition (including small faces in group photos) are handled by the extra container `pictscher-ki` (already included in the compose file). It downloads about 1 GB of models on first start and needs no internet after that. With an Nvidia graphics card, use the image `pictscher-ki:latest-gpu`. Several AI addresses in `PZ_KI_URL` (comma-separated) let a stronger PC help out: when it's on, it does the work, otherwise the NAS does.

**Security:** `install.sh` creates a random `PZ_KI_SCHLUESSEL` so only Pictscher can use the AI; set the same key in both containers if you install by hand (Unraid: field *KI-Schlüssel*). If the first setup is opened from outside the home network or through a proxy, Pictscher asks for a one-time setup code shown in the server log (`docker logs pictscher`). Uploads are limited to `PZ_MAX_DATEI_GB` (default 20) per file.

**Update:** `docker compose pull && docker compose up -d`. Pictscher shows new versions in the settings.

## Contents

| Folder | Contents |
|---|---|
| [`server/`](server/) | Server (TypeScript, Fastify, PostgreSQL) |
| [`web/`](web/) | Web interface (SvelteKit) |
| [`ki/`](ki/) | AI service (Python, ONNX): faces, image search, text recognition |
| [`app/`](app/) | Android app (Flutter) |
| [`docker/`](docker/) | Compose file, install script, Unraid template |
| [`docs/KONZEPT.md`](docs/KONZEPT.md) | The full concept (German) |
| [`brand/`](brand/) | Brandbook (`brand/index.html`), logo, app icon, design tokens |

The code and the interface are written in German first (`ki` = AI, `ordner` = folder); the app and the web interface are available in English too.

## Development

```sh
npm install
npm run dev:db       # local Postgres database without Docker
npm run dev:server   # server on port 3210
npm run dev:web      # web interface with hot reload on port 5173
npm run orte -w server   # download the place list (GeoNames) once
# AI: cd ki && python -m venv .venv && .venv/bin/pip install -r requirements.txt
#     PZ_KI_MODELLE=../.dev/modelle .venv/bin/python -m pictscher_ki.main   (port 3003, PZ_KI_URL=http://localhost:3003)
npm test             # tests (API tests with PZ_TEST_DATENBANK_URL)
```

View the brandbook locally:

```sh
python -m http.server 8765
# then open http://localhost:8765/brand/
```

## Roadmap

0. **Brand:** brandbook, logo, app icon ✓
1. **Server and web:** real folders, upload, users and permissions, installation, Unraid template ✓
2. **Android app:** viewing, backup, managing folders ✓
3. **AI:** faces, search in plain words, text, map, places, duplicates, AI helper ← *now* (pets as their own groups are next)
4. **The rest:** PhotoPrism import, albums, trash, memories, editing, OIDC

## License

[AGPL-3.0](LICENSE) © Blauersamt · a project by [zerokool.ch](https://zerokool.ch)

Models and data used (all free to use, commercially too):

| What | Source | License |
|---|---|---|
| Image search (multilingual CLIP, XLM-RoBERTa ViT-B/32) | LAION / OpenCLIP, ONNX version by Immich | MIT |
| Finding faces (YuNet) | OpenCV Zoo | MIT |
| Recognising faces (SFace) | OpenCV Zoo | Apache 2.0 |
| Text in images (RapidOCR / PP-OCR) | RapidAI, PaddleOCR | Apache 2.0 |
| Place names (cities1000) | [GeoNames](https://www.geonames.org) | CC BY 4.0 |
| Map | © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, [Leaflet](https://leafletjs.com) | ODbL, BSD-2 |
