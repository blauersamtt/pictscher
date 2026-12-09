# Pictscher – Konzept

> Deine Fotos. Deine Ordner. Dein Server.

Selbst gehostetes Fotosystem für NAS und Heimserver: Weboberfläche, Android-App mit Backup, **echte Ordner und Unterordner direkt im System**, Gesichtserkennung und KI-Suche, alles lokal.
Ein zerokool-Projekt, Open Source unter AGPL-3.0.

Stand: 8. Dezember 2026, Ergebnis der Ausarbeitung (Fragen Q1–Q39).

---

## 1. Warum Pictscher

Immich, PhotoPrism & Co. haben drei Schwächen, die Pictscher besser machen soll:

1. **Ordner:** In Immich lassen sich Ordner nur ansehen, nicht anlegen oder verschieben. Bei Pictscher sind Ordner der Kern.
2. **Design und UI:** ruhig, bildfokussiert, durchdacht.
3. **Ordnung:** echte Ordner auf der Festplatte, nichts versteckt in einer Datenbank.

## 2. Grundprinzipien

- **Das Dateisystem ist die Wahrheit.** Jeder Ordner im System ist ein echter Ordner auf dem NAS, 1:1. Die Datenbank ist nur ein Index.
- **Originale werden nie verändert.** Änderungen (Drehen, Zuschnitt, Datum, Ort, Beschreibung) landen in der Datenbank und in einer `.xmp`-Begleitdatei neben dem Foto, lesbar auch von Lightroom und digiKam.
- **Alles lokal.** Die KI läuft auf eigener Hardware. Einzige Ausnahme: Kartenkacheln von OpenStreetMap, dabei werden keine Fotodaten übertragen.
- **Nicht öffentlich im Internet.** Zugriff nur über das Heimnetz und VPN (Tailscale/WireGuard). Beide Adressen sind eintragbar, die App wechselt automatisch.
- **Läuft auch auf schwachen Geräten.** Ordner, Fotos und Backup funktionieren immer voll, die KI passt sich der Hardware an.

## 3. Benutzer und Rechte

- Admin plus eingeladene Benutzer (Familie und wen du willst).
- Jeder hat einen **privaten Bereich**, dazu gibt es **freigegebene Ordner**.
- Rechte pro Person und Ordner: *ansehen*, *hochladen*, *bearbeiten/löschen*. Sie werden an Unterordner vererbt, und jeder Besitzer gibt seine Ordner selbst frei.
- Speicherlimit pro Benutzer optional, gedacht für eingeladene Fremde.
- Anmeldung mit Benutzername und Passwort, Passkey/Fingerabdruck und optional OIDC (Authentik o. Ä.). Die App bleibt angemeldet.

## 4. Ordner und Bibliothek

**Aufbau auf der Festplatte (Standard):**
```
Bibliothek/
├── Benutzer/
│   ├── Anna/        (privat)
│   └── Ben/         (privat)
└── Familie/         (gemeinsam)
```
Zusätzlich kann der Admin **beliebige weitere Ordner einbinden** (z. B. die bestehenden PhotoPrism-Ordner) und Personen zuweisen. Bestehende Ordner bleiben, wo sie sind.

**Im System:**
- Ordner und Unterordner beliebig tief anlegen, umbenennen, verschieben und löschen, im Web und in der App.
- Fotos per Mehrfachauswahl in Ordner verschieben, inklusive Sortieransicht für Neuzugänge.
- Ganze Ordner im Web per Drag & Drop hochladen, die Struktur bleibt erhalten.
- Ordner oder Auswahl als ZIP herunterladen.

**Änderungen ausserhalb des Systems** (Windows-Explorer, SMB): Eine Dateiüberwachung erkennt sie sofort, dazu läuft nachts eine Vollprüfung. Verschobene Fotos werden über ihren **Fingerabdruck** wiedererkannt. Gesichter, Favoriten und Alben bleiben dabei erhalten.

**Alben** sind zusätzlich zu den Ordnern Sammlungen quer durch die Bibliothek, ohne Kopien. Ordner und Alben sind im UI klar getrennt.

**Löschen:** 30 Tage Papierkorb.

**Duplikate:** Bereits vorhandene Fotos werden beim Upload und beim Backup erkannt und nicht nochmals gespeichert. Eine eigene Ansicht zeigt doppelte und sehr ähnliche Fotos zum Aufräumen.

## 5. Medien

Alles: JPEG, PNG, HEIC/HEIF, WebP, AVIF, GIF, RAW-Formate, Videos (inkl. HEVC) und Motion/Live Photos.
Vorschaubilder und Videoumwandlung für den Browser laufen mit Hardware-Beschleunigung, wo vorhanden (Intel QuickSync, Nvidia, VAAPI).

