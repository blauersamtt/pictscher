import fs from 'node:fs/promises';
import path from 'node:path';
import { config } from '../config.js';
import { sql } from 'kysely';
import { db, type Benutzer, type Bibliothek, type BibliothekArt } from '../db/db.js';
import { einreihen } from '../jobs/warteschlange.js';
import { konflikt, ungueltig, verboten } from '../lib/fehler.js';
import { absolut, nameGueltig } from '../lib/pfad.js';
import { passwortGenug, passwortHashen } from '../auth/anmeldung.js';
import { BEARBEITEN, ordnerMitRecht } from './rechte.js';
import { ordnerSicherstellen } from './scanner.js';
import { beobachten, nichtMehrBeobachten } from './waechter.js';

/**
 * Bibliotheken = die Wurzeln, die Pictscher kennt:
 *   <bibliothek>/Benutzer/<Name>   privater Bereich je Person
 *   <bibliothek>/Familie           gemeinsamer Bereich
 *   <bibliothek>/<Name>            weitere Hauptordner, die jemand anlegt
 *   <bibliothek>/Backup/<Name>     Handy-Backup, ein Unterordner pro Person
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

/** Diese Namen braucht Pictscher selbst direkt in der Bibliothek. */
const RESERVIERT = new Set(['benutzer', 'familie', 'backup']);

/**
 * Neuer Hauptordner direkt in der Bibliothek (neben «Familie»). Wer ihn anlegt, darf alles darin;
 * mit [fuerAlle] bekommen auch alle anderen Personen Zugriff.
 */
export async function hauptordnerAnlegen(b: Benutzer, roh: string, fuerAlle: boolean): Promise<{ id: string }> {
  const name = nameGueltig(roh);
  if (RESERVIERT.has(name.toLowerCase())) throw konflikt(`Den Namen „${name}“ braucht Pictscher selbst.`);
  const vergeben = await db.selectFrom('bibliothek').select('id')
    .where(sql<boolean>`lower(name) = lower(${name})`).where('art', 'in', ['familie', 'gemeinsam', 'backup']).executeTakeFirst();
  if (vergeben) throw konflikt(`Einen Hauptordner „${name}“ gibt es schon.`);
  const bib = await bibliothekAnlegen({ name, pfad: path.join(config.bibliothekPfad, name), art: 'gemeinsam', besitzerId: null });
  const wurzel = await ordnerSicherstellen(bib, '');
  const personen = fuerAlle ? await db.selectFrom('benutzer').select('id').where('deaktiviert_am', 'is', null).execute() : [{ id: b.id }];
  await db.insertInto('freigabe')
    .values(personen.map((p) => ({ ordner_id: wurzel, benutzer_id: p.id, stufe: BEARBEITEN, erteilt_von: b.id })))
    .onConflict((oc) => oc.columns(['ordner_id', 'benutzer_id']).doNothing()).execute();
  return { id: wurzel };
}

/** Entfernt einen selbst angelegten Hauptordner, aber nur wenn er leer ist. */
export async function hauptordnerEntfernen(b: Benutzer, ordnerId: string): Promise<void> {
  const o = await ordnerMitRecht(b, ordnerId, BEARBEITEN);
  if (o.rel_pfad !== '' || o.bib.art !== 'gemeinsam') throw ungueltig('Nur selbst angelegte Hauptordner lassen sich so entfernen.');
  const inhalt = await fs.readdir(o.bib.pfad).catch(() => []);
  if (inhalt.some((n) => !n.startsWith('.'))) throw konflikt('Der Hauptordner ist nicht leer. Leere ihn zuerst.');
  await nichtMehrBeobachten(o.bib.id);
  await db.deleteFrom('bibliothek').where('id', '=', o.bib.id).execute();
  await fs.rm(o.bib.pfad, { recursive: true, force: true });
}

export async function backupSicherstellen(): Promise<Bibliothek> {
  const da = await db.selectFrom('bibliothek').selectAll().where('art', '=', 'backup').executeTakeFirst();
  if (da) return da;
  return bibliothekAnlegen({ name: 'Backup', pfad: path.join(config.bibliothekPfad, 'Backup'), art: 'backup', besitzerId: null });
}

/**
 * Der Backup-Ordner einer Person: `Backup/<Name>`. Entsteht beim ersten Backup.
 * Die Person darf darin alles, andere (ausser Admins) sehen ihn nicht.
 */
export async function backupZielFuer(b: Benutzer): Promise<string> {
  if (b.deaktiviert_am) throw verboten();
  const bib = await backupSicherstellen();
  const da = await db.selectFrom('freigabe as f').innerJoin('ordner as o', 'o.id', 'f.ordner_id').select('o.id')
    .where('f.benutzer_id', '=', b.id).where('o.bibliothek_id', '=', bib.id).where('o.vermisst_seit', 'is', null)
    .where('o.rel_pfad', '<>', '').where(sql<boolean>`strpos(o.rel_pfad, '/') = 0`).executeTakeFirst();
  if (da) return da.id;
  let name: string;
  try {
    name = nameGueltig(b.anzeigename);
  } catch {
    name = b.benutzername;
  }
  // Gehört der Ordner schon jemand anderem (gleicher Anzeigename)? Dann der Benutzername.
  const fremd = await db.selectFrom('freigabe as f').innerJoin('ordner as o', 'o.id', 'f.ordner_id').select('f.benutzer_id')
    .where('o.bibliothek_id', '=', bib.id).where(sql<boolean>`lower(o.rel_pfad) = lower(${name})`).executeTakeFirst();
  if (fremd && fremd.benutzer_id !== b.id) name = b.benutzername;
  await fs.mkdir(absolut(bib.pfad, name), { recursive: true });
  const id = await ordnerSicherstellen(bib, name);
  await db.insertInto('freigabe').values({ ordner_id: id, benutzer_id: b.id, stufe: BEARBEITEN, erteilt_von: null })
    .onConflict((oc) => oc.columns(['ordner_id', 'benutzer_id']).doNothing()).execute();
  return id;
}

/** Blendet einen Eintrag der Seitenleiste für diese Person aus oder wieder ein. */
export async function ausblenden(b: Benutzer, ordnerId: string, aus: boolean): Promise<void> {
  if (!/^[0-9a-f-]{36}$/i.test(ordnerId)) throw ungueltig('Ungültige Ordner-ID.');
  await db.updateTable('benutzer').set({
    ausgeblendet: aus
      ? sql`array_append(array_remove(ausgeblendet, ${ordnerId}::uuid), ${ordnerId}::uuid)`
      : sql`array_remove(ausgeblendet, ${ordnerId}::uuid)`,
  }).where('id', '=', b.id).execute();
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
