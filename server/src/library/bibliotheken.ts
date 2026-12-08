import fs from 'node:fs/promises';
import path from 'node:path';
import { config } from '../config.js';
import { db, type Benutzer, type Bibliothek, type BibliothekArt } from '../db/db.js';
import { einreihen } from '../jobs/warteschlange.js';
import { konflikt, ungueltig } from '../lib/fehler.js';
import { nameGueltig } from '../lib/pfad.js';
import { passwortGenug, passwortHashen } from '../auth/anmeldung.js';
import { BEARBEITEN } from './rechte.js';
import { ordnerSicherstellen } from './scanner.js';
import { beobachten, nichtMehrBeobachten } from './waechter.js';

/**
 * Bibliotheken = die Wurzeln, die Pictscher kennt:
 *   <bibliothek>/Benutzer/<Name>   privater Bereich je Person
 *   <bibliothek>/Familie           gemeinsamer Bereich
 *   beliebige eingebundene Ordner  (z. B. /extern/Fotoarchiv), optional nur zum Ansehen
 */

let log: (text: string, fehler?: unknown) => void = (t, f) => console.error(t, f ?? '');
export function bibliothekLogSetzen(l: typeof log): void {
  log = l;
}

export async function bibliothekAnlegen(werte: { name: string; pfad: string; art: BibliothekArt; besitzerId: string | null; nurLesen?: boolean }): Promise<Bibliothek> {
  const pfad = path.resolve(werte.pfad);
  if (werte.art === 'extern') {
    const st = await fs.stat(pfad).catch(() => null);
    if (!st?.isDirectory()) throw ungueltig(`Den Ordner ${pfad} gibt es nicht (oder er ist im Container nicht eingebunden).`);
  } else {
    await fs.mkdir(pfad, { recursive: true });
  }
  const schon = await db.selectFrom('bibliothek').select('id').where('pfad', '=', pfad).executeTakeFirst();
  if (schon) throw konflikt('Dieser Ordner ist schon eingebunden.');
  const bib = await db.insertInto('bibliothek').values({
    name: werte.name, pfad, art: werte.art, besitzer_id: werte.besitzerId, nur_lesen: werte.nurLesen ?? false,
  }).returningAll().executeTakeFirstOrThrow();
  await ordnerSicherstellen(bib, '');
  beobachten(bib, log);
  await einreihen('vollscan', { bibliothek: bib.id });
  return bib;
}

export async function bibliothekEntfernen(id: string): Promise<void> {
  const bib = await db.selectFrom('bibliothek').selectAll().where('id', '=', id).executeTakeFirst();
  if (!bib) return;
  if (bib.art !== 'extern') throw ungueltig('Nur eingebundene Ordner können entfernt werden.');
  await nichtMehrBeobachten(bib.id);
  // Löscht nur den Index (über ON DELETE CASCADE), nie die Dateien
  await db.deleteFrom('bibliothek').where('id', '=', bib.id).execute();
}

export async function familieSicherstellen(): Promise<Bibliothek> {
  const da = await db.selectFrom('bibliothek').selectAll().where('art', '=', 'familie').executeTakeFirst();
  if (da) return da;
  return bibliothekAnlegen({ name: 'Familie', pfad: path.join(config.bibliothekPfad, 'Familie'), art: 'familie', besitzerId: null });
}

export function benutzernameGueltig(roh: string): string {
  const name = roh.trim().toLowerCase();
  if (!/^[a-z0-9][a-z0-9._-]{1,31}$/.test(name)) {
    throw ungueltig('Benutzername: 2–32 Zeichen, nur a–z, 0–9, Punkt, Strich und Unterstrich.');
  }
  return name;
}

/** Legt eine Person an, mit eigenem Bereich und Zugriff auf "Familie". */
export async function benutzerAnlegen(
  werte: { benutzername: string; anzeigename: string; passwort: string; istAdmin: boolean; speicherlimitBytes?: number | null },
  erteiltVon: string | null,
): Promise<Benutzer> {
  const benutzername = benutzernameGueltig(werte.benutzername);
  const anzeigename = werte.anzeigename.trim().slice(0, 80) || benutzername;
  passwortGenug(werte.passwort);
  const schon = await db.selectFrom('benutzer').select('id').where('benutzername', '=', benutzername).executeTakeFirst();
  if (schon) throw konflikt(`Den Benutzernamen „${benutzername}“ gibt es schon.`);

  const b = await db.insertInto('benutzer').values({
    benutzername, anzeigename, passwort_hash: await passwortHashen(werte.passwort), ist_admin: werte.istAdmin,
    speicherlimit_bytes: werte.speicherlimitBytes ?? null,
  }).returningAll().executeTakeFirstOrThrow();

  // Ordnername: Anzeigename, wenn das ein gültiger und freier Ordnername ist, sonst der Benutzername
  let ordnername: string;
  try {
    ordnername = nameGueltig(anzeigename);
  } catch {
    ordnername = benutzername;
  }
  let pfad = path.join(config.bibliothekPfad, 'Benutzer', ordnername);
  if (await db.selectFrom('bibliothek').select('id').where('pfad', '=', path.resolve(pfad)).executeTakeFirst()) {
    pfad = path.join(config.bibliothekPfad, 'Benutzer', benutzername);
  }
  try {
    await bibliothekAnlegen({ name: anzeigename, pfad, art: 'benutzer', besitzerId: b.id });
    const familie = await familieSicherstellen();
    const wurzel = await ordnerSicherstellen(familie, '');
    await db.insertInto('freigabe').values({ ordner_id: wurzel, benutzer_id: b.id, stufe: BEARBEITEN, erteilt_von: erteiltVon })
      .onConflict((oc) => oc.columns(['ordner_id', 'benutzer_id']).doNothing()).execute();
  } catch (fehler) {
    const eigene = await db.selectFrom('bibliothek').select('id').where('besitzer_id', '=', b.id).execute();
    for (const { id } of eigene) await nichtMehrBeobachten(id);
    await db.deleteFrom('bibliothek').where('besitzer_id', '=', b.id).execute();
    await db.deleteFrom('benutzer').where('id', '=', b.id).execute();
    throw fehler;
  }
  return b;
}
