// Startet Pictscher im Docker-Container.
//
// Ohne PZ_DATENBANK_URL läuft die Datenbank (PostgreSQL) im selben Container: Daten unter /daten/datenbank,
// erreichbar nur über einen Unix-Socket im Container, nie über das Netz. Mit PZ_DATENBANK_URL verbindet sich
// Pictscher wie bisher mit einer eigenen Datenbank (zweiter Container), und dieses Programm startet nur den Server.
//
// Umzug von einer eigenen Datenbank: liegt beim ersten Start /daten/umzug.dump (pg_dump -Fc), wird es eingelesen.
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const PG = process.env.PZ_PG_PROGRAMME ?? '/usr/lib/postgresql/18/bin';
const DATEN = process.env.PZ_DATEN ?? '/daten';
const ORDNER = process.env.PZ_DATENBANK_ORDNER ?? path.join(DATEN, 'datenbank');
const SOCKEL = '/tmp/pictscher-db';
const UMZUG = path.join(DATEN, 'umzug.dump');
const SERVER = path.join(import.meta.dirname, 'server/dist/main.js');

const log = (text) => console.log(`[pictscher-start] ${text}`);

/** Beim Betrieb als root läuft Postgres als Benutzer «postgres» (root verweigert es). */
function postgresBenutzer() {
  if (process.getuid() !== 0) return null;
  const zeile = fs.readFileSync('/etc/passwd', 'utf8').split('\n').find((z) => z.startsWith('postgres:'));
  if (!zeile) throw new Error('Benutzer postgres fehlt im Image');
  const [, , uid, gid] = zeile.split(':');
  return { uid: Number(uid), gid: Number(gid) };
}

/**
 * Postgres will zur eigenen Benutzer-ID einen Namen. Mit --user 99:100 (Unraid) gibt es den im Image nicht:
 * nss_wrapper liefert ihn aus einer Datei in /tmp, nur für die Postgres-Programme.
 */
function postgresUmgebung() {
  const env = { ...process.env, LC_ALL: 'C.UTF-8' };
  delete env.PZ_DATENBANK_URL;
  const uid = process.getuid();
  const gid = process.getgid();
  const passwd = fs.readFileSync('/etc/passwd', 'utf8');
  if (passwd.split('\n').some((z) => z.split(':')[2] === String(uid))) return env;
  const bib = ['/usr/lib/x86_64-linux-gnu', '/usr/lib/aarch64-linux-gnu']
    .map((o) => path.join(o, 'libnss_wrapper.so'))
    .find((d) => fs.existsSync(d));
  if (!bib) throw new Error('libnss_wrapper fehlt im Image');
  const ordner = '/tmp/pictscher-nss';
  fs.mkdirSync(ordner, { recursive: true });
  fs.writeFileSync(path.join(ordner, 'passwd'), `${passwd.trimEnd()}\npictscher:x:${uid}:${gid}:Pictscher:${DATEN}:/usr/sbin/nologin\n`);
  const gruppen = fs.readFileSync('/etc/group', 'utf8');
  const mitGruppe = gruppen.split('\n').some((z) => z.split(':')[2] === String(gid));
  fs.writeFileSync(path.join(ordner, 'group'), mitGruppe ? gruppen : `${gruppen.trimEnd()}\npictscher:x:${gid}:\n`);
  return { ...env, LD_PRELOAD: bib, NSS_WRAPPER_PASSWD: path.join(ordner, 'passwd'), NSS_WRAPPER_GROUP: path.join(ordner, 'group') };
}

/** Führt ein Postgres-Programm aus; scheitert es, gibt es null (leise) oder einen verständlichen Fehler. */
function pgProgramm(name, args, env, wer, { leise = false } = {}) {
  const r = spawnSync(path.join(PG, name), args, { env, encoding: 'utf8', ...(wer ?? {}) });
  if (r.status !== 0) {
    if (leise) return null;
    const text = `${r.stderr ?? ''}${r.stdout ?? ''}${r.error?.message ?? ''}`.trim();
    throw new Error(`${name} fehlgeschlagen: ${text}`);
  }
  return r.stdout.trim();
}

function ordnerVorbereiten(ordner, wer) {
  try {
    fs.mkdirSync(ordner, { recursive: true, mode: 0o700 });
    if (wer) fs.chownSync(ordner, wer.uid, wer.gid);
    fs.chmodSync(ordner, 0o700);
  } catch (f) {
    const id = `${process.getuid()}:${process.getgid()}`;
    throw new Error(
      `Pictscher darf den Ordner ${ordner} nicht anlegen. Lösung auf dem NAS: chown -R ${id} <Ordner auf dem NAS, der auf ${DATEN} zeigt>. ` +
        `Ursprünglicher Fehler: ${f.message}`,
    );
  }
}

const warten = (ms) => new Promise((r) => setTimeout(r, ms));

let datenbank = null;
let server = null;
let beendet = false;