## 6. Oberfläche (Web)

- **Startseite: Ordner**, mit Ordner-Seitenleiste wie im Finder/Explorer. **Zweite Ansicht: Zeitleiste** nach Datum.
- Weitere Ansichten: Personen, Haustiere, Karte, Alben, Suche, Favoriten, „Heute vor X Jahren“, Duplikate, Papierkorb.
- Bearbeiten: drehen, zuschneiden, Datum und Ort korrigieren. Keine Filter; dafür gibt es Lightroom & Co.
- Favoriten, Sterne-Bewertung, eigene Schlagwörter, Diashow.
- Stil ruhig und bildfokussiert (Richtung Apple Fotos). Hell/Dunkel nach System, Deutsch und Englisch.
- Einrichtungs-Assistent beim ersten Start: Admin anlegen, Bibliotheksordner wählen, Netzwerke eintragen (Heimnetz, Tailscale), KI-Helfer verbinden.
- Hinweis „Update verfügbar“ im UI. Vor jedem Datenbank-Umbau wird automatisch gesichert.

## 7. Android-App

- Technik: Flutter (iOS später möglich).
- **Ansehen:** Ordner, Zeitleiste, Personen, Suche usw. wie im Web. Vorschauen werden zwischengespeichert, ganze Ordner lassen sich offline verfügbar machen.
- **Ordner verwalten:** anlegen, verschieben, umbenennen, auch in der App.
- **Backup:**
  - Pro Handy-Album (Kamera, WhatsApp, Screenshots …) ist ein Zielordner wählbar. Standard ist `Benutzer/<Name>/Handy/<Jahr>/<Monat>/`.
  - Regeln getrennt für **Fotos** und **Videos**:
    - WLAN: immer / nur beim Laden / nie
    - Mobile Daten: immer / nur beim Laden / nie
  - Standard: WLAN immer, mobile Daten nur beim Laden.
  - Läuft im Hintergrund.
  - Reines Backup: Wird ein Foto auf dem Handy gelöscht, bleibt es auf dem NAS.
  - „Speicher freigeben“ entfernt bereits gesicherte Fotos vom Handy, nur manuell ausgelöst.
- Erkennt selbst, ob sie im Heimnetz oder über Tailscale verbunden ist.

## 8. KI-Funktionen (alles lokal)

- **Gesichter und Personen:** Personen werden automatisch gruppiert und von dir benannt. Namen gelten familienweit, aber jeder sieht nur die Fotos, auf die er Zugriff hat. Private Fotos bleiben privat, auch wenn eine benannte Person darauf ist.
- **Haustiere** werden erkannt und gruppiert.
- **Inhaltssuche in Worten**, z. B. „Hund am Strand“, auf Deutsch und Englisch.
- **Text in Bildern** (OCR), durchsuchbar.
- **Orte und Karte** aus GPS. Ortsnamen werden offline bestimmt, die Kartenkacheln kommen von OSM.
- **Rechenleistung:**
  - Standard: Die KI läuft im NAS-Container, auf schwachen Geräten im Sparmodus (kleine Modelle, nachts) oder abschaltbar.
  - Optional: ein **KI-Helfer-Container** auf einem stärkeren PC (z. B. mit Nvidia-GPU). Das NAS gibt ihm Arbeit, wenn er erreichbar ist.
- Nur Modelle mit freier Lizenz, nichts „nur nicht-kommerziell“. Das wird vor dem Bau jedes Modells geprüft.
- **Umsetzung (Stufe 3):**
  - Eigener Container `pictscher-ki` (Python, ONNX Runtime; CPU, Nvidia-GPU oder Intel OpenVINO). Modelle: mehrsprachiges CLIP (MIT), YuNet und SFace (MIT, Apache 2.0), RapidOCR (Apache 2.0). Sie werden beim ersten Start heruntergeladen.
  - Der Server schickt jedem Foto einmal das grosse Vorschaubild und speichert Bildvektor, Gesichter und Text in der Datenbank. Die Ähnlichkeitssuche läuft im Arbeitsspeicher des Servers (keine Datenbank-Erweiterung nötig, bei 100 000 Fotos rund 100 MB).
  - Gesichter werden automatisch gruppiert, eine neue Person entsteht ab drei ähnlichen Gesichtern. Was du von Hand zuordnest, ändert die Automatik nie.
  - `PZ_KI_URL` darf mehrere Adressen haben; die erste erreichbare rechnet. So wird ein PC mit Grafikkarte zum KI-Helfer.
  - Ortsnamen offline aus GeoNames (Orte ab 1000 Einwohnern), im Image enthalten.
  - Duplikate: gleiche Datei (Prüfsumme) und fast gleiche Fotos (Bildvektor, innerhalb von 10 Minuten aufgenommen).
  - Noch offen: Haustiere als eigene Gruppen; bis dahin findet die Suche „Hund“ oder „Katze“.

