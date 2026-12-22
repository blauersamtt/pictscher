import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import { constants as fsKonstanten, createWriteStream } from 'node:fs';
import path from 'node:path';
import { pipeline } from 'node:stream/promises';
import { Transform, type Readable } from 'node:stream';
import { sql } from 'kysely';
import { config } from '../config.js';
import { db, type Benutzer, type Bibliothek, type BibliothekArt } from '../db/db.js';
import { einreihen } from '../jobs/warteschlange.js';
import { konflikt, nichtGefunden, ungueltig, verboten } from '../lib/fehler.js';
import { absolut, INTERN, nameGueltig, relEltern, relLiegtIn, relName, relVerbinden } from '../lib/pfad.js';
import { artVon } from '../media/arten.js';
import { videoLoeschen } from '../media/video.js';
import { vorschauLoeschen } from '../media/vorschau.js';
import { BEARBEITEN, HOCHLADEN, ordnerMitRecht, PRIVATE_ARTEN, sichtbarSql, stufeFuer, type OrdnerMitBib } from './rechte.js';
import { dateiAbgleichen, ordnerSicherstellen } from './scanner.js';
import { hauptordnerUmbenennen } from './bibliotheken.js';

/**
 * Alles, was Pictscher an Ordnern und Dateien verändert. Immer zuerst auf der Festplatte,
 * dann in der Datenbank. Schlägt die Datenbank fehl, wird die Festplatte zurückgedreht.
 */

const imTeilbaum = (rel: string) => sql<boolean>`(rel_pfad = ${rel} or starts_with(rel_pfad, ${rel + '/'}))`;

async function existiert(p: string): Promise<boolean> {
  return fs.access(p).then(() => true, () => false);
}

/** "IMG_1.jpg" → "IMG_1 (2).jpg", falls schon vorhanden. */
async function freierName(ordnerAbs: string, name: string): Promise<string> {
  if (!(await existiert(path.join(ordnerAbs, name)))) return name;
  const punkt = name.lastIndexOf('.');
  const basis = punkt > 0 ? name.slice(0, punkt) : name;
  const endung = punkt > 0 ? name.slice(punkt) : '';
  for (let i = 2; i < 10_000; i++) {
    const kandidat = `${basis} (${i})${endung}`;
    if (!(await existiert(path.join(ordnerAbs, kandidat)))) return kandidat;
  }
  throw konflikt('Kein freier Name gefunden.');
}

/**
 * Legt eine Datei unter einem freien Namen im Ordner ab und überschreibt dabei nie eine bestehende Datei, auch nicht,
 * wenn gleichzeitig eine andere Anfrage denselben Namen wählt: Der harte Link schlägt atomar fehl, wenn der Name
 * schon belegt ist, dann kommt der nächste Name dran. Wo harte Links nicht gehen (anderes Laufwerk, manche
 * Netzlaufwerke), wird exklusiv kopiert (COPYFILE_EXCL, ebenfalls atomar). Gibt den gewählten Namen zurück.
 */
async function exklusivAblegen(von: string, ordnerAbs: string, name: string): Promise<string> {
  for (let versuch = 0; versuch < 100; versuch++) {
    const kandidat = await freierName(ordnerAbs, name);
    const nach = path.join(ordnerAbs, kandidat);
    try {
      await fs.link(von, nach);
    } catch (fehler) {
      const code = (fehler as NodeJS.ErrnoException).code;
      if (code === 'EEXIST') continue;
      if (!['EXDEV', 'EPERM', 'ENOTSUP', 'EOPNOTSUPP', 'ENOSYS', 'EINVAL', 'EACCES'].includes(code ?? '')) throw fehler;
      try {
        await fs.copyFile(von, nach, fsKonstanten.COPYFILE_EXCL);
      } catch (f2) {
        if ((f2 as NodeJS.ErrnoException).code === 'EEXIST') continue;
        throw f2;
      }
      const s = await fs.stat(von);
      await fs.utimes(nach, s.atime, s.mtime);
    }
    await fs.rm(von, { force: true });
    return kandidat;
  }
  throw konflikt('Kein freier Name gefunden.');
}

/** Verschieben, auch über Laufwerksgrenzen (dann kopieren + löschen, Zeitstempel bleiben). */
async function bewegen(von: string, nach: string): Promise<void> {
  try {
    await fs.rename(von, nach);
  } catch (fehler) {
    if ((fehler as NodeJS.ErrnoException).code !== 'EXDEV') throw fehler;
    await fs.cp(von, nach, { recursive: true, preserveTimestamps: true, errorOnExist: true, force: false });
    await fs.rm(von, { recursive: true, force: true });
  }
}