async function datenbankStarten() {
  const wer = postgresBenutzer();
  const env = postgresUmgebung();
  const neu = !fs.existsSync(path.join(ORDNER, 'PG_VERSION'));

  ordnerVorbereiten(ORDNER, wer);
  ordnerVorbereiten(SOCKEL, wer);

  if (neu) {
    if (fs.readdirSync(ORDNER).length) {
      throw new Error(`${ORDNER} ist nicht leer, enthält aber keine Pictscher-Datenbank. Bitte den Ordner prüfen.`);
    }
    log(`Lege die Datenbank in ${ORDNER} an …`);
    pgProgramm('initdb', ['-D', ORDNER, '-U', 'pictscher', '-E', 'UTF8', '--locale=C.UTF-8', '--auth=trust'], env, wer);
  }

  datenbank = spawn(
    path.join(PG, 'postgres'),
    [
      '-D', ORDNER,
      // Kein Netzwerk: nur Pictscher im selben Container kommt an die Datenbank
      '-c', 'listen_addresses=',
      '-c', `unix_socket_directories=${SOCKEL}`,
      '-c', 'unix_socket_permissions=0700',
      // Docker gibt /dev/shm nur 64 MB; geteilter Speicher für Abfragen darum als Datei
      '-c', 'dynamic_shared_memory_type=mmap',
      '-c', 'shared_buffers=128MB',
      '-c', 'max_connections=50',
      '-c', 'log_min_messages=warning',
    ],
    { env, stdio: ['ignore', 'inherit', 'inherit'], ...(wer ?? {}) },
  );
  let abbruch;
  const frueherAbbruch = new Promise((_, nein) => {
    abbruch = (code, signal) => nein(new Error(`Die Datenbank hat sich beim Start beendet (${signal ?? code}). Siehe Meldungen oben.`));
    datenbank.once('exit', abbruch);
  });
  frueherAbbruch.catch(() => {});

  // Warten, bis sie Verbindungen annimmt (beim ersten Start oder nach einem Absturz kann das dauern)
  const bereit = (async () => {
    for (let i = 0; i < 600; i++) {
      if (datenbank.exitCode !== null || datenbank.signalCode !== null) return;
      if (pgProgramm('pg_isready', ['-q', '-h', SOCKEL, '-U', 'pictscher', '-d', 'postgres'], env, wer, { leise: true }) !== null) return;
      await warten(500);
    }
    throw new Error('Die Datenbank ist nach 5 Minuten noch nicht bereit.');
  })();
  await Promise.race([bereit, frueherAbbruch]);
  datenbank.off('exit', abbruch);

  const psql = (sql, db = 'postgres') => pgProgramm('psql', ['-h', SOCKEL, '-U', 'pictscher', '-d', db, '-tAX', '-c', sql], env, wer);
  if (psql("select 1 from pg_database where datname = 'pictscher'") !== '1') psql('create database pictscher');

  if (fs.existsSync(UMZUG)) {
    const tabellen = Number(psql("select count(*) from information_schema.tables where table_schema = 'public'", 'pictscher'));
    if (tabellen > 0) {
      log(`${UMZUG} liegt noch da, die Datenbank ist aber nicht mehr leer: nichts eingelesen. Die Datei kann weg.`);
    } else {
      log(`Lese ${UMZUG} ein (Umzug von der bisherigen Datenbank) …`);
      try {
        pgProgramm('pg_restore', ['-h', SOCKEL, '-U', 'pictscher', '-d', 'pictscher', '--no-owner', '--no-privileges', '--exit-on-error', UMZUG], env, wer);
      } catch (f) {
        // Halb eingelesene Daten wieder weg, damit der nächste Versuch sauber beginnt
        psql('drop database pictscher with (force)');
        psql('create database pictscher');
        throw new Error(`Umzug fehlgeschlagen, die Datei bleibt liegen. ${f.message}`);
      }
      fs.renameSync(UMZUG, `${UMZUG}.eingelesen`);
      log('Umzug fertig. Die bisherige Datenbank wird nicht mehr gebraucht.');
    }
  }

  datenbank.on('exit', (code, signal) => {
    if (beendet) return;
    log(`Die Datenbank hat sich unerwartet beendet (${signal ?? code}). Pictscher startet neu.`);
    process.exitCode = 1;
    server?.kill('SIGTERM');
  });

  return `postgres://pictscher@${encodeURIComponent(SOCKEL)}/pictscher`;
}

const laeuft = (p) => p && p.exitCode === null && p.signalCode === null;

function serverStarten(url) {
  server = spawn(process.execPath, [SERVER], {
    stdio: 'inherit',
    env: url ? { ...process.env, PZ_DATENBANK_URL: url } : process.env,
  });
  server.on('exit', (code, signal) => {
    const ergebnis = process.exitCode || (code ?? (signal ? 1 : 0));
    if (!laeuft(datenbank)) process.exit(ergebnis);
    beendet = true;
    // Schnell und sauber herunterfahren: offene Abfragen abbrechen, alles auf die Platte schreiben
    datenbank.once('exit', () => process.exit(ergebnis));
    datenbank.kill('SIGINT');
  });
}

for (const signal of ['SIGTERM', 'SIGINT']) {
  process.on(signal, () => {
    beendet = true;
    if (laeuft(server)) server.kill(signal);
    else if (laeuft(datenbank)) datenbank.kill('SIGINT');
    else process.exit(0);
  });
}

try {
  const eigene = !process.env.PZ_DATENBANK_URL;
  serverStarten(eigene ? await datenbankStarten() : null);
} catch (f) {
  console.error(`[pictscher-start] ${f.message}`);
  beendet = true;
  if (laeuft(datenbank)) {
    datenbank.once('exit', () => process.exit(1));
    datenbank.kill('SIGINT');
  } else process.exit(1);
}
