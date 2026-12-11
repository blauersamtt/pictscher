#!/bin/sh
# Pictscher installieren: legt einen Ordner mit docker-compose.yml und .env an und startet alles.
#   curl -fsSL https://raw.githubusercontent.com/blauersamtt/pictscher/main/docker/install.sh | sh
# Danach läuft alles Weitere im Browser-Assistenten.
set -eu

QUELLE="https://raw.githubusercontent.com/blauersamtt/pictscher/main/docker"
ZIEL="${PICTSCHER_ORDNER:-$PWD/pictscher}"

sag() { printf '\033[1;33m›\033[0m %s\n' "$*"; }
fehler() { printf '\033[1;31m✗\033[0m %s\n' "$*" >&2; exit 1; }
frage() { # frage "Text" "Vorgabe" → Antwort (liest vom Terminal, auch wenn das Skript per Pipe läuft)
  a=""
  if [ -r /dev/tty ]; then printf '%s [%s]: ' "$1" "$2" >/dev/tty; read -r a </dev/tty || a=""; fi
  if [ -n "$a" ]; then echo "$a"; else echo "$2"; fi
}

command -v docker >/dev/null 2>&1 || fehler "Docker fehlt. Installiere zuerst Docker: https://docs.docker.com/engine/install/"
docker compose version >/dev/null 2>&1 || fehler "„docker compose“ fehlt. Bitte Docker aktualisieren."

echo
echo "  pictscher · Deine Fotos, in echten Ordnern, auf deinem NAS."
echo

ZIEL=$(frage "Installationsordner (Einstellungen, Datenbank, Vorschaubilder)" "$ZIEL")
[ -e "$ZIEL/docker-compose.yml" ] && fehler "In $ZIEL ist Pictscher schon installiert. Aktualisieren: cd $ZIEL && docker compose pull && docker compose up -d"
FOTOS=$(frage "Wo sollen deine Fotos liegen?" "$ZIEL/fotos")
PORT=$(frage "Port im Heimnetz" "3210")
UID_=$(frage "Wem gehören die Dateien (Benutzer-ID)?" "$(id -u)")
GID_=$(frage "Gruppen-ID" "$(id -g)")

mkdir -p "$ZIEL/daten" "$ZIEL/datenbank" "$ZIEL/extern" "$ZIEL/ki-modelle" "$FOTOS"
chown "$UID_:$GID_" "$ZIEL/daten" "$ZIEL/extern" "$ZIEL/ki-modelle" "$FOTOS" 2>/dev/null \
  || sag "Hinweis: Besitzer der Ordner konnte nicht gesetzt werden (evtl. mit sudo ausführen)."

sag "Lade docker-compose.yml …"
if command -v curl >/dev/null 2>&1; then curl -fsSL "$QUELLE/docker-compose.yml" -o "$ZIEL/docker-compose.yml"
else wget -qO "$ZIEL/docker-compose.yml" "$QUELLE/docker-compose.yml"; fi

# Zufälliges Datenbank-Passwort, wird nur in der .env auf dem NAS gespeichert
PASSWORT=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
# Ebenso ein Schlüssel, damit nur Pictscher die KI benutzen kann
KI_SCHLUESSEL=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
umask 077
cat >"$ZIEL/.env" <<EOF
PZ_FOTOS=$FOTOS
PZ_DATEN=./daten
PZ_DATENBANK=./datenbank
PZ_EXTERN=./extern
PZ_KI_MODELLE=./ki-modelle
PZ_DB_PASSWORT=$PASSWORT
PZ_KI_SCHLUESSEL=$KI_SCHLUESSEL
PZ_UID=$UID_
PZ_GID=$GID_
PZ_PORT=$PORT
TZ=${TZ:-Europe/Zurich}
EOF
umask 022

sag "Starte Pictscher …"
(cd "$ZIEL" && docker compose up -d)

ADRESSE=$(hostname -I 2>/dev/null | awk '{print $1}') || ADRESSE=""
echo
echo "  Fertig! Öffne jetzt im Browser:  http://${ADRESSE:-<NAS-Adresse>}:$PORT"
echo "  Der Assistent führt dich durch die Einrichtung."
echo
echo "  Aktualisieren:  cd $ZIEL && docker compose pull && docker compose up -d"
echo