/** Begleitdateien (Lightroom/digiKam): foto.jpg.xmp und foto.xmp */
function begleitdateien(name: string): string[] {
  const punkt = name.lastIndexOf('.');
  return [`${name}.xmp`, ...(punkt > 0 ? [`${name.slice(0, punkt)}.xmp`] : [])];
}

// ───────────────────────────── Ordner ─────────────────────────────

export async function ordnerAnlegen(b: Benutzer, elternId: string, rohName: string): Promise<{ id: string; name: string }> {
  const eltern = await ordnerMitRecht(b, elternId, HOCHLADEN);
  const name = nameGueltig(rohName);
  const rel = relVerbinden(eltern.rel_pfad, name);
  const ziel = absolut(eltern.bib.pfad, rel);
  if (await existiert(ziel)) throw konflikt(`„${name}“ gibt es hier schon.`);
  try {
    await fs.mkdir(ziel);
  } catch (fehler) {
    // Gleichzeitig angelegt (z. B. Doppelklick): Konflikt statt Absturz
    if ((fehler as NodeJS.ErrnoException).code === 'EEXIST') throw konflikt(`„${name}“ gibt es hier schon.`);
    throw fehler;
  }
  const id = await ordnerSicherstellen(eltern.bib, rel);
  return { id, name };
}

/** Verschiebt/benennt einen Ordner-Teilbaum in der Datenbank um (Festplatte ist schon erledigt). */
async function teilbaumUmhaengen(quelle: OrdnerMitBib, zielBib: Bibliothek, zielRel: string, neueElternId: string): Promise<void> {
  await db.transaction().execute(async (tx) => {
    // Alte, vermisste Einträge am Zielort stören die Eindeutigkeit
    await tx.deleteFrom('ordner').where('bibliothek_id', '=', zielBib.id).where(imTeilbaum(zielRel)).where('vermisst_seit', 'is not', null).execute();
    const ids = tx.selectFrom('ordner').select('id').where('bibliothek_id', '=', quelle.bibliothek_id).where(imTeilbaum(quelle.rel_pfad));
    await tx.updateTable('medium').set({ bibliothek_id: zielBib.id }).where('ordner_id', 'in', ids).execute();
    await sql`update ordner set bibliothek_id = ${zielBib.id},
        rel_pfad = ${zielRel} || substr(rel_pfad, ${quelle.rel_pfad.length + 1})
      where bibliothek_id = ${quelle.bibliothek_id} and (rel_pfad = ${quelle.rel_pfad} or starts_with(rel_pfad, ${quelle.rel_pfad + '/'}))`.execute(tx);
    await tx.updateTable('ordner').set({ name: relName(zielRel), eltern_id: neueElternId }).where('id', '=', quelle.id).execute();
  });
}

export async function ordnerUmbenennen(b: Benutzer, id: string, rohName: string): Promise<void> {
  const o = await ordnerMitRecht(b, id, BEARBEITEN);
  if (o.rel_pfad === '') {
    // Hauptordner (selbst angelegte und «Familie») lassen sich umbenennen, persönliche Bereiche nicht
    if (o.bib.art === 'gemeinsam' || o.bib.art === 'familie') return hauptordnerUmbenennen(o.bib, o.id, rohName);
    throw ungueltig('Den obersten Ordner eines Bereichs kann man nicht umbenennen.');
  }
  const name = nameGueltig(rohName);
  if (name === o.name) return;
  const neuRel = relVerbinden(relEltern(o.rel_pfad), name);
  const von = absolut(o.bib.pfad, o.rel_pfad);
  const nach = absolut(o.bib.pfad, neuRel);
  // Nur Gross-/Kleinschreibung geändert? Auf Windows/SMB ist das derselbe Pfad.
  if (name.toLowerCase() !== o.name.toLowerCase() && (await existiert(nach))) throw konflikt(`„${name}“ gibt es hier schon.`);
  await fs.rename(von, nach);
  try {
    await teilbaumUmhaengen(o, o.bib, neuRel, o.eltern_id!);
  } catch (fehler) {
    await fs.rename(nach, von).catch(() => {});
    throw fehler;
  }
}