## 9. Übernahme aus PhotoPrism

Die bestehenden Ordner werden an Ort und Stelle eingebunden. Ein einmaliges Import-Werkzeug übernimmt aus der laufenden PhotoPrism-Datenbank:
- Favoriten
- Alben
- Beschreibungen und Bewertungen
- Personennamen

Die Gesichter berechnet Pictscher neu. PhotoPrism wird erst nach einem erfolgreichen Import abgeschaltet.

## 10. Technik

| Teil | Wahl |
|---|---|
| Server | TypeScript (Node) |
| Web-Oberfläche | SvelteKit |
| KI-Dienst | Python |
| Datenbank | PostgreSQL mit Vektor-Erweiterung |
| App | Flutter |
| Betrieb | Docker, `docker compose`; Images für amd64 **und** arm64 |

**Mindest-Hardware:** 2 Kerne, 4 GB RAM.

**Installation:**
1. Ein Befehl bzw. ein Skript erzeugt die Compose-Datei und startet den Container.
2. Alles Weitere läuft im Browser-Assistenten.
3. Eine Anleitung für KI-Agenten folgt später.

**Verbreitung:**
- Unraid Community Applications ab Stufe 1.
- Später TrueNAS, Synology, CasaOS/ZimaOS.

**Updates:** Das UI meldet neue Versionen, aktualisiert wird per Befehl.

## 11. Marke

- **Name:** Pictscher, das schweizerdeutsch ausgesprochene „Picture“. Im Logo klein `pictscher`, im Text „Pictscher“.
- Eigene Marke, erkennbar aus der zerokool-Familie: Schrift Geist / Geist Mono, gleiche Ruhe, Vermerk „ein zerokool-Projekt“.
- **Logo:** Ordner, dessen Reiter zugleich Bildrahmen ist; Variante mit verschachtelten Rahmen (Ordner im Ordner). Mehrere Entwürfe zur Auswahl.
- **Farben:** neutrale Oberfläche (fast schwarz/weiss), Akzent warmes **Bernstein**.
- **Ton:** du-Form, ehrlich, kein Marketing-Blabla.
- **Brandbook:** Logo-Varianten, Schutzzone, App-Icon (Android adaptiv), Farben hell/dunkel, Schrift, Sprache, UI-Grundelemente, Screenshot-Stil, Do's & Don'ts. Als Webseite und als Dateien im Repo.

## 12. Veröffentlichung

- **Lizenz:** AGPL-3.0. Dein Copyright bleibt drin, und wer Pictscher verändert anbietet, muss seinen Code offenlegen.
- **Code:** GitHub-Repo `blauersamtt/pictscher`, vorerst privat, öffentlich ab Stufe 2.
- **Website:** Projektseite auf **zerokool.ch** mit Installationsanleitung und Brandbook. Sie wird gelistet, sobald Stufe 1 wirklich läuft (Regel deiner Seite).

## 13. Testumgebung

- Entwicklung auf dem Windows-PC (RTX 5090 als KI-Helfer).
- Betrieb auf Unraid (i9-12900K mit UHD 770 für QuickSync und OpenVINO, 64 GB RAM).
- App-Tests auf dem Nothing Phone 3a über USB.

## 14. Reihenfolge

Alle Stufen werden gebaut, Schritt für Schritt, Qualität vor Tempo.

0. **Marke:** Brandbook, Logo, App-Icon.
1. **Server und Web:** echte Ordner, Bildraster, Upload, Benutzer und Rechte, Installation mit Assistent, Unraid-Vorlage, Projektseite auf zerokool.ch.
2. **Android-App:** Ansehen, Backup, Ordner verwalten; danach wird das Repo öffentlich.
3. **KI:** Gesichter, Haustiere, Inhaltssuche, Text, Karte, Duplikate, KI-Helfer.
4. **Rest:** PhotoPrism-Import, Alben, Papierkorb, Erinnerungen, Bearbeiten, Updates, OIDC und weitere NAS-Plattformen.

## 15. Noch offen (keine Design-Entscheidungen)

- Speicherort des zerokool.ch-Codes auf dem PC (für die Projektseite).
- Pfade der PhotoPrism-Ordner und der Datenbank auf Unraid (für Einbindung und Import).
- Domain `pictscher.ch` sichern: Empfehlung, musst du selbst registrieren.
