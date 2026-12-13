/**
 * Durchgängiger Test der Schnittstelle gegen eine echte Postgres-Datenbank und einen echten Ordner.
 * Läuft nur, wenn PZ_TEST_DATENBANK_URL gesetzt ist (z. B. postgres://pictscher:pictscher@localhost:5433/pictscher_test).
 * Die Test-Datenbank wird dabei jedes Mal neu angelegt.
 */
import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import pg from 'pg';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';

const URL_TEST = process.env.PZ_TEST_DATENBANK_URL;

// Kleinstes gültiges JPEG (1×1 Pixel), mit einem Byte am Ende variiert, damit jede Datei einen anderen Fingerabdruck hat
const JPEG = Buffer.from(
  '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=',
  'base64',
);
const bild = (n: number) => Buffer.concat([JPEG, Buffer.from([n])]);

describe.skipIf(!URL_TEST)('Schnittstelle', () => {
  type App = Awaited<ReturnType<typeof import('./app.js').appBauen>>;
  let app: App;
  let tmp: string;
  let wurzel: string;
  let beenden: () => Promise<void>;
  let admin = '';
  let mia = '';

  async function anfrage<T = any>(methode: string, url: string, token: string, daten?: unknown): Promise<{ status: number; daten: T }> {
    const r = await app.inject({
      method: methode as 'GET',
      url: '/api' + url,
      headers: { authorization: `Bearer ${token}` },
      ...(daten !== undefined ? { payload: daten as object } : {}),
    });
    return { status: r.statusCode, daten: r.body ? r.json() : (undefined as T) };
  }
  const holen = <T = any>(url: string, token = admin) => anfrage<T>('GET', url, token);
  const senden = <T = any>(url: string, daten: unknown = {}, token = admin) => anfrage<T>('POST', url, token, daten);

  async function hochladen(ordnerId: string, dateien: { name: string; relpfad?: string; inhalt: Buffer }[], token = admin) {
    const form = new FormData();
    for (const d of dateien) {
      form.append('relpfad', d.relpfad ?? '');
      form.append('datei', new Blob([new Uint8Array(d.inhalt)], { type: 'image/jpeg' }), d.name);
    }
    const req = new Request('http://x', { method: 'POST', body: form });
    const r = await app.inject({
      method: 'POST',
      url: `/api/ordner/${ordnerId}/hochladen`,
      headers: { authorization: `Bearer ${token}`, 'content-type': req.headers.get('content-type')! },
      payload: Buffer.from(await req.arrayBuffer()),
    });
    return { status: r.statusCode, daten: r.json() };
  }

  async function anmelden(benutzername: string, passwort: string): Promise<string> {
    const r = await app.inject({ method: 'POST', url: '/api/anmelden', payload: { benutzername, passwort, geraet: 'Test' } });
    expect(r.statusCode).toBe(200);
    return r.json().token;
  }

  const existiert = (rel: string) => fs.stat(path.join(wurzel, rel)).then(() => true, () => false);

  beforeAll(async () => {
    // Frische Test-Datenbank
    const verwaltung = new URL(URL_TEST!);
    const name = verwaltung.pathname.slice(1);
    verwaltung.pathname = '/postgres';
    const c = new pg.Client({ connectionString: verwaltung.toString() });
    await c.connect();
    await c.query(`drop database if exists "${name}" with (force)`);
    await c.query(`create database "${name}"`);
    await c.end();

    tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'pictscher-test-'));
    wurzel = path.join(tmp, 'bibliothek');
    process.env.PZ_DATENBANK_URL = URL_TEST;
    process.env.PZ_BIBLIOTHEK = wurzel;
    process.env.PZ_DATEN = path.join(tmp, 'daten');
    process.env.PZ_UEBERWACHUNG = 'aus';
    process.env.PZ_LOG = 'silent';

    const { migrieren } = await import('./db/migrieren.js');
    const { appBauen } = await import('./app.js');
    const { pool } = await import('./db/db.js');
    const { metadatenBeenden } = await import('./media/metadaten.js');
    await migrieren(() => {});
    await fs.mkdir(wurzel, { recursive: true });
    app = await appBauen();
    beenden = async () => {
      await app.close();
      await metadatenBeenden();
      await pool.end();
    };
  }, 60_000);

  afterAll(async () => {
    await beenden?.();
    if (tmp) await fs.rm(tmp, { recursive: true, force: true });
  });

  it('richtet beim ersten Start einen Admin ein, danach nie wieder', async () => {
    expect((await app.inject({ url: '/api/einrichtung' })).json().eingerichtet).toBe(false);
    const daten = { anzeigename: 'Alex', benutzername: 'alex', passwort: 'geheim1234', heimnetz: null, tailscale: null };
    // Im Heimnetz ohne Code; über einen Proxy (oder von aussen) nur mit dem Code aus dem Protokoll
    expect((await app.inject({ url: '/api/einrichtung' })).json().codeNoetig).toBe(false);
    const vonAussen = { 'x-forwarded-for': '203.0.113.7' };
    expect((await app.inject({ url: '/api/einrichtung', headers: vonAussen })).json().codeNoetig).toBe(true);
    const ohneCode = await app.inject({ method: 'POST', url: '/api/einrichtung', headers: vonAussen, payload: daten });
    expect(ohneCode.statusCode).toBe(403);
    const falsch = await app.inject({ method: 'POST', url: '/api/einrichtung', headers: vonAussen, payload: { ...daten, code: 'AAAAA-AAAAA' } });
    expect(falsch.statusCode).toBe(403);
    expect((await app.inject({ method: 'POST', url: '/api/einrichtung', payload: daten })).statusCode).toBe(200);
    expect((await app.inject({ method: 'POST', url: '/api/einrichtung', payload: { ...daten, benutzername: 'boese' } })).statusCode).toBeGreaterThanOrEqual(400);
    admin = await anmelden('alex', 'geheim1234');
    // Nach der Einrichtung verrät die offene Schnittstelle keine Pfade mehr
    const stand = (await app.inject({ url: '/api/einrichtung' })).json();
    expect(stand.eingerichtet).toBe(true);
    expect(stand.bibliothek).toBeUndefined();
    expect(await existiert('Benutzer/Alex')).toBe(true);
    expect(await existiert('Familie')).toBe(true);
  });

  it('lehnt falsche Passwörter und Anfragen ohne Anmeldung ab', async () => {
    const r = await app.inject({ method: 'POST', url: '/api/anmelden', payload: { benutzername: 'alex', passwort: 'falsch' } });
    expect(r.statusCode).toBe(401);
    expect((await app.inject({ url: '/api/bereiche' })).statusCode).toBe(401);
  });

  it('lehnt Aktionen von fremden Webseiten ab', async () => {
    const r = await app.inject({
      method: 'POST',
      url: '/api/abmelden',
      headers: { origin: 'https://boese.example', host: 'nas:3210', authorization: `Bearer ${admin}` },
    });
    expect(r.statusCode).toBe(403);
  });

  it('schickt Sicherheits-Header mit', async () => {
    const r = await app.inject({ url: '/api/einrichtung' });
    expect(r.headers['x-content-type-options']).toBe('nosniff');
    expect(r.headers['x-frame-options']).toBe('DENY');
    expect(String(r.headers['content-security-policy'])).toContain("frame-ancestors 'none'");
    expect(String(r.headers['content-security-policy'])).toContain("object-src 'none'");
  });

  let meine = '';
  let familie = '';
  let ferien = '';

  it('zeigt die Bereiche: eigener Ordner und Familie', async () => {
    const { daten } = await holen('/bereiche');
    const arten = daten.bereiche.map((b: any) => b.art).sort();
    expect(arten).toEqual(['eigen', 'familie']);
    meine = daten.bereiche.find((b: any) => b.art === 'eigen').ordnerId;
    familie = daten.bereiche.find((b: any) => b.art === 'familie').ordnerId;
  });

  it('legt echte Ordner an und lehnt ungültige Namen ab', async () => {
    const r = await senden(`/ordner/${meine}/unterordner`, { name: 'Ferien' });
    expect(r.status).toBe(200);
    ferien = r.daten.id;
    expect(await existiert('Benutzer/Alex/Ferien')).toBe(true);
    expect((await senden(`/ordner/${meine}/unterordner`, { name: 'Ferien' })).status).toBe(409);
    expect((await senden(`/ordner/${meine}/unterordner`, { name: '../ausbruch' })).status).toBe(400);
    expect((await senden(`/ordner/${meine}/unterordner`, { name: '.versteckt' })).status).toBe(400);
  });

  it('lädt Fotos samt Unterordnern hoch und erkennt Doppelte', async () => {
    const r = await hochladen(ferien, [
      { name: 'a.jpg', inhalt: bild(1) },
      { name: 'b.jpg', relpfad: 'Tag 1', inhalt: bild(2) },
    ]);
    expect(r.status).toBe(200);
    expect(r.daten.ergebnisse.map((e: any) => e.status)).toEqual(['neu', 'neu']);
    expect(await existiert('Benutzer/Alex/Ferien/a.jpg')).toBe(true);
    expect(await existiert('Benutzer/Alex/Ferien/Tag 1/b.jpg')).toBe(true);

    const nochmal = await hochladen(ferien, [{ name: 'kopie.jpg', inhalt: bild(1) }]);
    expect(nochmal.daten.ergebnisse[0]).toMatchObject({ status: 'duplikat', id: r.daten.ergebnisse[0].id });
    expect(await existiert('Benutzer/Alex/Ferien/kopie.jpg')).toBe(false);

    const { daten } = await holen(`/ordner/${ferien}`);
    expect(daten.medien).toHaveLength(1);
    expect(daten.unterordner).toEqual([expect.objectContaining({ name: 'Tag 1', anzahl: 1 })]);

    // Die App fragt vor dem Löschen auf dem Handy, ob der Inhalt sicher auf dem NAS liegt
    const abdruck = crypto.createHash('sha1').update(bild(1)).digest('hex');
    const fremd = 'f'.repeat(40);
    const a = await senden('/medien/abdruecke', { abdruecke: [abdruck.toUpperCase(), fremd] });
    expect(a.daten.vorhanden).toEqual({ [abdruck]: r.daten.ergebnisse[0].id });
    expect((await senden('/medien/abdruecke', { abdruecke: ['kaputt'] })).status).toBe(400);

    // Zeitleiste seitenweise (auch Fotos ohne Datum): jedes Foto genau einmal
    const alle = (await holen('/zeitleiste?anzahl=1000')).daten.medien.map((m: any) => m.id);
    const gesehen: string[] = [];
    let letztes: any = null;
    for (let i = 0; i < 20; i++) {
      const q = letztes ? `&vor=${encodeURIComponent(letztes.aufgenommen_am ?? '0001-01-01T00:00:00.000Z')}&vorId=${letztes.id}` : '';
      const seite = (await holen(`/zeitleiste?anzahl=1${q}`)).daten;
      if (seite.medien.length === 0) break;
      gesehen.push(seite.medien[0].id);
      letztes = seite.medien[0];
    }
    expect(gesehen).toEqual(alle);
    expect(alle.length).toBeGreaterThan(1);
  });

  it('benennt um und verschiebt, auf der Festplatte genau gleich', async () => {
    expect((await anfrage('PATCH', `/ordner/${ferien}`, admin, { name: 'Ferien 2026' })).status).toBe(200);
    expect(await existiert('Benutzer/Alex/Ferien 2026/Tag 1/b.jpg')).toBe(true);
    expect(await existiert('Benutzer/Alex/Ferien')).toBe(false);

    expect((await senden(`/ordner/${ferien}/verschieben`, { zielId: familie })).status).toBe(200);
    expect(await existiert('Familie/Ferien 2026/a.jpg')).toBe(true);

    // In sich selbst verschieben geht nicht
    const tag1 = (await holen(`/ordner/${ferien}`)).daten.unterordner[0].id;
    expect((await senden(`/ordner/${ferien}/verschieben`, { zielId: tag1 })).status).toBe(400);

    // Fotos verschieben
    const a = (await holen(`/ordner/${ferien}`)).daten.medien[0].id;
    expect((await senden('/medien/verschieben', { ids: [a], zielId: tag1 })).daten.anzahl).toBe(1);
    expect(await existiert('Familie/Ferien 2026/Tag 1/a.jpg')).toBe(true);
  });

  it('legt Gelöschtes in den Papierkorb und holt es zurück', async () => {
    expect((await anfrage('DELETE', `/ordner/${ferien}`, admin)).status).toBe(200);
    expect(await existiert('Familie/Ferien 2026')).toBe(false);
    const { daten } = await holen('/papierkorb');
    expect(daten.eintraege).toHaveLength(1);
    expect((await senden(`/papierkorb/${daten.eintraege[0].id}/wiederherstellen`)).status).toBe(200);
    expect(await existiert('Familie/Ferien 2026/Tag 1/b.jpg')).toBe(true);
  });

  it('trennt private Bereiche und respektiert Freigaben', async () => {
    const neu = await senden('/benutzer', { anzeigename: 'Mia', benutzername: 'mia', passwort: 'mia-passwort', istAdmin: false });
    expect(neu.status).toBe(200);
    mia = await anmelden('mia', 'mia-passwort');
    const miaId = neu.daten.benutzer.id;

    // Mia sieht ihren Bereich und die Familie, aber nicht Alex' privaten Ordner
    const bereiche = (await holen('/bereiche', mia)).daten.bereiche.map((b: any) => b.ordnerId);
    expect(bereiche).toContain(familie);
    expect(bereiche).not.toContain(meine);
    expect((await holen(`/ordner/${meine}`, mia)).status).toBe(404);

    // Alex gibt einen Ordner zum Ansehen frei
    const privat = (await senden(`/ordner/${meine}/unterordner`, { name: 'Für Mia' })).daten.id;
    await hochladen(privat, [{ name: 'c.jpg', inhalt: bild(3) }]);
    expect((await holen(`/ordner/${privat}`, mia)).status).toBe(404);
    expect((await anfrage('PUT', `/ordner/${privat}/freigaben`, admin, { benutzerId: miaId, stufe: 1 })).status).toBe(200);

    const sicht = await holen(`/ordner/${privat}`, mia);
    expect(sicht.status).toBe(200);
    expect(sicht.daten.ordner.stufe).toBe(1);
    expect(sicht.daten.medien).toHaveLength(1);
    // Nur ansehen: kein Anlegen, kein Hochladen, kein Löschen
    expect((await senden(`/ordner/${privat}/unterordner`, { name: 'x' }, mia)).status).toBe(403);
    expect((await hochladen(privat, [{ name: 'd.jpg', inhalt: bild(4) }], mia)).status).toBe(403);
    expect((await anfrage('DELETE', `/ordner/${privat}`, mia)).status).toBe(403);
    // Original ansehen geht
    const id = sicht.daten.medien[0].id;
    expect((await app.inject({ url: `/api/medien/${id}/original`, headers: { authorization: `Bearer ${mia}` } })).statusCode).toBe(200);

    // Nur Admins verwalten Personen
    expect((await holen('/benutzer', mia)).status).toBe(403);
  });

  it('zeigt erkannte Personen nur, wenn man eines ihrer Fotos sehen darf', async () => {
    const { db } = await import('./db/db.js');
    const geheim = (await senden(`/ordner/${meine}/unterordner`, { name: 'Geheim' })).daten.id;
    await hochladen(geheim, [{ name: 'g.jpg', inhalt: bild(9) }]);
    const foto = (await holen(`/ordner/${geheim}`)).daten.medien[0].id;

    // So, wie es die KI hinterlässt: eine Person mit einem Gesicht auf Alex' privatem Foto
    const person = await db.insertInto('person').defaultValues().returning('id').executeTakeFirstOrThrow();
    await db.insertInto('gesicht').values({
      medium_id: foto, person_id: person.id, x: 0.1, y: 0.1, b: 0.3, h: 0.3, score: 0.9, vektor: Buffer.alloc(512),
    }).execute();

    expect((await anfrage('PATCH', `/leute/${person.id}`, admin, { name: 'Grosi' })).status).toBe(200);
    const leute = (await holen('/leute')).daten.leute;
    expect(leute.map((p: any) => p.name)).toContain('Grosi');
    const suche = (await holen('/suche?q=grosi')).daten;
    expect(suche.leute).toHaveLength(1);
    expect(suche.medien.map((m: any) => m.id)).toContain(foto);
    expect((await holen(`/medien/${foto}/ki`)).daten.gesichter[0].person.name).toBe('Grosi');

    // Mia sieht das Foto nicht, also auch die Person nicht, nicht einmal über die Suche
    expect((await holen('/leute', mia)).daten.leute).toHaveLength(0);
    expect((await holen(`/leute/${person.id}`, mia)).status).toBe(404);
    const miaSuche = (await holen('/suche?q=grosi', mia)).daten;
    expect(miaSuche.leute).toHaveLength(0);
    expect(miaSuche.medien).toHaveLength(0);
    expect((await holen(`/medien/${foto}/ki`, mia)).status).toBe(404);

    // Nach der Freigabe schon
    const miaId = (await holen('/benutzer')).daten.benutzer.find((b: any) => b.benutzername === 'mia').id;
    await anfrage('PUT', `/ordner/${geheim}/freigaben`, admin, { benutzerId: miaId, stufe: 1 });
    expect((await holen('/leute', mia)).daten.leute.map((p: any) => p.name)).toEqual(['Grosi']);
  });

  it('übernimmt Ordner, die direkt auf dem NAS angelegt wurden', async () => {
    const { hauptordnerEntdecken } = await import('./library/bibliotheken.js');
    await fs.mkdir(path.join(wurzel, 'Ferien 2025', 'Tessin'), { recursive: true });
    await fs.writeFile(path.join(wurzel, 'Ferien 2025', 'Tessin', 'see.jpg'), bild(77));
    await fs.mkdir(path.join(wurzel, '.versteckt'));
    await fs.mkdir(path.join(wurzel, 'BACKUP'), { recursive: true }).catch(() => {});
    await fs.writeFile(path.join(wurzel, 'lose-datei.jpg'), bild(78));

    expect(await hauptordnerEntdecken()).toEqual(['Ferien 2025']);
    // Beim zweiten Mal ist nichts mehr neu
    expect(await hauptordnerEntdecken()).toEqual([]);

    const eintrag = (await holen('/bereiche')).daten.bereiche.find((x: any) => x.name === 'Ferien 2025');
    expect(eintrag).toMatchObject({ art: 'gemeinsam', stufe: 3 });
    // Andere sehen ihn erst nach einer Freigabe
    expect((await holen('/bereiche', mia)).daten.bereiche.some((x: any) => x.name === 'Ferien 2025')).toBe(false);
    expect((await holen('/bereiche')).daten.bereiche.some((x: any) => ['.versteckt', 'BACKUP'].includes(x.name))).toBe(false);
  });

  it('legt Hauptordner an, blendet sie aus und entfernt sie nur leer', async () => {
    expect((await senden('/hauptordner', { name: 'Familie' })).status).toBe(409);
    expect((await senden('/hauptordner', { name: 'a/b' })).status).toBe(400);
    const r = await senden('/hauptordner', { name: 'Hochzeit', fuerAlle: false });
    expect(r.status).toBe(200);
    expect(await existiert('Hochzeit')).toBe(true);
    expect((await senden('/hauptordner', { name: 'hochzeit' })).status).toBe(409);
    let bereiche = (await holen('/bereiche')).daten.bereiche;
    const eintrag = bereiche.find((x: any) => x.ordnerId === r.daten.id);
    expect(eintrag).toMatchObject({ art: 'gemeinsam', name: 'Hochzeit', stufe: 3, ausgeblendet: false });
    // Nur für mich: Mia sieht ihn nicht
    expect((await holen('/bereiche', mia)).daten.bereiche.some((x: any) => x.ordnerId === r.daten.id)).toBe(false);

    expect((await anfrage('PUT', `/bereiche/${r.daten.id}/ausgeblendet`, admin, { aus: true })).status).toBe(200);
    bereiche = (await holen('/bereiche')).daten.bereiche;
    expect(bereiche.find((x: any) => x.ordnerId === r.daten.id).ausgeblendet).toBe(true);
    await anfrage('PUT', `/bereiche/${r.daten.id}/ausgeblendet`, admin, { aus: false });

    await hochladen(r.daten.id, [{ name: 'fest.jpg', inhalt: bild(233) }]);
    // Umbenennen: echter Ordner bekommt den neuen Namen, die Fotos bleiben
    expect((await anfrage('PATCH', `/ordner/${r.daten.id}`, admin, { name: 'Familie' })).status).toBe(409);
    expect((await anfrage('PATCH', `/ordner/${r.daten.id}`, admin, { name: 'Hochzeit 2026' })).status).toBe(200);
    expect(await existiert('Hochzeit')).toBe(false);
    expect(await existiert('Hochzeit 2026/fest.jpg')).toBe(true);
    bereiche = (await holen('/bereiche')).daten.bereiche;
    expect(bereiche.find((x: any) => x.ordnerId === r.daten.id).name).toBe('Hochzeit 2026');
    expect((await holen(`/ordner/${r.daten.id}`)).daten.medien.length).toBe(1);
    expect((await anfrage('PATCH', `/ordner/${r.daten.id}`, mia, { name: 'Fremd' })).status).toBe(404);
    expect((await anfrage('DELETE', `/hauptordner/${r.daten.id}`, admin)).status).toBe(409);
    // «Familie» lässt sich umbenennen und wieder zurück
    expect((await anfrage('PATCH', `/ordner/${familie}`, admin, { name: 'Familie Muster' })).status).toBe(200);
    expect(await existiert('Familie Muster')).toBe(true);
    expect((await anfrage('PATCH', `/ordner/${familie}`, admin, { name: 'Familie' })).status).toBe(200);
    expect(await existiert('Familie')).toBe(true);
    expect((await anfrage('DELETE', `/hauptordner/${familie}`, admin)).status).toBe(400);
    const leer = await senden('/hauptordner', { name: 'Leer' });
    expect((await anfrage('DELETE', `/hauptordner/${leer.daten.id}`, admin)).status).toBe(200);
    expect(await existiert('Leer')).toBe(false);
  });

  it('legt pro Person einen Backup-Ordner an, den nur sie sieht, auch kein Admin', async () => {
    const ziel = (await senden('/backup/ziel', {}, mia)).daten.ordnerId;
    expect(ziel).toMatch(/^[0-9a-f-]{36}$/);
    expect((await senden('/backup/ziel', {}, mia)).daten.ordnerId).toBe(ziel);
    const miaBackup = (await holen('/bereiche', mia)).daten.bereiche.find((x: any) => x.art === 'backup');
    expect(miaBackup).toMatchObject({ ordnerId: ziel, name: 'Backup', stufe: 3 });

    const adminZiel = (await senden('/backup/ziel', {})).daten.ordnerId;
    expect(adminZiel).not.toBe(ziel);
    const adminBackup = (await holen('/bereiche')).daten.bereiche.find((x: any) => x.art === 'backup');
    expect(adminBackup).toMatchObject({ ordnerId: adminZiel, name: 'Backup' });
    // Gegenseitig unsichtbar: Mia sieht den Ordner des Admins nicht, der Admin den von Mia auch nicht
    expect((await holen(`/ordner/${adminZiel}`, mia)).status).toBe(404);
    expect((await holen(`/ordner/${ziel}`)).status).toBe(404);
    const miaFoto = (await hochladen(ziel, [{ name: 'privat.jpg', inhalt: bild(150) }], mia)).daten.ergebnisse[0];
    expect(miaFoto.status).toBe('neu');
    expect((await app.inject({ url: `/api/medien/${miaFoto.id}/original`, headers: { authorization: `Bearer ${admin}` } })).statusCode).toBe(404);
  });

  it('zeigt den Papierkorb aus Backups und privaten Bereichen nur der Person selbst', async () => {
    const ziel = (await senden('/backup/ziel', {}, mia)).daten.ordnerId;
    const weg = (await senden(`/ordner/${ziel}/unterordner`, { name: 'Weg' }, mia)).daten.id;
    expect((await anfrage('DELETE', `/ordner/${weg}`, mia)).status).toBe(200);
    const miaKorb = (await holen('/papierkorb', mia)).daten.eintraege;
    const eintrag = miaKorb.find((e: any) => e.urspruenglicher_pfad.endsWith('/Weg'));
    expect(eintrag).toBeTruthy();
    // Der Admin sieht den Eintrag nicht und kann ihn weder zurückholen noch löschen
    expect((await holen('/papierkorb')).daten.eintraege.some((e: any) => e.id === eintrag.id)).toBe(false);
    expect((await senden(`/papierkorb/${eintrag.id}/wiederherstellen`)).status).toBeGreaterThanOrEqual(400);
    expect((await anfrage('DELETE', `/papierkorb/${eintrag.id}`, admin)).status).toBeGreaterThanOrEqual(400);
    expect((await holen('/papierkorb', mia)).daten.eintraege.some((e: any) => e.id === eintrag.id)).toBe(true);
  });

  it('bindet nur Ordner ein, die sich nicht mit Pictscher selbst überschneiden', async () => {
    expect((await senden('/bibliotheken', { name: 'Alles', pfad: wurzel })).status).toBeGreaterThanOrEqual(400);
    expect((await senden('/bibliotheken', { name: 'Familie2', pfad: path.join(wurzel, 'Familie') })).status).toBeGreaterThanOrEqual(400);
    expect((await senden('/bibliotheken', { name: 'Oben', pfad: tmp })).status).toBeGreaterThanOrEqual(400);
    expect((await senden('/bibliotheken', { name: 'Daten', pfad: path.join(tmp, 'daten') })).status).toBeGreaterThanOrEqual(400);
    const archiv = path.join(tmp, 'archiv');
    await fs.mkdir(path.join(archiv, 'alt'), { recursive: true });
    expect((await senden('/bibliotheken', { name: 'Archiv', pfad: archiv })).status).toBe(200);
    // Nicht doppelt und nicht darin verschachtelt
    expect((await senden('/bibliotheken', { name: 'Archiv alt', pfad: path.join(archiv, 'alt') })).status).toBeGreaterThanOrEqual(400);
    expect((await senden('/bibliotheken', { name: 'Fremd' }, mia)).status).toBeGreaterThanOrEqual(400);
  });

  it('legt ins Backup auch Fotos, die schon in einem anderen Bereich liegen', async () => {
    const anderswo = (await hochladen(meine, [{ name: 'x.jpg', inhalt: bild(77) }])).daten.ergebnisse[0];
    expect(anderswo.status).toBe('neu');
    const ziel = (await senden('/backup/ziel', {})).daten.ordnerId;
    const r = (await hochladen(ziel, [{ name: 'handy.jpg', relpfad: '2026/12', inhalt: bild(77) }])).daten.ergebnisse[0];
    expect(r.status).toBe('neu');
    const nochmal = (await hochladen(ziel, [{ name: 'handy2.jpg', inhalt: bild(77) }])).daten.ergebnisse[0];
    expect(nochmal).toMatchObject({ status: 'duplikat', id: r.id });
    // Eine andere Person sichert dasselbe Foto: landet trotzdem in ihrem eigenen Backup
    const miaZiel = (await senden('/backup/ziel', {}, mia)).daten.ordnerId;
    expect((await hochladen(miaZiel, [{ name: 'auch.jpg', inhalt: bild(77) }], mia)).daten.ergebnisse[0].status).toBe('neu');

    const p = (await senden('/backup/pruefen', { ids: [r.id, anderswo.id] })).daten;
    expect(p.fehlen).toEqual([anderswo.id]);
    expect((await senden('/backup/pruefen', { ids: [] })).daten.fehlen).toEqual([]);
  });

  it('sichert nichts nochmals, was im Backup verschoben oder gelöscht wurde', async () => {
    const ziel = (await senden('/backup/ziel', {}, mia)).daten.ordnerId;
    const a = (await hochladen(ziel, [{ name: 'a.jpg', inhalt: bild(91) }], mia)).daten.ergebnisse[0];
    const b = (await hochladen(ziel, [{ name: 'b.jpg', inhalt: bild(92) }], mia)).daten.ergebnisse[0];
    expect([a.status, b.status]).toEqual(['neu', 'neu']);
    // a wird gelöscht, b in den eigenen Bereich verschoben
    expect((await senden('/medien/loeschen', { ids: [a.id] }, mia)).status).toBe(200);
    const eigen = (await holen('/bereiche', mia)).daten.bereiche.find((x: any) => x.art === 'eigen');
    expect(eigen).toBeTruthy();
    expect((await senden('/medien/verschieben', { ids: [b.id], zielId: eigen.ordnerId }, mia)).status).toBe(200);
    // Das Handy schickt beide nochmals (z. B. mit neuer Kennung): nichts kommt doppelt ins Backup
    const nochmal = (await hochladen(ziel, [{ name: 'a.jpg', inhalt: bild(91) }, { name: 'b.jpg', inhalt: bild(92) }], mia)).daten.ergebnisse;
    expect(nochmal.map((r: any) => r.status)).toEqual(['duplikat', 'duplikat']);
    // Andere Personen haben ihr eigenes Gedächtnis
    const adminZiel = (await senden('/backup/ziel', {})).daten.ordnerId;
    expect((await hochladen(adminZiel, [{ name: 'a.jpg', inhalt: bild(91) }])).daten.ergebnisse[0].status).toBe('neu');
  });

  it('meldet den KI-Stand und lässt nur Admins die KI umstellen', async () => {
    const stand = (await holen('/ki/stand')).daten;
    expect(stand.eingerichtet).toBe(false); // im Test gibt es keinen KI-Dienst
    expect(typeof stand.offen).toBe('number');
    expect((await holen('/suche?q=hund')).daten.kiAus).toBe(true);
    expect((await anfrage('PUT', '/ki/einstellungen', mia, { nurNachts: true })).status).toBe(403);
    expect((await anfrage('PUT', '/ki/einstellungen', admin, { nurNachts: true })).status).toBe(200);
    expect((await holen('/ki/stand')).daten.nurNachts).toBe(true);
    expect((await holen('/duplikate')).status).toBe(200);
    expect((await holen('/karte')).daten.punkte).toEqual([]);
  });

  it('lässt nur Admins das Arbeitstempo umstellen und merkt es sich', async () => {
    expect((await anfrage('GET', '/arbeitstempo', mia)).status).toBe(403);
    const vorher = (await anfrage('GET', '/arbeitstempo', admin)).daten;
    expect(vorher.tempo).toBe('sanft');
    expect(['aktiv', 'aus', 'nicht gefunden', 'gestört']).toContain(vorher.videoHardware);
    expect((await anfrage('PUT', '/arbeitstempo', mia, { tempo: 'voll' })).status).toBe(403);
    expect((await anfrage('PUT', '/arbeitstempo', admin, { tempo: 'schnell' })).status).toBe(400);
    expect((await anfrage('PUT', '/arbeitstempo', admin, { tempo: 'voll' })).daten.tempo).toBe('voll');
    expect((await anfrage('GET', '/arbeitstempo', admin)).daten.tempo).toBe('voll');
    await anfrage('PUT', '/arbeitstempo', admin, { tempo: 'sanft' });
  });

  it('zählt in der Statistik nur, was man sehen darf, auch als Admin kein fremdes Backup', async () => {
    expect((await app.inject({ url: '/api/statistik' })).statusCode).toBe(401);
    const vorher = (await holen('/statistik')).daten;
    const miaVorher = (await holen('/statistik', mia)).daten;
    // Gleich viele wie in der Zeitleiste: dieselbe Sichtbarkeit
    expect(vorher.fotos + vorher.videos).toBe((await holen('/zeitleiste?anzahl=1000')).daten.medien.length);
    expect(miaVorher.fotos + miaVorher.videos).toBe((await holen('/zeitleiste?anzahl=1000', mia)).daten.medien.length);
    expect(vorher.bereiche.find((x: any) => x.art === 'eigen')).toMatchObject({ name: 'Meine Fotos' });
    expect(vorher.neu).toHaveLength(12);

    // Mia sichert ein neues Foto: bei ihr zählt es, beim Admin ändert sich nichts
    const miaZiel = (await senden('/backup/ziel', {}, mia)).daten.ordnerId;
    const neu = bild(201);
    expect((await hochladen(miaZiel, [{ name: 'nur-mia.jpg', inhalt: neu }], mia)).daten.ergebnisse[0].status).toBe('neu');
    const nachher = (await holen('/statistik')).daten;
    const miaNachher = (await holen('/statistik', mia)).daten;
    expect(nachher.fotos).toBe(vorher.fotos);
    expect(nachher.bytes).toBe(vorher.bytes);
    expect(nachher.backup).toEqual(vorher.backup);
    expect(nachher.bereiche).toEqual(vorher.bereiche);
    expect(miaNachher.fotos).toBe(miaVorher.fotos + 1);
    expect(miaNachher.backup.anzahl).toBe(miaVorher.backup.anzahl + 1);
    expect(miaNachher.backup.bytes).toBe(miaVorher.backup.bytes + neu.length);

    // In der Datenbank liegt mehr, als der Admin zählt (Mias Backup und privater Bereich)
    const { db } = await import('./db/db.js');
    const alle = await db.selectFrom('medium').select(db.fn.countAll<number>().as('n')).where('vermisst_seit', 'is', null).executeTakeFirstOrThrow();
    expect(Number(alle.n)).toBeGreaterThan(nachher.fotos + nachher.videos);
  });

  it('zeigt den Systemzustand nur Admins', async () => {
    expect((await app.inject({ url: '/api/system/zustand' })).statusCode).toBe(401);
    expect((await holen('/system/zustand', mia)).status).toBe(403);
    const r = await holen('/system/zustand');
    expect(r.status).toBe(200);
    expect(r.daten).toMatchObject({
      version: expect.any(String),
      gestartetAm: expect.any(String),
      datenbank: { erreichbar: true },
      ki: { eingerichtet: false, erreichbar: false },
      ffmpeg: { vorhanden: expect.any(Boolean) },
    });
    expect(r.daten.laufzeitSekunden).toBeGreaterThanOrEqual(0);
    expect(r.daten.datenbank.bytes).toBeGreaterThan(0);
    expect(r.daten.speicher.map((s: any) => s.was)).toEqual(['bibliothek', 'daten']);
    expect(r.daten.speicher[0].gesamt).toBeGreaterThan(0);
    expect(r.daten.speicher[0].frei).toBeGreaterThanOrEqual(0);
    for (const art of ['vorschau', 'video', 'ki', 'abgleich']) expect(r.daten.arbeit[art]).toEqual({ offen: expect.any(Number), fehler: expect.any(Number) });
    expect(Array.isArray(r.daten.fehler)).toBe(true);
    expect(Array.isArray(r.daten.laufend)).toBe(true);
    expect(r.daten.verbrauch).toMatchObject({ kerne: expect.any(Number), cpuProzent: expect.any(Number) });
    expect(r.daten.verbrauch.speicher.belegt).toBeGreaterThan(0);
    expect(r.daten.verbrauch.prozesse.some((p: any) => p.art === 'server')).toBe(true);
  });

  it('meldet laufende Uploads in der Kurzfassung, fremde nur Admins', async () => {
    const { uploadBeginnt, aktivitaetLeeren } = await import('./library/aktivitaet.js');
    aktivitaetLeeren();
    expect((await app.inject({ url: '/api/system/aktivitaet' })).statusCode).toBe(401);
    const miaId = (await holen('/benutzer')).daten.benutzer.find((b: any) => b.benutzername === 'mia').id;
    const fertig = uploadBeginnt(miaId, 'Mia', true);
    const alsAdmin = await holen('/system/aktivitaet');
    expect(alsAdmin.status).toBe(200);
    expect(alsAdmin.daten.uploads).toEqual([expect.objectContaining({ name: 'Mia', eigen: false, backup: true })]);
    expect(Object.keys(alsAdmin.daten.arbeit).sort()).toEqual(['abgleich', 'ki', 'video', 'vorschau']);
    expect((await holen('/system/aktivitaet', mia)).daten.uploads).toEqual([expect.objectContaining({ eigen: true })]);
    fertig(3);
    // Kurz nach dem Ende zählt es noch (Pause zwischen zwei Dateien des Handys)
    expect((await holen('/system/aktivitaet')).daten.uploads[0].dateien).toBe(3);
    aktivitaetLeeren();
  });

  it('reiht fehlgeschlagene Dateien nur für Admins nochmals ein', async () => {
    expect((await senden('/system/fehler-wiederholen', {}, mia)).status).toBe(403);
    const r = await senden('/system/fehler-wiederholen', {});
    expect(r.status).toBe(200);
    expect(r.daten).toEqual({ vorschau: expect.any(Number), video: expect.any(Number), ki: 0 });
  });

  it('kürzt Pfade aus Fehlermeldungen', async () => {
    const { fehlerKuerzen } = await import('./routes/zustand.js');
    expect(fehlerKuerzen("ENOENT: no such file or directory, open '/bibliothek/Benutzer/Mia/Ferien 2026/a.jpg'")).toBe('ENOENT: no such file or directory, open …');
    expect(fehlerKuerzen('ffmpeg: C:\\Fotos\\geheim.mov kaputt\nzweite Zeile')).toBe('ffmpeg: … kaputt');
  });
});