export async function ordnerVerschieben(b: Benutzer, id: string, zielId: string): Promise<void> {
  const o = await ordnerMitRecht(b, id, BEARBEITEN);
  if (o.rel_pfad === '') throw ungueltig('Den obersten Ordner eines Bereichs kann man nicht verschieben.');
  const ziel = await ordnerMitRecht(b, zielId, HOCHLADEN);
  if (ziel.id === o.eltern_id) return;
  if (ziel.bibliothek_id === o.bibliothek_id && relLiegtIn(ziel.rel_pfad, o.rel_pfad)) {
    throw ungueltig('Ein Ordner kann nicht in sich selbst verschoben werden.');
  }
  const neuRel = relVerbinden(ziel.rel_pfad, o.name);
  const von = absolut(o.bib.pfad, o.rel_pfad);
  const nach = absolut(ziel.bib.pfad, neuRel);
  if (await existiert(nach)) throw konflikt(`Im Ziel gibt es schon einen Ordner „${o.name}“.`);
  await bewegen(von, nach);
  try {
    await teilbaumUmhaengen(o, ziel.bib, neuRel, ziel.id);
  } catch (fehler) {
    await bewegen(nach, von).catch(() => {});
    throw fehler;
  }
}

// ───────────────────────────── Medien ─────────────────────────────

async function medienMitRecht(b: Benutzer, ids: string[], noetig: number) {
  if (!ids.length) return [];
  const medien = await db.selectFrom('medium as m')
    .innerJoin('ordner as o', 'o.id', 'm.ordner_id')
    .innerJoin('bibliothek as bib', 'bib.id', 'm.bibliothek_id')
    .select(['m.id', 'm.dateiname', 'm.ordner_id', 'm.bibliothek_id', 'o.rel_pfad', 'bib.pfad as bib_pfad'])
    .where('m.id', 'in', ids).where('m.vermisst_seit', 'is', null).execute();
  if (medien.length !== new Set(ids).size) throw nichtGefunden('Einige Fotos gibt es nicht mehr.');
  const bibs = new Map((await db.selectFrom('bibliothek').selectAll().execute()).map((x) => [x.id, x]));
  const geprueft = new Map<string, number>();
  for (const m of medien) {
    const schluessel = m.ordner_id;
    if (!geprueft.has(schluessel)) geprueft.set(schluessel, await stufeFuer(b, m, bibs.get(m.bibliothek_id)!));
    if (geprueft.get(schluessel)! < noetig) throw verboten();
  }
  return medien;
}

export async function medienVerschieben(b: Benutzer, ids: string[], zielId: string): Promise<number> {
  const ziel = await ordnerMitRecht(b, zielId, HOCHLADEN);
  const medien = await medienMitRecht(b, ids, BEARBEITEN);
  const zielAbs = absolut(ziel.bib.pfad, ziel.rel_pfad);
  let anzahl = 0;
  for (const m of medien) {
    if (m.ordner_id === ziel.id) continue;
    const quellOrdner = absolut(m.bib_pfad, m.rel_pfad);
    // Zeile sperren und nachsehen, ob das Foto noch da liegt: verschieben zwei Anfragen dasselbe Foto gleichzeitig
    // (zwei Geräte, zwei Ziele), blieb sonst im einen Ziel eine Kopie liegen, auf die nichts mehr zeigt (Audit 2026-12, T7)
    const neuerName = await db.transaction().execute(async (tx) => {
      const jetzt = await tx.selectFrom('medium').select(['ordner_id', 'dateiname']).where('id', '=', m.id).forUpdate().executeTakeFirst();
      if (!jetzt || jetzt.ordner_id !== m.ordner_id || jetzt.dateiname !== m.dateiname) return null;
      const name = await exklusivAblegen(path.join(quellOrdner, m.dateiname), zielAbs, m.dateiname);
      try {
        await tx.updateTable('medium').set({ ordner_id: ziel.id, bibliothek_id: ziel.bibliothek_id, dateiname: name, aktualisiert_am: new Date() })
          .where('id', '=', m.id).execute();
      } catch (fehler) {
        await bewegen(path.join(zielAbs, name), path.join(quellOrdner, m.dateiname)).catch(() => {});
        throw fehler;
      }
      return name;
    });
    if (neuerName === null) continue;
    for (const begleit of begleitdateien(m.dateiname)) {
      const von = path.join(quellOrdner, begleit);
      if (await existiert(von)) await bewegen(von, path.join(zielAbs, begleit.replace(m.dateiname, neuerName))).catch(() => {});
    }
    anzahl++;
  }
  return anzahl;
}

