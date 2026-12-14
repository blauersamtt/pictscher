#!/bin/sh
# Probiert ein gebautes Pictscher-Image aus (CI, siehe .github/workflows/image.yml):
#   1. eingebaute Datenbank als Unraid-Benutzer 99:100, Neustart behält die Daten, sauberes Stoppen
#   2. eingebaute Datenbank als root
#   3. eigene Datenbank (zweiter Container) über PZ_DATENBANK_URL
#   4. Umzug: Sicherung der eigenen Datenbank als umzug.dump einlesen
# Aufruf: docker/image-test.sh <image>
# Die Testordner gehören 99:100 oder root (Datenbank-Ordner 0700): Dateiprüfungen darum mit sudo.
set -eu
IMAGE="$1"
T="$(mktemp -d)"
NETZ="pz-test-$$"
docker network create "$NETZ" >/dev/null

aufraeumen() {
  docker rm -f pz-test pz-test-db >/dev/null 2>&1 || true
  docker network rm "$NETZ" >/dev/null 2>&1 || true
  sudo rm -rf "$T"
}
trap aufraeumen EXIT

fehler() { echo "FEHLER: $*"; docker logs pz-test 2>&1 | tail -60 || true; exit 1; }

# Wartet, bis Pictscher antwortet (die Gesundheitsprüfung des Images)
bereit() {
  for _ in $(seq 1 120); do
    if docker exec pz-test node -e "fetch('http://127.0.0.1:3210/api/einrichtung').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))" 2>/dev/null; then
      return 0
    fi
    [ "$(docker inspect -f '{{.State.Running}}' pz-test)" = true ] || fehler "Container hat sich beendet"
    sleep 2
  done
  fehler "Pictscher antwortet nach 4 Minuten nicht"
}

ordner() { mkdir -p "$T/$1/daten" "$T/$1/fotos"; sudo chown -R "$2" "$T/$1"; }

starten() { # starten <ordner> <user> [weitere docker-Argumente]
  o="$1"; u="$2"; shift 2
  docker run -d --name pz-test --network "$NETZ" --user "$u" -v "$T/$o/daten:/daten" -v "$T/$o/fotos:/bibliothek" "$@" "$IMAGE" >/dev/null
}

stoppen() {
  start=$(date +%s)
  docker stop -t 20 pz-test >/dev/null
  dauer=$(( $(date +%s) - start ))
  code=$(docker inspect -f '{{.State.ExitCode}}' pz-test)
  [ "$code" = 0 ] || fehler "Beenden mit Code $code statt 0"
  [ "$dauer" -lt 15 ] || fehler "Beenden dauerte $dauer s"
  docker rm pz-test >/dev/null
}

echo "── 1. Eingebaute Datenbank als 99:100"
ordner a 99:100
starten a 99:100
bereit
docker logs pz-test 2>&1 | grep -q "Lege die Datenbank" || fehler "Datenbank wurde nicht angelegt"
docker restart -t 20 pz-test >/dev/null
bereit
[ "$(docker logs pz-test 2>&1 | grep -c 'Lege die Datenbank')" = 1 ] || fehler "Datenbank nach Neustart neu angelegt"
sudo test -f "$T/a/daten/datenbank/PG_VERSION" || fehler "Datenbank liegt nicht unter /daten/datenbank"
stoppen
echo "ok"

echo "── 2. Eingebaute Datenbank als root"
ordner b 0:0
starten b 0:0
bereit
stoppen
echo "ok"

echo "── 3. Eigene Datenbank über PZ_DATENBANK_URL"
docker run -d --name pz-test-db --network "$NETZ" -e POSTGRES_USER=pictscher -e POSTGRES_PASSWORD=geheim -e POSTGRES_DB=pictscher pgvector/pgvector:pg18 >/dev/null
for _ in $(seq 1 60); do docker exec pz-test-db pg_isready -U pictscher -d pictscher >/dev/null 2>&1 && break; sleep 2; done
ordner c 99:100
starten c 99:100 -e PZ_DATENBANK_URL=postgres://pictscher:geheim@pz-test-db:5432/pictscher
bereit
! sudo test -e "$T/c/daten/datenbank" || fehler "Eingebaute Datenbank trotz PZ_DATENBANK_URL angelegt"
stoppen
echo "ok"

echo "── 4. Umzug mit umzug.dump"
ordner d 99:100
docker exec pz-test-db pg_dump -U pictscher -Fc pictscher | sudo tee "$T/umzug.dump" >/dev/null
sudo cp "$T/umzug.dump" "$T/d/daten/umzug.dump"
sudo chown 99:100 "$T/d/daten/umzug.dump"
starten d 99:100
bereit
docker logs pz-test 2>&1 | grep -q "Umzug fertig" || fehler "Umzug nicht gemeldet"
sudo test -f "$T/d/daten/umzug.dump.eingelesen" || fehler "umzug.dump nicht umbenannt"
tabellen=$(docker exec pz-test-db psql -U pictscher -d pictscher -tAc "select count(*) from information_schema.tables where table_schema='public'")
echo "Tabellen in der alten Datenbank: $tabellen"
stoppen
echo "ok"

echo "Alle Image-Tests bestanden."
