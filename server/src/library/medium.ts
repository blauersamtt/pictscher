import path from 'node:path';
import { db, type Benutzer, type Bibliothek, type Medium } from '../db/db.js';
import { nichtGefunden, verboten } from '../lib/fehler.js';
import { absolut } from '../lib/pfad.js';
import { stufeFuer, type Stufe } from './rechte.js';

export type MediumMitDatei = Medium & { rel_pfad: string; bib: Bibliothek; datei: string };

/** Lädt ein Medium samt absolutem Dateipfad (ohne Rechteprüfung, für Hintergrund-Aufträge). */
export async function mediumMitDatei(id: string): Promise<MediumMitDatei | null> {
  if (!/^[0-9a-f-]{36}$/i.test(id)) return null;
  const m = await db.selectFrom('medium as m').innerJoin('ordner as o', 'o.id', 'm.ordner_id')
    .selectAll('m').select('o.rel_pfad').where('m.id', '=', id).executeTakeFirst();
  if (!m) return null;
  const bib = await db.selectFrom('bibliothek').selectAll().where('id', '=', m.bibliothek_id).executeTakeFirstOrThrow();
  return { ...m, bib, datei: path.join(absolut(bib.pfad, m.rel_pfad), m.dateiname) };
}

/** Lädt ein Medium und prüft, ob der Benutzer es (mindestens) sehen darf. */
export async function mediumMitRecht(b: Benutzer, id: string, noetig: Stufe = 1): Promise<MediumMitDatei & { stufe: Stufe }> {
  const m = await mediumMitDatei(id);
  if (!m || m.vermisst_seit) throw nichtGefunden('Foto nicht gefunden.');
  const stufe = await stufeFuer(b, m, m.bib);
  if (stufe === 0) throw nichtGefunden('Foto nicht gefunden.');
  if (stufe < noetig) throw verboten();
  return { ...m, stufe };
}

/** Was die Oberfläche pro Foto im Raster braucht. Klein halten: Ordner können Tausende haben. */
export const RASTER_SPALTEN = [
  'm.id', 'm.dateiname', 'm.art', 'm.breite', 'm.hoehe', 'm.aufgenommen_am', 'm.dauer_ms',
  'm.favorit', 'm.vorschau_status', 'm.aktualisiert_am',
] as const;
