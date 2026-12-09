import { atempause, NACHT_BIS, NACHT_VON, parallelGrenze } from '../jobs/tempo.js';
import fs from 'node:fs/promises';
import { sql } from 'kysely';
import { config } from '../config.js';
import { db, einstellungLesen } from '../db/db.js';
import { vorschauMachen } from '../jobs/bearbeiter.js';
import { vorschauPfad } from '../media/vorschau.js';
import { analysieren, kiDienst, KiNichtErreichbar } from './client.js';
import { gesichterZuordnen, gesichtVektorMerken } from './personen.js';
import { ausBytes, clipIndex, gesichtIndex, zuBytes } from './vektoren.js';

/**
 * Die KI im Hintergrund: nimmt Fotos mit ki_status = 'offen' (neueste zuerst), schickt das grosse
 * Vorschaubild an den KI-Dienst und speichert Bildvektor, Gesichter und Text.
 * Der Status steht am Foto selbst, darum braucht es keine eigene Warteschlange und nach einem
 * Neustart geht es einfach weiter.
 */

export interface KiEinstellungen {
  /** KI überhaupt verwenden. */
  an: boolean;
  /** Sparmodus: nur nachts rechnen (für schwache NAS). */
  nurNachts: boolean;
}
export const KI_STANDARD: KiEinstellungen = { an: true, nurNachts: false };

let log: (text: string, fehler?: unknown) => void = () => {};
let laeuft = false;
let wecker: (() => void) | null = null;
export const kiZustand = { geladen: false, letzterFehler: null as string | null, proMinute: 0 };

export async function kiEinstellungen(): Promise<KiEinstellungen> {
  return { ...KI_STANDARD, ...(await einstellungLesen<Partial<KiEinstellungen>>('ki', {})) };
}

/** Lädt alle gespeicherten Vektoren in den Speicher (beim Start, in Portionen). */
export async function indexLaden(): Promise<void> {
  let ab = '00000000-0000-0000-0000-000000000000';
  for (;;) {
    const zeilen = await db.selectFrom('medium').select(['id', 'clip'])
      .where('clip', 'is not', null).where('id', '>', ab).orderBy('id').limit(5000).execute();
    for (const z of zeilen) clipIndex.setzen(z.id, ausBytes(z.clip!));
    if (zeilen.length < 5000) break;
    ab = zeilen[zeilen.length - 1].id;
  }
  let abId = 0;
  for (;;) {
    const zeilen = await db.selectFrom('gesicht').select(['id', 'vektor']).where('id', '>', abId).orderBy('id').limit(10000).execute();
    for (const z of zeilen) gesichtIndex.setzen(Number(z.id), ausBytes(z.vektor));
    if (zeilen.length < 10000) break;
    abId = Number(zeilen[zeilen.length - 1].id);
  }
  kiZustand.geladen = true;
}

/** Ein Foto analysieren und alles speichern. */
async function eines(id: string): Promise<void> {
  let bild: Buffer;
  try {
    bild = await fs.readFile(vorschauPfad(id, 'gross'));
  } catch {
    await vorschauMachen(id);
    bild = await fs.readFile(vorschauPfad(id, 'gross'));
  }
  let a;
  try {
    a = await analysieren(bild);
  } catch (f) {
    // Vorschaubild kaputt (z. B. Stromausfall beim Schreiben): neu erzeugen und nochmals versuchen
    if ((f as { status?: number }).status !== 422) throw f;
    await vorschauMachen(id);
    a = await analysieren(await fs.readFile(vorschauPfad(id, 'gross')));
  }
  const neueGesichter: number[] = [];

  await db.transaction().execute(async (t) => {
    // Inzwischen gelöscht oder wieder geändert? Dann nichts speichern.
    const noch = await t.selectFrom('medium').select('ki_status').where('id', '=', id).forUpdate().executeTakeFirst();
    if (!noch || noch.ki_status !== 'offen') return;
    await t.updateTable('medium').set({
      clip: a.clip ? zuBytes(a.clip) : null,
      bildtext: a.text?.trim() || null,
      ki_status: 'fertig',
    }).where('id', '=', id).execute();

    const alte = await t.deleteFrom('gesicht').where('medium_id', '=', id).where('manuell', '=', false).returning('id').execute();
    for (const g of alte) gesichtIndex.entfernen(Number(g.id));
    for (const g of a.gesichter ?? []) {
      const [x, y, b, h] = g.box;
      const z = await t.insertInto('gesicht')
        .values({ medium_id: id, x, y, b, h, score: g.score, vektor: zuBytes(g.vektor) })
        .returning('id').executeTakeFirstOrThrow();
      const gid = Number(z.id);
      const v = Float32Array.from(g.vektor);
      gesichtIndex.setzen(gid, v);
      gesichtVektorMerken(gid, v);
      neueGesichter.push(gid);
    }
  });
  if (a.clip) clipIndex.setzen(id, Float32Array.from(a.clip));
  if (neueGesichter.length) await gesichterZuordnen(neueGesichter);
}

