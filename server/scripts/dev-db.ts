/**
 * Startet eine lokale Postgres-Instanz für die Entwicklung, ohne Docker.
 * Die Programme kommen aus dem npm-Paket @embedded-postgres/<plattform>.
 * Im Betrieb (Docker) übernimmt das der Postgres-Container aus docker-compose.yml.
 *
 * Unter Windows werden Programme und Daten an einen kurzen Pfad kopiert
 * (%LOCALAPPDATA%\pictscher-dev), weil initdb an der 260-Zeichen-Grenze scheitert.
 */
import { execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import pg from 'pg';

const require = createRequire(import.meta.url);
const PORT = 5433;
const paket = `@embedded-postgres/${process.platform === 'win32' ? 'windows' : process.platform}-${os.arch()}`;
// Das Paket exportiert package.json nicht; wir finden es über den Pfad der Hauptdatei.
let paketOrdner = path.dirname(require.resolve(paket));
while (!fs.existsSync(path.join(paketOrdner, 'native'))) paketOrdner = path.dirname(paketOrdner);
const quelle = path.join(paketOrdner, 'native');

const basis = process.platform === 'win32'
  ? path.join(process.env.LOCALAPPDATA ?? os.homedir(), 'pictscher-dev')
  : path.resolve(import.meta.dirname, '../../.dev');
const programme = process.platform === 'win32' ? path.join(basis, 'pg18') : quelle;
const daten = path.join(basis, 'pg-daten');

if (programme !== quelle && !fs.existsSync(path.join(programme, 'bin', 'postgres.exe'))) {
  console.log(`Kopiere Postgres nach ${programme} …`);
  fs.cpSync(quelle, programme, { recursive: true });
}

// Dasselbe Problem hat das mitgelieferte exiftool.exe: Kopie an den kurzen Pfad (Pictscher findet sie dort)
if (process.platform === 'win32') {
  const exiftoolZiel = path.join(basis, 'exiftool');
  if (!fs.existsSync(path.join(exiftoolZiel, 'exiftool.exe'))) {
    const exiftoolQuelle = path.join(path.dirname(require.resolve('exiftool-vendored.exe/package.json')), 'bin');
    console.log(`Kopiere exiftool nach ${exiftoolZiel} …`);
    fs.cpSync(exiftoolQuelle, exiftoolZiel, { recursive: true });
  }
}

const bin = (name: string) => path.join(programme, 'bin', name + (process.platform === 'win32' ? '.exe' : ''));

if (!fs.existsSync(path.join(daten, 'PG_VERSION'))) {
  const pwDatei = path.join(os.tmpdir(), `pz-pw-${process.pid}`);
  fs.writeFileSync(pwDatei, 'pictscher');
  execFileSync(bin('initdb'), ['-D', daten, '-U', 'pictscher', '--pwfile', pwDatei, '-A', 'scram-sha-256', '-E', 'UTF8', '--no-locale'], { stdio: 'inherit' });
  fs.rmSync(pwDatei);
}

const server = spawn(bin('postgres'), ['-D', daten, '-p', String(PORT), '-c', 'listen_addresses=localhost'], { stdio: ['ignore', 'inherit', 'inherit'] });

// Warten, bis Verbindungen gehen, dann Datenbank anlegen (falls neu).
// Das npm-Paket enthält kein createdb/pg_isready, darum direkt über den Treiber.
for (let versuch = 0; ; versuch++) {
  const c = new pg.Client({ host: 'localhost', port: PORT, user: 'pictscher', password: 'pictscher', database: 'postgres' });
  try {
    await c.connect();
    const da = await c.query("select 1 from pg_database where datname = 'pictscher'");
    if (!da.rowCount) await c.query('create database pictscher');
    await c.end();
    break;
  } catch (fehler) {
    await c.end().catch(() => {});
    if (versuch > 60) throw fehler;
    await new Promise((r) => setTimeout(r, 500));
  }
}
console.log(`Entwicklungs-Datenbank läuft: postgres://pictscher:pictscher@localhost:${PORT}/pictscher`);

const stopp = () => server.kill('SIGINT');
process.on('SIGINT', stopp);
process.on('SIGTERM', stopp);
server.on('exit', (code) => process.exit(code ?? 0));
