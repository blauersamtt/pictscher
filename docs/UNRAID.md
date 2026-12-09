# Pictscher auf Unraid

Pictscher braucht zwei Container: die **Datenbank** (PostgreSQL mit pgvector) und **Pictscher** selbst.
Rechne mit etwa 15 Minuten.

> Beispielwerte: Server `192.168.1.10`, Fotos in der Freigabe `Images`. Ersetze sie durch deine.

## 1. Ordner vorbereiten

Im Unraid-Terminal (oben rechts `>_`):

```sh
mkdir -p /mnt/user/Images/Pictscher /mnt/user/appdata/pictscher/daten /mnt/user/appdata/pictscher/datenbank
chown -R 99:100 /mnt/user/Images/Pictscher /mnt/user/appdata/pictscher/daten
openssl rand -hex 24
```

Die letzte Zeile erzeugt ein zufälliges Passwort für die Datenbank. Kopiere es, du brauchst es zweimal.

**Warum `chown`?** Pictscher läuft wie die meisten Unraid-Container als Benutzer `nobody` (99) in der Gruppe `users` (100).
Legt Docker einen fehlenden Ordner selbst an, gehört er `root`, und Pictscher darf nicht hineinschreiben.
Pictscher meldet das beim Start im Log mit genau diesem Befehl.

## 2. Datenbank-Container

Docker-Tab → **Add Container** (kein Template):

| Feld | Wert |
|---|---|
| Name | `pictscher-datenbank` |
| Repository | `pgvector/pgvector:pg18` |
| Port | Container `5432` → Host `5433` |
| Path | Container `/var/lib/postgresql` → Host `/mnt/user/appdata/pictscher/datenbank` |
| Variable `POSTGRES_USER` | `pictscher` |
| Variable `POSTGRES_DB` | `pictscher` |
| Variable `POSTGRES_PASSWORD` | dein Passwort |

Port, Pfad und Variablen fügst du einzeln über **Add another Path, Port, Variable …** hinzu.
Im Log sollte am Ende `database system is ready to accept connections` stehen.

## 3. Pictscher-Container

Docker-Tab → **Add Container**, oben rechts **Advanced View** einschalten.
Oder die Vorlage [`docker/unraid/pictscher.xml`](../docker/unraid/pictscher.xml) nach `/boot/config/plugins/dockerMan/templates-user/my-pictscher.xml` kopieren und unter **Template** auswählen.

| Feld | Wert |
|---|---|
| Name | `pictscher` |
| Repository | `ghcr.io/blauersamtt/pictscher:latest` |
| Extra Parameters | `--user 99:100` |
| Port | Container `3210` → Host `3210` |
| Path `/bibliothek` | `/mnt/user/Images/Pictscher` (Read/Write): hier liegen deine Pictscher-Fotos |
| Path `/daten` | `/mnt/user/appdata/pictscher/daten` (Read/Write): Vorschaubilder, gerne auf dem Cache |
| Path `/extern` | `/mnt/user/Images` (**Read Only**): bestehende Fotos zum Einbinden |
| Variable `PZ_DATENBANK_URL` | `postgres://pictscher:PASSWORT@192.168.1.10:5433/pictscher` |
| Variable `TZ` | `Europe/Zurich` |
| Device `/dev/dri` | `/dev/dri`: Videos über die Grafikeinheit (Intel QuickSync) statt den Prozessor |

Danach `http://192.168.1.10:3210` öffnen: Der Assistent führt durch die Einrichtung.

## KI-Container (optional, empfohlen)

Erkennt Gesichter, findet Fotos über Worte („Hund am Strand“) und liest Text in Bildern. Alles bleibt auf dem NAS.

1. Ordner anlegen: `mkdir -p /mnt/user/appdata/pictscher/ki-modelle && chown -R 99:100 /mnt/user/appdata/pictscher/ki-modelle`
2. Vorlage [`docker/unraid/pictscher-ki.xml`](../docker/unraid/pictscher-ki.xml) wie oben als `my-pictscher-ki.xml` ablegen, oder von Hand:

| Feld | Wert |
|---|---|
| Name | `pictscher-ki` |
| Repository | `ghcr.io/blauersamtt/pictscher-ki:latest` (mit Nvidia-Karte: `:latest-gpu` und `--runtime=nvidia`) |
| Extra Parameters | `--user 99:100` |
| Port | Container `3003` → Host `3003` |
| Path `/modelle` | `/mnt/user/appdata/pictscher/ki-modelle` |

3. Im Pictscher-Container die Variable `PZ_KI_URL` = `http://192.168.1.10:3003` setzen und neu starten.

Beim ersten Start lädt die KI rund 1 GB Modelle. Den Fortschritt zeigt Pictscher unter **Einstellungen → KI**. Auf schwachen NAS dort den **Sparmodus** einschalten (rechnet nur nachts).

## 4. Bestehende Fotos einbinden (z. B. PhotoPrism)

In Pictscher: **Einstellungen → Ordner auf dem NAS → Ordner einbinden**.

- Pfad: `/extern/<Unterordner>`, also der Ordner mit den Originalen, z. B. `/extern/photoprism/originals`.
- **Nicht** `/extern` selbst wählen, wenn dein Pictscher-Ordner darin liegt: Sonst siehst du deine Pictscher-Fotos doppelt.
- „Nur ansehen“ angehakt lassen: Pictscher verändert dort dann nichts. Mit `/extern` als *Read Only* ist das doppelt abgesichert.

## Häufige Probleme

| Problem | Lösung |
|---|---|
| Log: `password authentication failed for user "pictscher"` | Das Passwort in `PZ_DATENBANK_URL` stimmt nicht mit `POSTGRES_PASSWORD` überein. Meist ein Leerzeichen oder Tippfehler. |
| Log: `Pictscher darf nicht in … schreiben` | Den im Log genannten `chown`-Befehl im Terminal ausführen, Container neu starten. |
| Windows: „Sie benötigen Berechtigungen“ beim Kopieren in einen Pictscher-Ordner | Ab Version 0.1.0 legt Pictscher Ordner für die Gruppe `users` beschreibbar an. Ältere Ordner einmalig freigeben: `chmod -R u+rwX,g+rwX /mnt/user/Images/Pictscher` |
| Image lässt sich nicht laden (`denied`, `unauthorized`) | Solange das Repository privat ist: `docker login ghcr.io -u <GitHub-Name>` mit einem Token (`read:packages`). Nach einem Unraid-Neustart wiederholen. |
| Neue Fotos auf einem Netzlaufwerk erscheinen nicht | Variable `PZ_UEBERWACHUNG=abfragen` setzen. Unabhängig davon prüft Pictscher jede Nacht um 3 Uhr alles. |

## Wenig Last, kühles NAS

Beim ersten Einlesen rechnet Pictscher Vorschaubilder, wandelt Videos um und erkennt (mit KI) Gesichter. Damit das NAS dabei nicht heiss läuft:

1. **Grafikeinheit für Videos**: Beim Pictscher-Container **Add another Path, Port, Variable, Label or Device** → *Config Type* **Device**, *Value* `/dev/dri`. Pictscher wandelt Videos dann mit Intel QuickSync um statt mit dem Prozessor (iPhone-Videos sind sonst die grösste Last). Unter Einstellungen → Hintergrundarbeit steht, ob es klappt. Meldet Pictscher „gestört“: im Unraid-Terminal `chmod 666 /dev/dri/renderD128` (oder das Plugin *Intel GPU TOP* installieren).
2. **Arbeitstempo**: Einstellungen → Hintergrundarbeit. *Sanft* (Standard) rechnet tagsüber nur ein Bild gleichzeitig und macht Pausen, nachts (1–7 Uhr) geht es zügiger. *Volle Leistung* nur fürs erste Einlesen, wenn Wärme egal ist.
3. **KI nur nachts**: Einstellungen → KI → „Sparmodus: nur nachts rechnen“.

Ist alles eingelesen, arbeitet Pictscher nur noch, wenn neue Fotos dazukommen.

## Aktualisieren

Docker-Tab → beim Pictscher-Container **Update**. Pictscher zeigt neue Versionen unter Einstellungen → System an.
