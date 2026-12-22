import fs from 'node:fs/promises';
import path from 'node:path';
import type { Dirent, Stats } from 'node:fs';
import { sql } from 'kysely';
import { config } from '../config.js';
import { db, type Bibliothek } from '../db/db.js';
import { einreihen } from '../jobs/warteschlange.js';
import { absolut, relEltern, relName, relVerbinden, wirdIgnoriert } from '../lib/pfad.js';
import { artVon } from '../media/arten.js';
import { fingerabdruck } from '../media/fingerabdruck.js';
import { metadatenLesen } from '../media/metadaten.js';
import { brauchtUmwandlung, videoLoeschen } from '../media/video.js';
import { vorschauLoeschen } from '../media/vorschau.js';

/**
 * Der Scanner gleicht die echten Ordner und Dateien mit dem Index in der Datenbank ab.
 * Verschwundene Dateien werden zuerst nur als "vermisst" markiert. Taucht dieselbe Datei
 * (gleicher Fingerabdruck) woanders auf, wird sie umgehängt: Favoriten, Gesichter usw. bleiben.
 */

export interface ScanStatistik {
  ordner: number;
  neu: number;
  geaendert: number;
  umgehaengt: number;
  vermisst: number;
}

export function leereStatistik(): ScanStatistik {
  return { ordner: 0, neu: 0, geaendert: 0, umgehaengt: 0, vermisst: 0 };
}

/** Begrenzte Parallelität (Festplatten mögen nicht 50 Dateien gleichzeitig). */
async function parallel<T>(eintraege: T[], anzahl: number, fn: (e: T) => Promise<void>): Promise<void> {
  let i = 0;
  await Promise.all(Array.from({ length: Math.min(anzahl, eintraege.length) }, async () => {
    while (i < eintraege.length) await fn(eintraege[i++]);
  }));
}

const imTeilbaum = (rel: string) => sql<boolean>`(rel_pfad = ${rel} or starts_with(rel_pfad, ${rel + '/'}))`;

/** Stellt sicher, dass es für den Pfad (und alle Eltern) Ordner-Einträge gibt. Gibt die Ordner-ID zurück. */
export async function ordnerSicherstellen(bib: Bibliothek, rel: string): Promise<string> {
  const vorhanden = await db.selectFrom('ordner').select(['id', 'vermisst_seit'])
    .where('bibliothek_id', '=', bib.id).where('rel_pfad', '=', rel).executeTakeFirst();
  if (vorhanden) {
    if (vorhanden.vermisst_seit) await db.updateTable('ordner').set({ vermisst_seit: null }).where('id', '=', vorhanden.id).execute();
    return vorhanden.id;
  }
  const elternId = rel === '' ? null : await ordnerSicherstellen(bib, relEltern(rel));
  const zeile = await db.insertInto('ordner')
    .values({ bibliothek_id: bib.id, eltern_id: elternId, rel_pfad: rel, name: rel === '' ? bib.name : relName(rel) })
    .onConflict((oc) => oc.columns(['bibliothek_id', 'rel_pfad']).doUpdateSet({ vermisst_seit: null }))
    .returning('id').executeTakeFirstOrThrow();
  return zeile.id;
}