// ───────────────────────────── Papierkorb ─────────────────────────────

function papierkorbOrdner(bib: Bibliothek, eintragId: string): string {
  return path.join(bib.pfad, INTERN, 'papierkorb', eintragId);
}

// ex: die laufende Transaktion, falls es eine gibt. Sonst bräuchte der Eintrag eine zweite Verbindung, und viele
// gleichzeitige Löschvorgänge warteten gegenseitig auf den vollen Pool (Audit 2026-12, T6)
async function inPapierkorb(b: Benutzer, bib: Bibliothek, rel: string, istOrdner: boolean, anzahl: number, ex: typeof db = db): Promise<void> {
  const eintrag = await ex.insertInto('papierkorb').values({
    bibliothek_id: bib.id, urspruenglicher_pfad: rel, ist_ordner: istOrdner, anzahl_medien: anzahl,
    geloescht_von: b.id, endgueltig_am: new Date(Date.now() + config.papierkorbTage * 86_400_000),
  }).returning('id').executeTakeFirstOrThrow();
  const korb = papierkorbOrdner(bib, eintrag.id);
  await fs.mkdir(korb, { recursive: true });
  try {
    await bewegen(absolut(bib.pfad, rel), path.join(korb, relName(rel)));
  } catch (fehler) {
    await ex.deleteFrom('papierkorb').where('id', '=', eintrag.id).execute();
    await fs.rm(korb, { recursive: true, force: true });
    throw fehler;
  }
}

async function medienAusIndex(ids: string[]): Promise<void> {
  if (!ids.length) return;
  await db.deleteFrom('medium').where('id', 'in', ids).execute();
  for (const id of ids) await Promise.all([vorschauLoeschen(id), videoLoeschen(id)]);
}

export async function ordnerLoeschen(b: Benutzer, id: string): Promise<void> {
  const o = await ordnerMitRecht(b, id, BEARBEITEN);
  if (o.rel_pfad === '') throw ungueltig('Den obersten Ordner eines Bereichs kann man nicht löschen.');
  const ordnerIds = db.selectFrom('ordner').select('id').where('bibliothek_id', '=', o.bibliothek_id).where(imTeilbaum(o.rel_pfad));
  const medien = await db.selectFrom('medium').select('id').where('ordner_id', 'in', ordnerIds).execute();
  await inPapierkorb(b, o.bib, o.rel_pfad, true, medien.length);
  await medienAusIndex(medien.map((m) => m.id));
  await db.deleteFrom('ordner').where('bibliothek_id', '=', o.bibliothek_id).where(imTeilbaum(o.rel_pfad)).execute();
}

export async function medienLoeschen(b: Benutzer, ids: string[]): Promise<number> {
  const medien = await medienMitRecht(b, ids, BEARBEITEN);
  const bibs = new Map((await db.selectFrom('bibliothek').selectAll().execute()).map((x) => [x.id, x]));
  let geloescht = 0;
  for (const m of medien) {
    const bib = bibs.get(m.bibliothek_id)!;
    // Zeile sperren: löschen zwei Anfragen gleichzeitig dasselbe Foto (Doppelklick, zwei Geräte), wartet die zweite
    // und findet es danach nicht mehr. Sonst entstanden zwei Papierkorb-Einträge oder ein Fehler 500 (Audit 2026-12, T5)
    const erledigt = await db.transaction().execute(async (tx) => {
      const da = await tx.selectFrom('medium').select('id').where('id', '=', m.id).forUpdate().executeTakeFirst();
      if (!da) return false;
      await inPapierkorb(b, bib, relVerbinden(m.rel_pfad, m.dateiname), false, 1, tx);
      await tx.deleteFrom('medium').where('id', '=', m.id).execute();
      return true;
    });
    if (!erledigt) continue;
    // Begleitdateien gehen mit in denselben Papierkorb-Eintrag? Einfacher: sie bleiben liegen, schaden nicht.
    await medienAusIndex([m.id]);
    geloescht++;
  }
  return geloescht;
}

