import { execFile } from 'node:child_process';
import fs from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';
import type { FastifyInstance } from 'fastify';
import { sql } from 'kysely';
import { config } from '../config.js';
import { db } from '../db/db.js';
import { stand } from '../jobs/warteschlange.js';
import { kiZustand } from '../ki/analyse.js';
import { kiDienst } from '../ki/client.js';
import { videoHardwareStand } from '../media/video.js';
import { nurAdmin } from './hilfen.js';

/**
 * Systemzustand für Admins: läuft alles? Version, Laufzeit, Datenbank, Speicherplatz, KI, ffmpeg,
 * offene Hintergrundarbeit und die letzten Fehler. Die Oberfläche macht daraus Ampeln mit kurzen Sätzen.
 *
 * Datenschutz: Es kommen nur Zahlen und technische Angaben zurück, keine Dateinamen aus fremden privaten
 * Bereichen. Fehlermeldungen werden darum um Pfade gekürzt.
 */

const ausfuehren = promisify(execFile);
const gestartetAm = new Date(Date.now() - process.uptime() * 1000);

export interface Speicherstand {
  was: 'bibliothek' | 'daten';
  pfad: string;
  frei: number | null;
  gesamt: number | null;
}

export interface Systemzustand {
  version: string;
  node: string;
  gestartetAm: string;
  laufzeitSekunden: number;
  datenbank: { erreichbar: boolean; bytes: number | null; version: string | null };
  speicher: Speicherstand[];
  ki: { eingerichtet: boolean; erreichbar: boolean; geraet: string | null; version: string | null; letzterFehler: string | null };
  ffmpeg: { vorhanden: boolean; version: string | null; hardware: ReturnType<typeof videoHardwareStand> };
  arbeit: {
    vorschau: { offen: number; fehler: number };
    video: { offen: number; fehler: number };
    ki: { offen: number; fehler: number };
    abgleich: { offen: number; fehler: number };
  };
  fehler: { art: string; zeit: string | null; text: string }[];
}

/** Platz auf dem Laufwerk eines Pfades; gibt es den Ordner (noch) nicht, zählt der nächste vorhandene darüber. */
async function platz(pfad: string): Promise<{ frei: number; gesamt: number } | null> {
  let p = pfad;
  for (let i = 0; i < 20; i++) {
    try {
      const s = await fs.statfs(p);
      return { frei: s.bavail * s.bsize, gesamt: s.blocks * s.bsize };
    } catch {
      const oben = path.dirname(p);
      if (oben === p) return null;
      p = oben;
    }
  }
  return null;
}

// ffmpeg nicht bei jedem Aufruf starten: Ergebnis 10 Minuten merken
let ffmpegStand: { vorhanden: boolean; version: string | null; am: number } | null = null;
async function ffmpegPruefen(): Promise<{ vorhanden: boolean; version: string | null }> {
  if (ffmpegStand && Date.now() - ffmpegStand.am < 600_000) return ffmpegStand;
  try {
    const { stdout } = await ausfuehren(config.ffmpeg, ['-hide_banner', '-version'], { timeout: 5000 });
    const version = /ffmpeg version (\S+)/.exec(stdout)?.[1] ?? null;
    ffmpegStand = { vorhanden: true, version, am: Date.now() };
  } catch {
    ffmpegStand = { vorhanden: false, version: null, am: Date.now() };
  }
  return ffmpegStand;
}