/** Gleicht eine einzelne Datei ab. Gibt die Medium-ID zurück (oder null, wenn es keine Mediendatei ist). */
export async function dateiAbgleichen(bib: Bibliothek, ordnerId: string, rel: string, name: string, stat: Stats, st: ScanStatistik = leereStatistik()): Promise<string | null> {
  const typ = artVon(name);
  if (!typ) return null;
  const datei = absolut(bib.pfad, relVerbinden(rel, name));
  const geaendert = new Date(Math.floor(stat.mtimeMs));

  const bestehend = await db.selectFrom('medium').select(['id', 'groesse', 'datei_geaendert_am', 'vermisst_seit'])
    .where('ordner_id', '=', ordnerId).where('dateiname', '=', name).executeTakeFirst();
  if (bestehend && bestehend.groesse === stat.size && bestehend.datei_geaendert_am.getTime() === geaendert.getTime()) {
    if (bestehend.vermisst_seit) await db.updateTable('medium').set({ vermisst_seit: null }).where('id', '=', bestehend.id).execute();
    return bestehend.id;
  }

  const abdruck = await fingerabdruck(datei);

  if (!bestehend) {
    // Verschoben? Gleicher Inhalt, der anderswo gerade vermisst wird.
    const vermisst = await db.selectFrom('medium').select('id')
      .where('fingerabdruck', '=', abdruck).where('vermisst_seit', 'is not', null)
      .orderBy('vermisst_seit', 'desc').limit(1).executeTakeFirst();
    if (vermisst) {
      await db.updateTable('medium')
        .set({ bibliothek_id: bib.id, ordner_id: ordnerId, dateiname: name, groesse: stat.size, datei_geaendert_am: geaendert, vermisst_seit: null, aktualisiert_am: new Date() })
        .where('id', '=', vermisst.id).execute();
      st.umgehaengt++;
      return vermisst.id;
    }
  }

  const meta = await metadatenLesen(datei, typ.art, geaendert);
  const videoNoetig = typ.art === 'video' && brauchtUmwandlung(typ.mime, meta.video_codec);
  const werte = {
    groesse: stat.size,
    datei_geaendert_am: geaendert,
    fingerabdruck: abdruck,
    art: typ.art,
    mime: typ.mime,
    ...meta,
    vorschau_status: 'offen' as const,
    video_status: videoNoetig ? ('offen' as const) : ('unnoetig' as const),
    // Neuer oder geänderter Inhalt: KI und Ortsname neu bestimmen
    ki_status: 'offen' as const,
    gesicht_status: 'offen' as const,
    ort: null,
    land: null,
    ort_geprueft: false,
    vermisst_seit: null,
    aktualisiert_am: new Date(),
  };

  let id: string;
  if (bestehend) {
    // Inhalt hat sich geändert (z. B. in einem anderen Programm bearbeitet)
    await db.updateTable('medium').set(werte).where('id', '=', bestehend.id).execute();
    await Promise.all([vorschauLoeschen(bestehend.id), videoLoeschen(bestehend.id)]);
    id = bestehend.id;
    st.geaendert++;
  } else {
    const zeile = await db.insertInto('medium')
      .values({ bibliothek_id: bib.id, ordner_id: ordnerId, dateiname: name, ...werte })
      .onConflict((oc) => oc.columns(['ordner_id', 'dateiname']).doUpdateSet(werte))
      .returning('id').executeTakeFirstOrThrow();
    id = zeile.id;
    st.neu++;
  }
  await einreihen('vorschau', { id });
  if (videoNoetig) await einreihen('video', { id });
  return id;
}

/** Ist irgendein Teil von rel (unterhalb der Bibliothek) eine Verknüpfung statt eines echten Ordners? */
async function enthaeltVerknuepfung(wurzel: string, rel: string): Promise<boolean> {
  let aktuell = wurzel;
  for (const teil of rel.split('/')) {
    aktuell = path.join(aktuell, teil);
    const s = await fs.lstat(aktuell).catch(() => null);
    if (!s) return false; // fehlt: das meldet readdir gleich selbst
    if (s.isSymbolicLink() || !s.isDirectory()) return true;
  }
  return false;
}

/** Markiert einen Ordner samt allem darunter als vermisst. */
async function teilbaumVermissen(bibId: string, rel: string, st: ScanStatistik): Promise<void> {
  const jetzt = new Date();
  const ordnerIds = db.selectFrom('ordner').select('id').where('bibliothek_id', '=', bibId).where(imTeilbaum(rel));
  const r = await db.updateTable('medium').set({ vermisst_seit: jetzt })
    .where('ordner_id', 'in', ordnerIds).where('vermisst_seit', 'is', null).executeTakeFirst();
  st.vermisst += Number(r.numUpdatedRows);
  await db.updateTable('ordner').set({ vermisst_seit: jetzt })
    .where('bibliothek_id', '=', bibId).where('vermisst_seit', 'is', null).where(imTeilbaum(rel)).execute();
}

/**
 * Gleicht ein Verzeichnis ab. rekursiv=false: nur dieses Verzeichnis (neue Unterordner aber vollständig).
 */