export async function papierkorbListe(b: Benutzer) {
  const q = db.selectFrom('papierkorb as p').innerJoin('bibliothek as bib', 'bib.id', 'p.bibliothek_id')
    .leftJoin('benutzer as u', 'u.id', 'p.geloescht_von')
    .select(['p.id', 'p.urspruenglicher_pfad', 'p.ist_ordner', 'p.anzahl_medien', 'p.geloescht_am', 'p.endgueltig_am', 'bib.name as bereich', 'u.anzeigename as von'])
    .orderBy('p.geloescht_am', 'desc');
  // Eigene Einträge; Admins zusätzlich alles aus gemeinsamen Bereichen, aber nie aus privaten Bereichen oder Backups anderer
  return q.where((w) => w.or([
    w('p.geloescht_von', '=', b.id),
    ...(b.ist_admin ? [w('bib.art', 'not in', [...PRIVATE_ARTEN] as BibliothekArt[])] : []),
  ])).execute();
}

/** Ein Papierkorb-Eintrag, den diese Person sieht und an dessen Ursprungsort sie (noch) bearbeiten darf. */
async function papierkorbEintrag(b: Benutzer, id: string) {
  const e = await db.selectFrom('papierkorb').selectAll().where('id', '=', id).executeTakeFirst();
  if (!e) throw nichtGefunden('Nicht im Papierkorb.');
  const bib = await db.selectFrom('bibliothek').selectAll().where('id', '=', e.bibliothek_id).executeTakeFirstOrThrow();
  const sichtbar = e.geloescht_von === b.id || (b.ist_admin && !PRIVATE_ARTEN.includes(bib.art));
  if (!sichtbar) throw nichtGefunden('Nicht im Papierkorb.');
  // Wurde die Freigabe inzwischen entzogen, darf man nichts mehr zurückholen oder endgültig löschen
  if ((await stufeFuer(b, { bibliothek_id: bib.id, rel_pfad: relEltern(e.urspruenglicher_pfad) }, bib)) < BEARBEITEN) throw verboten();
  return { e, bib };
}

export async function wiederherstellen(b: Benutzer, id: string): Promise<void> {
  const { e, bib } = await papierkorbEintrag(b, id);
  const elternRel = relEltern(e.urspruenglicher_pfad);
  const elternAbs = absolut(bib.pfad, elternRel);
  await fs.mkdir(elternAbs, { recursive: true });
  const name = await freierName(elternAbs, relName(e.urspruenglicher_pfad));
  const korb = papierkorbOrdner(bib, e.id);
  await bewegen(path.join(korb, relName(e.urspruenglicher_pfad)), path.join(elternAbs, name));
  await fs.rm(korb, { recursive: true, force: true });
  await db.deleteFrom('papierkorb').where('id', '=', e.id).execute();
  await einreihen('abgleich', { bibliothek: bib.id, rel: elternRel, rekursiv: false });
}

export async function endgueltigLoeschen(b: Benutzer | null, id: string): Promise<void> {
  if (b) await papierkorbEintrag(b, id);
  const e = await db.selectFrom('papierkorb').selectAll().where('id', '=', id).executeTakeFirst();
  if (!e) return;
  const bib = await db.selectFrom('bibliothek').selectAll().where('id', '=', e.bibliothek_id).executeTakeFirstOrThrow();
  await fs.rm(papierkorbOrdner(bib, e.id), { recursive: true, force: true });
  await db.deleteFrom('papierkorb').where('id', '=', e.id).execute();
}

export async function papierkorbAufraeumen(): Promise<number> {
  const alt = await db.selectFrom('papierkorb').select('id').where('endgueltig_am', '<', new Date()).execute();
  for (const { id } of alt) await endgueltigLoeschen(null, id);
  return alt.length;
}

// ───────────────────────────── Hochladen ─────────────────────────────

export type HochladeErgebnis = { status: 'neu'; id: string; name: string } | { status: 'duplikat'; id: string | null } | { status: 'uebersprungen'; grund: string };

/**
 * Liegt derselbe Inhalt schon im selben Bereich? Bewusst nicht in der ganzen Bibliothek:
 * Sonst fehlten im Handy-Backup alle Fotos, die zufällig auch in einem anderen Bereich liegen
 * (z. B. einem alten Fotoarchiv oder dem privaten Bereich einer anderen Person).
 * Im Backup zählt nur der eigene Unterordner `Backup/<Name>`.
 */
/** Merkt sich, dass diese Person diesen Inhalt gesichert hat. */
async function backupMerken(benutzerId: string, abdruck: Buffer) {
  await db.insertInto('backup_abdruck').values({ benutzer_id: benutzerId, fingerabdruck: abdruck })
    .onConflict((oc) => oc.doNothing()).execute();
}

