import fs from 'node:fs/promises';
import path from 'node:path';
import { config } from '../config.js';
import { sql } from 'kysely';
import { db, type Benutzer, type Bibliothek, type BibliothekArt } from '../db/db.js';
import { einreihen } from '../jobs/warteschlange.js';
import { konflikt, ungueltig, verboten } from '../lib/fehler.js';
import { absolut, nameGueltig, wirdIgnoriert } from '../lib/pfad.js';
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

/** Liegt a in b, b in a, oder sind sie gleich? */
export function pfadeUeberlappen(a: string, b: string): boolean {
  const drin = (eltern: string, kind: string) => {
    const rel = path.relative(eltern, kind);
    return rel === '' || (!rel.startsWith('..') && !path.isAbsolute(rel));
  };
  return drin(a, b) || drin(b, a);
}

/**
 * Ein eingebundener Ordner darf weder die Bibliothek noch die internen Daten enthalten oder darin liegen,
 * und sich nicht mit einem anderen eingebundenen Ordner überschneiden. Sonst könnte ein Admin über
 * «Ordner einbinden» private Bereiche und Backups anderer lesen.
 */
async function externerPfadErlaubt(pfad: string): Promise<void> {
  const echt = async (p: string) => fs.realpath(p).catch(() => path.resolve(p));
  for (const geschuetzt of [config.bibliothekPfad, config.datenPfad]) {
    if (pfadeUeberlappen(pfad, await echt(geschuetzt))) {
      throw ungueltig('Dieser Ordner überschneidet sich mit der Pictscher-Bibliothek oder ihren internen Daten. Bitte einen Ordner ausserhalb wählen.');
    }
  }
  for (const bib of await db.selectFrom('bibliothek').select(['pfad', 'name']).execute()) {
    if (pfadeUeberlappen(pfad, await echt(bib.pfad))) {
      throw konflikt(`Dieser Ordner überschneidet sich mit dem schon eingebundenen Bereich «${bib.name}».`);
    }
  }
}

/**
 * Zählt, wie oft Pictscher gerade selbst einen Hauptordner anlegt oder umbenennt. Solange das läuft,
 * sucht [hauptordnerEntdecken] nicht: sonst sähe es den Ordner, bevor er in der Datenbank steht.
 */
let eigeneArbeit = 0;

async function alsEigeneArbeit<T>(fn: () => Promise<T>): Promise<T> {
  eigeneArbeit++;
  try {
    return await fn();
  } finally {
    eigeneArbeit--;
  }
}

export function bibliothekAnlegen(werte: { name: string; pfad: string; art: BibliothekArt; besitzerId: string | null; nurLesen?: boolean }): Promise<Bibliothek> {
  return werte.art === 'extern' ? bibliothekEintragen(werte) : alsEigeneArbeit(() => bibliothekEintragen(werte));
}

