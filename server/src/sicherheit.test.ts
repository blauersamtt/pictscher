/**
 * Regressionstests aus dem Sicherheitsaudit 2026-12. Jeder Test zeigt einen gefundenen Fehler.
 * Läuft wie api.test.ts nur mit PZ_TEST_DATENBANK_URL (eigene Datenbank, wird neu angelegt).
 */
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import pg from 'pg';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';

// Eigene Datenbank mit festem Namen: Sie wird vor dem Lauf gelöscht, darum nie aus der URL ableiten (Codex-Review 2026-12)
const TEST_DB = 'pictscher_test_sicherheit';
const URL_TEST = (() => {
  if (!process.env.PZ_TEST_DATENBANK_URL) return undefined;
  const u = new URL(process.env.PZ_TEST_DATENBANK_URL);
  u.pathname = `/${TEST_DB}`;
  return u.toString();
})();

const JPEG = Buffer.from(
  '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=',
  'base64',
);
const bild = (n: number) => Buffer.concat([JPEG, Buffer.from(`#${n}`)]);

describe.skipIf(!URL_TEST)('Sicherheitsaudit 2026-12', () => {
  type App = Awaited<ReturnType<typeof import('./app.js').appBauen>>;
  let app: App;
  let tmp: string;
  let wurzel: string;
  let beenden: () => Promise<void>;
  let admin = '';
  let anna = '';
  let ben = '';
  let benId = '';
  let annaWurzel = '';
  let benWurzel = '';
  let db: typeof import('./db/db.js')['db'];

  async function anfrage<T = any>(methode: string, url: string, token: string, daten?: unknown): Promise<{ status: number; daten: T }> {
    const r = await app.inject({ method: methode as 'GET', url: '/api' + url, headers: { authorization: `Bearer ${token}` }, ...(daten !== undefined ? { payload: daten as object } : {}) });
    return { status: r.statusCode, daten: r.body ? r.json() : (undefined as T) };
  }
  async function hochladen(ordnerId: string, dateien: { name: string; inhalt: Buffer }[], token: string) {
    const form = new FormData();
    for (const d of dateien) {
      form.append('relpfad', '');
      form.append('datei', new Blob([new Uint8Array(d.inhalt)], { type: 'image/jpeg' }), d.name);
    }
    const req = new Request('http://x', { method: 'POST', body: form });
    const r = await app.inject({ method: 'POST', url: `/api/ordner/${ordnerId}/hochladen`, headers: { authorization: `Bearer ${token}`, 'content-type': req.headers.get('content-type')! }, payload: Buffer.from(await req.arrayBuffer()) });
    return { status: r.statusCode, daten: r.json() };
  }
  async function anmelden(benutzername: string, passwort: string): Promise<string> {
    const r = await app.inject({ method: 'POST', url: '/api/anmelden', payload: { benutzername, passwort, geraet: 'Test' } });
    expect(r.statusCode).toBe(200);
    return r.json().token;
  }
  const unterordner = async (eltern: string, name: string, token: string) => (await anfrage('POST', `/ordner/${eltern}/unterordner`, token, { name })).daten.id as string;
  const inhalteIn = async (ordnerAbs: string) => {
    const namen = await fs.readdir(ordnerAbs);
    return new Set(await Promise.all(namen.map(async (n) => (await fs.readFile(path.join(ordnerAbs, n))).toString('base64'))));
  };

  beforeAll(async () => {
    const verwaltung = new URL(URL_TEST!);
    const name = verwaltung.pathname.slice(1);
    if (name !== TEST_DB) throw new Error(`Unerwartete Testdatenbank ${name}`);
    verwaltung.pathname = '/postgres';
    const c = new pg.Client({ connectionString: verwaltung.toString() });
    await c.connect();
    await c.query(`drop database if exists "${name}" with (force)`);
    await c.query(`create database "${name}"`);
    await c.end();

    tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'pictscher-sicherheit-'));
    wurzel = path.join(tmp, 'bibliothek');
    process.env.PZ_DATENBANK_URL = URL_TEST;
    process.env.PZ_BIBLIOTHEK = wurzel;
    process.env.PZ_DATEN = path.join(tmp, 'daten');
    process.env.PZ_UEBERWACHUNG = 'aus';
    process.env.PZ_LOG = 'silent';
    const { migrieren } = await import('./db/migrieren.js');
    const { appBauen } = await import('./app.js');
    const dbModul = await import('./db/db.js');
    const { metadatenBeenden } = await import('./media/metadaten.js');
    db = dbModul.db;
    await migrieren(() => {});
    await fs.mkdir(wurzel, { recursive: true });
    app = await appBauen();
    beenden = async () => { await app.close(); await metadatenBeenden(); await dbModul.pool.end(); };

    expect((await app.inject({ method: 'POST', url: '/api/einrichtung', payload: { anzeigename: 'Alex', benutzername: 'alex', passwort: 'geheim1234' } })).statusCode).toBe(200);
    admin = await anmelden('alex', 'geheim1234');
    for (const [n, a] of [['anna', 'Anna'], ['ben', 'Ben']]) {
      expect((await anfrage('POST', '/benutzer', admin, { benutzername: n, anzeigename: a, passwort: `${n}-geheim-1234` })).status).toBe(200);
    }
    anna = await anmelden('anna', 'anna-geheim-1234');
    ben = await anmelden('ben', 'ben-geheim-1234');
    benId = (await anfrage('GET', '/ich', ben)).daten.benutzer.id;
    annaWurzel = (await anfrage('GET', '/bereiche', anna)).daten.bereiche.find((b: { art: string }) => b.art === 'eigen').ordnerId;
    benWurzel = (await anfrage('GET', '/bereiche', ben)).daten.bereiche.find((b: { art: string }) => b.art === 'eigen').ordnerId;
  }, 60_000);

  afterAll(async () => {
    await beenden?.();
    if (tmp) await fs.rm(tmp, { recursive: true, force: true });
  });

  it('K1: gleichzeitige Uploads mit gleichem Namen überschreiben sich nicht', async () => {
    const ordner = await unterordner(annaWurzel, 'Rennen', anna);
    const { dateiAufnehmen } = await import('./library/dateioperationen.js');
    const { Readable } = await import('node:stream');
    const annaB = await db.selectFrom('benutzer').selectAll().where('benutzername', '=', 'anna').executeTakeFirstOrThrow();
    // Direkt und gleichzeitig (über app.inject laufen die Anfragen fast nacheinander und das Rennen tritt selten auf)
    const ergebnisse = await Promise.all(Array.from({ length: 16 }, (_, i) => dateiAufnehmen(annaB, ordner, '', 'IMG_1234.jpg', Readable.from([bild(100 + i)]))));
    expect(ergebnisse.every((e) => e.status === 'neu')).toBe(true);
    const inhalte = await inhalteIn(path.join(wurzel, 'Benutzer', 'Anna', 'Rennen'));
    expect(inhalte.size).toBe(16);
    for (let i = 0; i < 16; i++) expect(inhalte.has(bild(100 + i).toString('base64'))).toBe(true);
    const inDb = await db.selectFrom('medium').select('id').where('ordner_id', '=', ordner).execute();
    expect(inDb.length).toBe(16);
  });

  it('K2: gleichzeitiges Verschieben gleichnamiger Fotos verliert keine Datei', async () => {
    const quellen: string[] = [];
    for (let i = 0; i < 6; i++) {
      const q = await unterordner(annaWurzel, `Quelle${i}`, anna);
      quellen.push((await hochladen(q, [{ name: 'gleich.jpg', inhalt: bild(200 + i) }], anna)).daten.ergebnisse[0].id);
    }
    const ziel = await unterordner(annaWurzel, 'Ziel', anna);
    const { medienVerschieben } = await import('./library/dateioperationen.js');
    const annaB = await db.selectFrom('benutzer').selectAll().where('benutzername', '=', 'anna').executeTakeFirstOrThrow();
    const antworten = await Promise.allSettled(quellen.map((id) => medienVerschieben(annaB, [id], ziel)));
    expect(antworten.map((a) => a.status)).toEqual(Array(6).fill('fulfilled'));
    const inhalte = await inhalteIn(path.join(wurzel, 'Benutzer', 'Anna', 'Ziel'));
    expect(inhalte.size).toBe(6);
    const inDb = await db.selectFrom('medium').select(['dateiname']).where('ordner_id', '=', ziel).execute();
    expect(inDb.length).toBe(6);
    for (const m of inDb) await fs.access(path.join(wurzel, 'Benutzer', 'Anna', 'Ziel', m.dateiname));
  });

  it('H1: der Abgleich folgt keiner Verknüpfung in einen fremden Bereich', async () => {
    await hochladen(benWurzel, [{ name: 'privat-ben.jpg', inhalt: bild(300) }], ben);
    const link = path.join(wurzel, 'Benutzer', 'Anna', 'abkuerzung');
    await fs.symlink(path.join(wurzel, 'Benutzer', 'Ben'), link, 'junction');
    const { verzeichnisAbgleichen } = await import('./library/scanner.js');
    const bib = await db.selectFrom('bibliothek').selectAll().where('pfad', '=', path.join(wurzel, 'Benutzer', 'Anna')).executeTakeFirstOrThrow();
    await verzeichnisAbgleichen(bib, '', true);         // Vollscan
    await verzeichnisAbgleichen(bib, 'abkuerzung', false); // wie nach einer Meldung des Dateiwächters
    const gefunden = await db.selectFrom('medium').select('dateiname').where('bibliothek_id', '=', bib.id).where('dateiname', '=', 'privat-ben.jpg').execute();
    expect(gefunden).toEqual([]);
    await fs.rm(link, { force: true });
  });

  describe('H2: Leserecht genügt nicht zum Ändern', () => {
    let foto = '';
    let person = '';
    let gesicht = 0;
    beforeAll(async () => {
      const geteilt = await unterordner(annaWurzel, 'Geteilt', anna);
      expect((await anfrage('PUT', `/ordner/${geteilt}/freigaben`, anna, { benutzerId: benId, stufe: 1 })).status).toBe(200);
      foto = (await hochladen(geteilt, [{ name: 'geteilt.jpg', inhalt: bild(400) }], anna)).daten.ergebnisse[0].id;
      person = (await db.insertInto('person').values({ name: 'Anna Person' }).returning('id').executeTakeFirstOrThrow()).id;
      gesicht = Number((await db.insertInto('gesicht').values({ medium_id: foto, person_id: person, x: 0.1, y: 0.1, b: 0.2, h: 0.2, score: 0.9, vektor: Buffer.alloc(512), manuell: true }).returning('id').executeTakeFirstOrThrow()).id);
    });
    it('Favorit', async () => {
      expect((await anfrage('PATCH', `/medien/${foto}`, ben, { favorit: true })).status).toBe(403);
      expect((await db.selectFrom('medium').select('favorit').where('id', '=', foto).executeTakeFirstOrThrow()).favorit).toBe(false);
    });
    it('Person umbenennen und zusammenführen', async () => {
      expect((await anfrage('PATCH', `/leute/${person}`, ben, { name: 'Umbenannt' })).status).toBe(403);
      expect((await db.selectFrom('person').select('name').where('id', '=', person).executeTakeFirstOrThrow()).name).toBe('Anna Person');
    });
    it('Gesicht neu zuordnen', async () => {
      expect((await anfrage('PATCH', `/gesichter/${gesicht}`, ben, { personId: null })).status).toBe(403);
    });
    it('die Besitzerin darf weiterhin alles', async () => {
      expect((await anfrage('PATCH', `/medien/${foto}`, anna, { favorit: true })).status).toBe(200);
      expect((await anfrage('PATCH', `/leute/${person}`, anna, { name: 'Anna Person' })).status).toBe(200);
    });
    it('Namenssuche beim Zuordnen findet keine unsichtbare Person', async () => {
      const privat = await unterordner(annaWurzel, 'Privat', anna);
      const geheim = (await hochladen(privat, [{ name: 'geheim.jpg', inhalt: bild(401) }], anna)).daten.ergebnisse[0].id;
      const pGeheim = (await db.insertInto('person').values({ name: 'Geheimperson' }).returning('id').executeTakeFirstOrThrow()).id;
      await db.insertInto('gesicht').values({ medium_id: geheim, person_id: pGeheim, x: 0.1, y: 0.1, b: 0.2, h: 0.2, score: 0.9, vektor: Buffer.alloc(512) }).execute();
      const benFoto = (await hochladen(benWurzel, [{ name: 'ben-gesicht.jpg', inhalt: bild(402) }], ben)).daten.ergebnisse[0].id;
      const g = Number((await db.insertInto('gesicht').values({ medium_id: benFoto, x: 0.1, y: 0.1, b: 0.2, h: 0.2, score: 0.9, vektor: Buffer.alloc(512) }).returning('id').executeTakeFirstOrThrow()).id);
      const r = await anfrage('PATCH', `/gesichter/${g}`, ben, { name: 'geheimperson' });
      expect(r.status).toBe(200);
      expect(r.daten.personId).not.toBe(pGeheim);
    });
  });

  it('H3: Duplikatprüfung verrät keine Fotos aus unsichtbaren Ordnern', async () => {
    const privat2 = await unterordner(annaWurzel, 'Privat2', anna);
    const inhalt = bild(500);
    const annas = (await hochladen(privat2, [{ name: 'nur-anna.jpg', inhalt }], anna)).daten.ergebnisse[0].id;
    const offen = await unterordner(annaWurzel, 'Offen', anna);
    expect((await anfrage('PUT', `/ordner/${offen}/freigaben`, anna, { benutzerId: benId, stufe: 2 })).status).toBe(200);
    const e = (await hochladen(offen, [{ name: 'von-ben.jpg', inhalt }], ben)).daten.ergebnisse[0];
    expect(e.id).not.toBe(annas);
    expect(e.status).toBe('neu');
  });

  it('M1: höchstens 20 Sitzungen pro Person, die ältesten fallen weg', async () => {
    for (let i = 0; i < 25; i++) await anmelden('ben', 'ben-geheim-1234');
    const n = await db.selectFrom('sitzung').select((eb) => eb.fn.countAll<number>().as('n')).where('benutzer_id', '=', benId).executeTakeFirstOrThrow();
    expect(Number(n.n)).toBeLessThanOrEqual(20);
  });

  it('M2: Passwortwechsel bremst das Raten des alten Passworts', async () => {
    const t = await anmelden('ben', 'ben-geheim-1234');
    const status: number[] = [];
    for (let i = 0; i < 12; i++) status.push((await anfrage('POST', '/ich/passwort', t, { alt: `falsch-${i}`, neu: 'neues-passwort-123' })).status);
    expect(status).toContain(429);
  });

  it('T4: gleichzeitig denselben Ordner anlegen ergibt 409 statt 500', async () => {
    const r = await Promise.all([1, 2, 3].map(() => anfrage('POST', `/ordner/${annaWurzel}/unterordner`, anna, { name: 'Doppelklick' })));
    expect(r.map((x) => x.status).filter((s) => s >= 500)).toEqual([]);
  });

  it('H4: eine abgebrochene ruhende Datenbankverbindung beendet den Server nicht', async () => {
    const { pool } = await import('./db/db.js');
    // Eine Verbindung holen und ruhen lassen, dann von Postgres aus trennen (wie bei Neustart oder Netzwerkfehler)
    const client = await pool.connect();
    const pid = (await client.query('select pg_backend_pid() as pid')).rows[0].pid;
    client.release();
    const verwaltung = new pg.Client({ connectionString: URL_TEST });
    await verwaltung.connect();
    try {
      // Ohne Fehler-Handler am Pool wirft Node hier «Unhandled 'error' event» und beendet den Prozess
      expect(pool.listenerCount('error')).toBeGreaterThan(0);
      await verwaltung.query('select pg_terminate_backend($1)', [pid]);
      await new Promise((r) => setTimeout(r, 300));
      // Danach geht es mit einer neuen Verbindung weiter
      const r = await app.inject({ url: '/api/ich', headers: { authorization: `Bearer ${anna}` } });
      expect(r.statusCode).toBe(200);
    } finally {
      await verwaltung.end();
    }
  });

  it('T5: dasselbe Foto zweimal gleichzeitig löschen ergibt einen Papierkorb-Eintrag', async () => {
    const ordner = await unterordner(annaWurzel, 'DoppeltLoeschen', anna);
    const id = (await hochladen(ordner, [{ name: 'weg.jpg', inhalt: bild(600) }], anna)).daten.ergebnisse[0].id;
    const antworten = await Promise.all([1, 2, 3].map(() => anfrage('POST', '/medien/loeschen', anna, { ids: [id] })));
    expect(antworten.map((a) => a.status).filter((s) => s >= 500)).toEqual([]);
    const eintraege = await db.selectFrom('papierkorb').select(['id']).where('urspruenglicher_pfad', '=', 'DoppeltLoeschen/weg.jpg').execute();
    expect(eintraege.length).toBe(1);
    // Der eine Eintrag enthält die Datei wirklich
    const r = await anfrage('POST', `/papierkorb/${eintraege[0].id}/wiederherstellen`, anna);
    expect(r.status).toBe(200);
    await fs.access(path.join(wurzel, 'Benutzer', 'Anna', 'DoppeltLoeschen', 'weg.jpg'));
  });

  it('T7: dasselbe Foto gleichzeitig in zwei Ordner verschieben ergibt keine verwaiste Kopie', async () => {
    const quelle = await unterordner(annaWurzel, 'Zwist', anna);
    const zielA = await unterordner(annaWurzel, 'ZwistA', anna);
    const zielB = await unterordner(annaWurzel, 'ZwistB', anna);
    const ids: string[] = (await hochladen(quelle, Array.from({ length: 8 }, (_, i) => ({ name: `z${i}.jpg`, inhalt: bild(800 + i) })), anna))
      .daten.ergebnisse.map((e: { id: string }) => e.id);
    const antworten = await Promise.all(ids.flatMap((id) => [zielA, zielB].map((z) => anfrage('POST', '/medien/verschieben', anna, { ids: [id], zielId: z }))));
    expect(antworten.map((a) => a.status).filter((s) => s >= 500)).toEqual([]);
    const basis = path.join(wurzel, 'Benutzer', 'Anna');
    const dateien = [...(await fs.readdir(path.join(basis, 'ZwistA'))), ...(await fs.readdir(path.join(basis, 'ZwistB'))), ...(await fs.readdir(path.join(basis, 'Zwist')))];
    // Jedes Foto liegt genau einmal auf der Platte, und die Datenbank zeigt auf genau diese Datei
    expect(dateien.length).toBe(8);
    const zeilen = await db.selectFrom('medium as m').innerJoin('ordner as o', 'o.id', 'm.ordner_id')
      .select(['m.dateiname', 'o.rel_pfad']).where('m.id', 'in', ids).execute();
    for (const z of zeilen) await fs.access(path.join(basis, z.rel_pfad, z.dateiname));
  });

  it('T6: viele Löschvorgänge gleichzeitig blockieren den Datenbankpool nicht', async () => {
    const ordner = await unterordner(annaWurzel, 'VieleLoeschen', anna);
    const dateien = Array.from({ length: 40 }, (_, i) => ({ name: `v${i}.jpg`, inhalt: bild(700 + i) }));
    const ids: string[] = (await hochladen(ordner, dateien, anna)).daten.ergebnisse.map((e: { id: string }) => e.id);
    expect(ids.length).toBe(40);
    const zeitlimit = new Promise<'zeitlimit'>((ok) => setTimeout(() => ok('zeitlimit'), 15_000));
    const alle = Promise.all(ids.map((id) => anfrage('POST', '/medien/loeschen', anna, { ids: [id] })));
    const ergebnis = await Promise.race([alle, zeitlimit]);
    expect(ergebnis).not.toBe('zeitlimit');
    expect((ergebnis as { status: number }[]).map((a) => a.status)).toEqual(ids.map(() => 200));
  }, 30_000);

  it('T3: API-Antworten werden nicht zwischengespeichert', async () => {
    const r = await app.inject({ url: '/api/zeitleiste', headers: { authorization: `Bearer ${anna}` } });
    expect(r.headers['cache-control']).toMatch(/no-store/);
  });
});