async function schonGesichert(benutzerId: string, abdruck: Buffer) {
  return !!(await db.selectFrom('backup_abdruck').select('benutzer_id')
    .where('benutzer_id', '=', benutzerId).where('fingerabdruck', '=', abdruck).executeTakeFirst());
}

/** Gleicher Inhalt im selben Bereich? Zählt nur, was die hochladende Person auch sehen darf (sonst verriete die Antwort fremde Fotos). */
async function duplikatSuchen(b: Benutzer, bib: Bibliothek, zielRel: string, abdruck: Buffer) {
  let q = db.selectFrom('medium as m').innerJoin('ordner as o', 'o.id', 'm.ordner_id').innerJoin('bibliothek as b', 'b.id', 'm.bibliothek_id').select('m.id')
    .where('m.fingerabdruck', '=', abdruck).where('m.vermisst_seit', 'is', null).where('m.bibliothek_id', '=', bib.id)
    .where(sichtbarSql(b));
  const oben = zielRel.split('/')[0];
  if (bib.art === 'backup' && oben) {
    q = q.where((w) => w.or([w('o.rel_pfad', '=', oben), w(sql<boolean>`starts_with(o.rel_pfad, ${oben + '/'})`, '=', true)]));
  }
  return q.executeTakeFirst();
}

/**
 * Nimmt eine hochgeladene Datei an. relUnterpfad erlaubt ganze Ordner-Strukturen ("Ferien/Tag 1").
 * Gleicher Inhalt schon im selben Bereich? Dann wird nichts gespeichert (Duplikat).
 */
export async function dateiAufnehmen(b: Benutzer, zielId: string, relUnterpfad: string, rohName: string, daten: Readable): Promise<HochladeErgebnis> {
  const ziel = await ordnerMitRecht(b, zielId, HOCHLADEN);
  const name = nameGueltig(path.basename(rohName.replace(/\\/g, '/')));
  if (!artVon(name)) {
    daten.resume();
    return { status: 'uebersprungen', grund: 'Kein Foto oder Video.' };
  }
  const unterteile = relUnterpfad.split(/[\\/]/).filter(Boolean).map(nameGueltig);
  const zielRel = relVerbinden(ziel.rel_pfad, ...unterteile);

  const tempOrdner = path.join(ziel.bib.pfad, INTERN, 'temp');
  await fs.mkdir(tempOrdner, { recursive: true });
  const temp = path.join(tempOrdner, `${crypto.randomUUID()}.teil`);
  const hash = crypto.createHash('sha1');
  try {
    await pipeline(daten, new Transform({ transform(teil, _enc, weiter) { hash.update(teil); weiter(null, teil); } }), createWriteStream(temp));
    // Über der erlaubten Grösse schneidet der Upload ab: so eine halbe Datei nie ablegen
    if ((daten as Readable & { truncated?: boolean }).truncated) {
      await fs.rm(temp, { force: true });
      return { status: 'uebersprungen', grund: `Die Datei ist grösser als ${config.maxDateiGb} GB.` };
    }
    const abdruck = hash.digest();
    const imBackup = ziel.bib.art === 'backup';
    const doppelt = await duplikatSuchen(b, ziel.bib, zielRel, abdruck);
    if (doppelt) {
      await fs.rm(temp, { force: true });
      if (imBackup) await backupMerken(b.id, abdruck);
      return { status: 'duplikat', id: doppelt.id };
    }
    // Schon einmal gesichert, inzwischen aber auf dem NAS verschoben oder gelöscht: nicht nochmals ablegen
    if (imBackup && (await schonGesichert(b.id, abdruck))) {
      await fs.rm(temp, { force: true });
      return { status: 'duplikat', id: null };
    }
    const zielAbs = absolut(ziel.bib.pfad, zielRel);
    await fs.mkdir(zielAbs, { recursive: true });
    const freier = await exklusivAblegen(temp, zielAbs, name);
    const ordnerId = await ordnerSicherstellen(ziel.bib, zielRel);
    const stat = await fs.stat(path.join(zielAbs, freier));
    const id = await dateiAbgleichen(ziel.bib, ordnerId, zielRel, freier, stat);
    if (imBackup) await backupMerken(b.id, abdruck);
    return { status: 'neu', id: id!, name: freier };
  } catch (fehler) {
    await fs.rm(temp, { force: true });
    throw fehler;
  }
}
