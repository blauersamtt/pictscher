# Pictscher: Server, Weboberfläche und Datenbank in einem Image (amd64 und arm64).
# Die Datenbank (PostgreSQL 18) startet docker/start.mjs im selben Container, ausser PZ_DATENBANK_URL zeigt auf
# eine eigene. Die KI läuft optional als zweiter Container (ki/Dockerfile), siehe docker/docker-compose.yml.

# ── 1. Bauen ──
FROM node:24-bookworm-slim AS bau
WORKDIR /app
COPY package.json package-lock.json ./
COPY server/package.json server/
COPY web/package.json web/
RUN npm ci --no-audit --no-fund
# Ortsnamen (GeoNames, CC BY 4.0) einmal herunterladen; eigener Schritt, damit Docker ihn zwischenspeichert
COPY server/scripts/orte-holen.ts server/scripts/
RUN cd server && npx tsx scripts/orte-holen.ts /app/orte.tsv
COPY brand brand
COPY server server
COPY web web
RUN npm run build

# ── 2. Nur was zur Laufzeit gebraucht wird ──
FROM node:24-bookworm-slim AS pakete
WORKDIR /app
COPY package.json package-lock.json ./
COPY server/package.json server/
COPY web/package.json web/
# Gesichtserkennung ohne KI-Dienst (onnxruntime): nur die Bibliothek für diese Plattform behalten, keine CUDA-Teile
ENV ONNXRUNTIME_NODE_INSTALL=skip
RUN npm ci --omit=dev --workspace server --include-workspace-root --no-audit --no-fund \
 && npm cache clean --force \
 && arch="$(dpkg --print-architecture | sed 's/amd64/x64/')" \
 && cd node_modules/onnxruntime-node/bin/napi-v6 \
 && find . -mindepth 2 -maxdepth 2 -type d ! -path "./linux/$arch" -exec rm -rf {} + \
 && rm -rf darwin win32 \
 && test -d "linux/$arch"

# ── 3. Laufzeit ──
FROM node:24-bookworm-slim
# ffmpeg: Videos; perl: exiftool (Metadaten); tini: sauberes Beenden
# Grafiktreiber (nur amd64): Intel QuickSync (iHD) und AMD (Mesa), damit Videos nicht den Prozessor belasten
# PostgreSQL 18 aus dem offiziellen Postgres-Paketarchiv (Debian selbst hat nur 15); libnss-wrapper für --user 99:100
RUN treiber=""; \
    if [ "$(dpkg --print-architecture)" = amd64 ]; then \
      sed -i 's/^Components: main$/Components: main non-free non-free-firmware/' /etc/apt/sources.list.d/debian.sources; \
      treiber="intel-media-va-driver-non-free mesa-va-drivers"; \
    fi \
 && apt-get update \
 && apt-get install -y --no-install-recommends postgresql-common ca-certificates \
 && /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y \
 && echo "create_main_cluster = false" >> /etc/postgresql-common/createcluster.conf \
 && apt-get install -y --no-install-recommends ffmpeg perl tini libnss-wrapper postgresql-18 $treiber \
 && /usr/lib/postgresql/18/bin/postgres --version \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app
ENV NODE_ENV=production \
    PZ_PORT=3210 \
    PZ_BIBLIOTHEK=/bibliothek \
    PZ_DATEN=/daten \
    PZ_WEB=/app/web

COPY --from=pakete /app/node_modules node_modules
COPY --from=bau /app/server/dist server/dist
COPY --from=bau /app/server/migrations server/migrations
COPY --from=bau /app/server/package.json server/package.json
COPY --from=bau /app/web/build web
COPY --from=bau /app/orte.tsv server/orte.tsv
COPY docker/start.mjs start.mjs
COPY LICENSE README.md ./

RUN mkdir -p /bibliothek /daten /extern

VOLUME ["/bibliothek", "/daten"]
EXPOSE 3210

HEALTHCHECK --interval=30s --timeout=5s --start-period=180s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PZ_PORT||3210)+'/api/einrichtung').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["node", "start.mjs"]

LABEL org.opencontainers.image.title="Pictscher" \
      org.opencontainers.image.description="Deine Fotos in echten Ordnern, auf deinem NAS." \
      org.opencontainers.image.licenses="AGPL-3.0-only" \
      org.opencontainers.image.source="https://github.com/blauersamtt/pictscher" \
      net.unraid.docker.icon="https://raw.githubusercontent.com/blauersamtt/pictscher/main/brand/assets/app-icon/pictscher-256.png" \
      net.unraid.docker.webui="http://[IP]:[PORT:3210]/"