async function bibliothekEintragen(werte: { name: string; pfad: string; art: BibliothekArt; besitzerId: string | null; nurLesen?: boolean }): Promise<Bibliothek> {
  let pfad = path.resolve(werte.pfad);
  if (werte.art === 'extern') {
    const st = await fs.stat(pfad).catch(() => null);
    if (!st?.isDirectory()) throw ungueltig(`Den Ordner ${pfad} gibt es nicht (oder er ist im Container nicht eingebunden).`);
    // Verknüpfungen auflösen, damit niemand über einen Umweg die Bibliothek selbst einbindet
    pfad = await fs.realpath(pfad);
    await externerPfadErlaubt(pfad);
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

let entdeckenLaeuft = false;

/**
 * Findet Ordner, die jemand direkt auf dem NAS neben «Familie» angelegt hat (z. B. über die Freigabe im Explorer),
 * und trägt sie als Hauptordner ein. Admins sehen sie sofort, alle anderen erst nach einer Freigabe.
 * Gibt die Namen der neuen Hauptordner zurück.
 */
export async function hauptordnerEntdecken(): Promise<string[]> {
  if (entdeckenLaeuft || eigeneArbeit > 0) return [];
  entdeckenLaeuft = true;
  try {
    const eintraege = await fs.readdir(config.bibliothekPfad, { withFileTypes: true }).catch(() => []);
    const bibs = await db.selectFrom('bibliothek').select(['name', 'pfad', 'art']).execute();
    // Hat Pictscher währenddessen selbst etwas angelegt oder umbenannt, beim nächsten Mal weitersuchen
    if (eigeneArbeit > 0) return [];
    const pfade = new Set(bibs.map((b) => b.pfad));
    const namen = new Set(bibs.filter((b) => b.art !== 'extern' && b.art !== 'benutzer').map((b) => b.name.normalize('NFC').toLowerCase()));
    const neu: string[] = [];
    for (const e of eintraege) {
      if (!e.isDirectory() || wirdIgnoriert(e.name)) continue;
      let name: string;
      try {
        name = nameGueltig(e.name);
      } catch {
        continue;
      }
      const pfad = path.join(config.bibliothekPfad, e.name);
      if (name !== e.name.normalize('NFC') || RESERVIERT.has(name.toLowerCase()) || pfade.has(pfad) || namen.has(name.toLowerCase())) continue;
      try {
        await bibliothekEintragen({ name, pfad, art: 'gemeinsam', besitzerId: null });
        namen.add(name.toLowerCase());
        neu.push(name);
      } catch (fehler) {
        log(`Neuer Ordner «${name}» konnte nicht übernommen werden`, fehler);
      }
    }
    return neu;
  } finally {
    entdeckenLaeuft = false;
  }
}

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
export function hauptordnerEntfernen(b: Benutzer, ordnerId: string): Promise<void> {
  return alsEigeneArbeit(() => entfernen(b, ordnerId));
}

async function entfernen(b: Benutzer, ordnerId: string): Promise<void> {
  const o = await ordnerMitRecht(b, ordnerId, BEARBEITEN);
  if (o.rel_pfad !== '' || o.bib.art !== 'gemeinsam') throw ungueltig('Nur selbst angelegte Hauptordner lassen sich so entfernen.');
  const inhalt = await fs.readdir(o.bib.pfad).catch(() => []);
  if (inhalt.some((n) => !n.startsWith('.'))) throw konflikt('Der Hauptordner ist nicht leer. Leere ihn zuerst.');
  await nichtMehrBeobachten(o.bib.id);
  await db.deleteFrom('bibliothek').where('id', '=', o.bib.id).execute();
  await fs.rm(o.bib.pfad, { recursive: true, force: true });
}

/**
 * Benennt einen Hauptordner um (selbst angelegte und «Familie»): der echte Ordner auf dem NAS
 * bekommt den neuen Namen, Fotos, Freigaben und Gesichter bleiben, weil alles relativ gespeichert ist.
 */
export function hauptordnerUmbenennen(bib: Bibliothek, wurzelId: string, roh: string): Promise<void> {
  return alsEigeneArbeit(() => umbenennen(bib, wurzelId, roh));
}

async function umbenennen(bib: Bibliothek, wurzelId: string, roh: string): Promise<void> {
  if (bib.art !== 'gemeinsam' && bib.art !== 'familie') throw ungueltig('Diesen Ordner kann man nicht umbenennen.');
  const name = nameGueltig(roh);
  if (name === bib.name) return;
  const nurGross = name.toLowerCase() === bib.name.toLowerCase();
  if (!nurGross) {
    // «Familie» darf der Familienordner wieder heissen, sonst sind die Namen für Pictscher reserviert
    const eigenerName = bib.art === 'familie' && name.toLowerCase() === 'familie';
    if (RESERVIERT.has(name.toLowerCase()) && !eigenerName) throw konflikt(`Den Namen „${name}“ braucht Pictscher selbst.`);
    const vergeben = await db.selectFrom('bibliothek').select('id').where('id', '<>', bib.id)
      .where(sql<boolean>`lower(name) = lower(${name})`).where('art', 'in', ['familie', 'gemeinsam', 'backup']).executeTakeFirst();
    if (vergeben) throw konflikt(`Einen Hauptordner „${name}“ gibt es schon.`);
  }
  const nach = path.join(path.dirname(bib.pfad), name);
  if (!nurGross && (await fs.access(nach).then(() => true, () => false))) throw konflikt(`Einen Ordner „${name}“ gibt es auf dem NAS schon.`);
  // Während des Umbenennens nicht beobachten (unter Windows hält der Wächter den Ordner sonst fest)
  await nichtMehrBeobachten(bib.id);
  try {
    await fs.rename(bib.pfad, nach);
  } catch (fehler) {
    beobachten(bib, log);
    throw fehler;
  }
  try {
    await db.transaction().execute(async (tx) => {
      await tx.updateTable('bibliothek').set({ name, pfad: nach }).where('id', '=', bib.id).execute();
      await tx.updateTable('ordner').set({ name }).where('id', '=', wurzelId).execute();
    });
  } catch (fehler) {
    await fs.rename(nach, bib.pfad).catch(() => {});
    beobachten(bib, log);
    throw fehler;
  }
  beobachten({ ...bib, name, pfad: nach }, log);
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
  let wunsch: string;
  try {
    wunsch = nameGueltig(b.anzeigename);
  } catch {
    wunsch = b.benutzername;
  }
  // Gehört der Ordner schon jemand anderem (gleicher Anzeige- oder Benutzername)? Dann einen freien Namen suchen,
  // sonst bekäme die neue Person Zugriff auf das Backup der anderen.
  const kandidaten = [wunsch, b.benutzername, ...Array.from({ length: 50 }, (_, i) => `${b.benutzername}-${i + 2}`)];
  let name: string | null = null;
  for (const k of kandidaten) {
    const fremd = await db.selectFrom('freigabe as f').innerJoin('ordner as o', 'o.id', 'f.ordner_id').select('f.benutzer_id')
      .where('o.bibliothek_id', '=', bib.id).where('f.benutzer_id', '<>', b.id)
      .where(sql<boolean>`(lower(o.rel_pfad) = lower(${k}) or starts_with(lower(o.rel_pfad), lower(${k + '/'})))`).executeTakeFirst();
    if (!fremd) {
      name = k;
      break;
    }
  }
  if (!name) throw konflikt('Für das Backup wurde kein freier Ordnername gefunden.');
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