/** Pfade und lange Zeilen aus Fehlermeldungen entfernen (sie könnten Dateinamen aus privaten Bereichen verraten). */
export function fehlerKuerzen(text: string): string {
  return text
    .split('\n')[0]!
    // zuerst ganze Pfade in Anführungszeichen (sie dürfen Leerzeichen enthalten), dann freie Pfade
    .replace(/'[^']*[\\/][^']*'|"[^"]*[\\/][^"]*"/g, '…')
    .replace(/(?:[A-Za-z]:)?[\\/][^\s'"`:,)]*/g, '…')
    .replace(/'[^']*\.[A-Za-z0-9]{2,5}'/g, '…')
    .slice(0, 240);
}

async function datenbank(): Promise<Systemzustand['datenbank']> {
  try {
    const r = await sql<{ bytes: number; version: string }>`
      select pg_database_size(current_database())::bigint as bytes, current_setting('server_version') as version`.execute(db);
    return { erreichbar: true, bytes: Number(r.rows[0]?.bytes ?? 0), version: r.rows[0]?.version ?? null };
  } catch {
    return { erreichbar: false, bytes: null, version: null };
  }
}

async function arbeitUndFehler(): Promise<Pick<Systemzustand, 'arbeit' | 'fehler'>> {
  const leer = { offen: 0, fehler: 0 };
  try {
    const [auftraege, medien, letzte] = await Promise.all([
      stand(),
      sql<{ vorschau_fehler: number; video_fehler: number; ki_offen: number; ki_fehler: number }>`
        select count(*) filter (where vorschau_status = 'fehler')::int as vorschau_fehler,
               count(*) filter (where video_status = 'fehler')::int as video_fehler,
               count(*) filter (where ki_status = 'offen')::int as ki_offen,
               count(*) filter (where ki_status = 'fehler')::int as ki_fehler
        from medium where vermisst_seit is null`.execute(db),
      db.selectFrom('auftrag').select(['art', 'fehler', 'beendet_am'])
        .where('status', '=', 'fehler').orderBy('beendet_am', 'desc').limit(8).execute(),
    ]);
    const a = (art: string) => auftraege[art] ?? { offen: 0, laeuft: 0, fehler: 0 };
    const m = medien.rows[0]!;
    return {
      arbeit: {
        vorschau: { offen: a('vorschau').offen + a('vorschau').laeuft, fehler: m.vorschau_fehler },
        video: { offen: a('video').offen + a('video').laeuft, fehler: m.video_fehler },
        // KI-Zahlen nur, wenn überhaupt ein KI-Dienst eingerichtet ist (sonst wartet nichts darauf)
        ki: config.kiUrls.length ? { offen: m.ki_offen, fehler: m.ki_fehler } : leer,
        abgleich: {
          offen: a('abgleich').offen + a('abgleich').laeuft + a('vollscan').offen + a('vollscan').laeuft,
          fehler: a('abgleich').fehler + a('vollscan').fehler,
        },
      },
      fehler: letzte.map((f) => ({
        art: f.art,
        zeit: f.beendet_am ? new Date(f.beendet_am).toISOString() : null,
        text: fehlerKuerzen(f.fehler ?? ''),
      })),
    };
  } catch {
    return { arbeit: { vorschau: leer, video: leer, ki: leer, abgleich: leer }, fehler: [] };
  }
}

export async function systemzustand(): Promise<Systemzustand> {
  const [dbStand, bib, daten, ki, ffmpeg, arbeit] = await Promise.all([
    datenbank(),
    platz(config.bibliothekPfad),
    platz(config.datenPfad),
    config.kiUrls.length ? kiDienst() : Promise.resolve(null),
    ffmpegPruefen(),
    arbeitUndFehler(),
  ]);
  return {
    version: config.version,
    node: process.version,
    gestartetAm: gestartetAm.toISOString(),
    laufzeitSekunden: Math.round(process.uptime()),
    datenbank: dbStand,
    speicher: [
      { was: 'bibliothek', pfad: config.bibliothekPfad, frei: bib?.frei ?? null, gesamt: bib?.gesamt ?? null },
      { was: 'daten', pfad: config.datenPfad, frei: daten?.frei ?? null, gesamt: daten?.gesamt ?? null },
    ],
    ki: {
      eingerichtet: config.kiUrls.length > 0,
      erreichbar: Boolean(ki),
      geraet: ki?.geraet ?? null,
      version: ki?.version ?? null,
      letzterFehler: kiZustand.letzterFehler ? fehlerKuerzen(kiZustand.letzterFehler) : null,
    },
    ffmpeg: { vorhanden: ffmpeg.vorhanden, version: ffmpeg.version, hardware: videoHardwareStand() },
    ...arbeit,
  };
}

export async function zustandRouten(app: FastifyInstance): Promise<void> {
  app.get('/system/zustand', async (req) => {
    nurAdmin(req);
    return systemzustand();
  });
}