export async function verzeichnisAbgleichen(bib: Bibliothek, rel: string, rekursiv: boolean, st: ScanStatistik = leereStatistik()): Promise<ScanStatistik> {
  const pfad = absolut(bib.pfad, rel);
  let eintraege: Dirent[];
  try {
    // Verknüpfungen (Symlinks, Junctions) im Pfad nie folgen: sie könnten in fremde Bereiche oder aus der Bibliothek zeigen
    if (rel !== '' && (await enthaeltVerknuepfung(bib.pfad, rel))) throw Object.assign(new Error('Verknüpfung'), { code: 'ENOENT' });
    eintraege = await fs.readdir(pfad, { withFileTypes: true });
  } catch (fehler) {
    if ((fehler as NodeJS.ErrnoException).code === 'ENOENT' && rel !== '') {
      await teilbaumVermissen(bib.id, rel, st);
      return st;
    }
    throw fehler;
  }
  const ordnerId = await ordnerSicherstellen(bib, rel);
  st.ordner++;

  const dateien: string[] = [];
  const unterordner: string[] = [];
  for (const e of eintraege) {
    if (wirdIgnoriert(e.name)) continue;
    const name = e.name.normalize('NFC');
    if (e.isDirectory()) unterordner.push(name);
    else if (e.isFile() && artVon(name)) dateien.push(name);
  }

  // Dateien
  await parallel(dateien, 4, async (name) => {
    try {
      const stat = await fs.stat(absolut(bib.pfad, relVerbinden(rel, name)));
      await dateiAbgleichen(bib, ordnerId, rel, name, stat, st);
    } catch (fehler) {
      if ((fehler as NodeJS.ErrnoException).code !== 'ENOENT') throw fehler;
    }
  });
  const vorhanden = new Set(dateien);
  const inDb = await db.selectFrom('medium').select(['id', 'dateiname']).where('ordner_id', '=', ordnerId).where('vermisst_seit', 'is', null).execute();
  const weg = inDb.filter((m) => !vorhanden.has(m.dateiname)).map((m) => m.id);
  if (weg.length) {
    await db.updateTable('medium').set({ vermisst_seit: new Date() }).where('id', 'in', weg).execute();
    st.vermisst += weg.length;
  }

  // Unterordner
  const bekannte = await db.selectFrom('ordner').select(['name', 'rel_pfad', 'vermisst_seit']).where('eltern_id', '=', ordnerId).execute();
  const bekanntNach = new Map(bekannte.map((o) => [o.name, o]));
  for (const name of unterordner) {
    const kind = bekanntNach.get(name);
    if (rekursiv || !kind || kind.vermisst_seit) await verzeichnisAbgleichen(bib, relVerbinden(rel, name), true, st);
  }
  const unterSet = new Set(unterordner);
  for (const o of bekannte) {
    if (!unterSet.has(o.name) && !o.vermisst_seit) await teilbaumVermissen(bib.id, o.rel_pfad, st);
  }

  if (rel === '' && rekursiv) await db.updateTable('bibliothek').set({ zuletzt_gescannt_am: new Date() }).where('id', '=', bib.id).execute();
  return st;
}

export async function bibliothekScannen(bibId: string): Promise<ScanStatistik> {
  const bib = await db.selectFrom('bibliothek').selectAll().where('id', '=', bibId).executeTakeFirstOrThrow();
  await fs.mkdir(bib.pfad, { recursive: true }).catch(() => {});
  return verzeichnisAbgleichen(bib, '', true);
}

/** Räumt endgültig auf, was länger als ein paar Minuten vermisst ist (also nicht nur verschoben wurde). */
export async function vermissteAufraeumen(): Promise<number> {
  const grenze = new Date(Date.now() - config.vermisstMinuten * 60_000);
  const weg = await db.deleteFrom('medium').where('vermisst_seit', '<', grenze).returning('id').execute();
  for (const { id } of weg) await Promise.all([vorschauLoeschen(id), videoLoeschen(id)]);
  // Ordner nur löschen, wenn auch wirklich nichts mehr drin ist
  await db.deleteFrom('ordner').where('vermisst_seit', '<', grenze)
    .where((eb) => eb.not(eb.exists(eb.selectFrom('medium').select('medium.id').whereRef('medium.ordner_id', '=', 'ordner.id'))))
    .execute();
  return weg.length;
}