function warten(ms: number): Promise<void> {
  return new Promise((fertig) => {
    const t = setTimeout(() => { wecker = null; fertig(); }, ms);
    wecker = () => { clearTimeout(t); wecker = null; fertig(); };
  });
}

/** Neue Fotos sind da: die Schleife sofort weiterlaufen lassen statt zu warten. */
export function kiWecken(): void {
  wecker?.();
}

export async function kiSchleife(logger: typeof log): Promise<void> {
  log = logger;
  if (laeuft) return;
  laeuft = true;
  let gemeldetNichtErreichbar = false;
  const zeiten: number[] = [];

  while (laeuft) {
    try {
      if (!config.kiUrls.length) return;
      const e = await kiEinstellungen();
      const stunde = new Date().getHours();
      if (!e.an || (e.nurNachts && (stunde < NACHT_VON || stunde >= NACHT_BIS))) {
        await warten(5 * 60_000);
        continue;
      }
      if (!(await kiDienst())) {
        if (!gemeldetNichtErreichbar) log(`KI-Dienst nicht erreichbar (${config.kiUrls.join(', ')}), versuche es weiter`);
        gemeldetNichtErreichbar = true;
        await warten(60_000);
        continue;
      }
      if (gemeldetNichtErreichbar) log('KI-Dienst wieder erreichbar');
      gemeldetNichtErreichbar = false;

      const offen = await db.selectFrom('medium').select('id')
        .where('ki_status', '=', 'offen').where('vorschau_status', '=', 'fertig').where('vermisst_seit', 'is', null)
        .orderBy(sql`aufgenommen_am desc nulls last`).limit(config.kiParallel * 8).execute();
      if (!offen.length) {
        kiZustand.proMinute = 0;
        await warten(30_000);
        continue;
      }

      // In kleinen Gruppen parallel; bricht ab, sobald der Dienst wegfällt
      let abbrechen = false;
      const parallel = parallelGrenze(config.kiParallel);
      for (let i = 0; i < offen.length && !abbrechen && laeuft; i += parallel) {
        const beginn = Date.now();
        await Promise.all(offen.slice(i, i + parallel).map(async ({ id }) => {
          try {
            await eines(id);
            zeiten.push(Date.now());
          } catch (f) {
            if (f instanceof KiNichtErreichbar) {
              abbrechen = true;
              return;
            }
            kiZustand.letzterFehler = (f as Error).message;
            log(`KI-Analyse für ${id} fehlgeschlagen`, f);
            await db.updateTable('medium').set({ ki_status: 'fehler' }).where('id', '=', id).execute();
          }
        }));
        await atempause(Date.now() - beginn);
      }
      while (zeiten.length && zeiten[0] < Date.now() - 60_000) zeiten.shift();
      kiZustand.proMinute = zeiten.length;
    } catch (f) {
      log('KI-Schleife gestört', f);
      await warten(60_000);
    }
  }
}

export function kiStoppen(): void {
  laeuft = false;
  wecker?.();
}

/** Fehlgeschlagene noch einmal versuchen (z. B. nach einem Update des KI-Dienstes). */
export async function kiFehlerWiederholen(): Promise<number> {
  const r = await db.updateTable('medium').set({ ki_status: 'offen' }).where('ki_status', '=', 'fehler').executeTakeFirst();
  kiWecken();
  return Number(r.numUpdatedRows);
}
