import path from 'node:path';
import { watch, type FSWatcher } from 'chokidar';
import { config } from '../config.js';
import { db, type Bibliothek } from '../db/db.js';
import { einreihen } from '../jobs/warteschlange.js';
import { wirdIgnoriert } from '../lib/pfad.js';

/**
 * Beobachtet die Bibliotheken auf Änderungen von aussen (Explorer, SMB, andere Programme)
 * und reiht für das betroffene Verzeichnis einen Abgleich ein. Mehrere Ereignisse im selben
 * Verzeichnis werden kurz gesammelt. Die nächtliche Vollprüfung fängt ab, was hier verloren geht.
 */

const waechter = new Map<string, FSWatcher>();
const wartend = new Map<string, NodeJS.Timeout>();

function relativ(bib: Bibliothek, absolut: string): string | null {
  const rel = path.relative(bib.pfad, absolut);
  if (rel.startsWith('..') || path.isAbsolute(rel)) return null;
  const teile = rel.split(path.sep).filter(Boolean);
  if (teile.some(wirdIgnoriert)) return null;
  return teile.join('/');
}

function vormerken(bib: Bibliothek, relVerzeichnis: string): void {
  const schluessel = `${bib.id}:${relVerzeichnis}`;
  clearTimeout(wartend.get(schluessel));
  wartend.set(schluessel, setTimeout(() => {
    wartend.delete(schluessel);
    void einreihen('abgleich', { bibliothek: bib.id, rel: relVerzeichnis, rekursiv: false });
  }, 1500));
}

export function beobachten(bib: Bibliothek, log: (t: string, f?: unknown) => void): void {
  if (config.ueberwachung === 'aus' || waechter.has(bib.id)) return;
  const w = watch(bib.pfad, {
    ignoreInitial: true,
    followSymlinks: false, // Verknüpfungen könnten in fremde Bereiche zeigen (Audit 2026-12, H1)
    ignored: (p: string) => {
      const rel = path.relative(bib.pfad, p);
      return rel !== '' && rel.split(path.sep).some(wirdIgnoriert);
    },
    awaitWriteFinish: { stabilityThreshold: 2000, pollInterval: 250 },
    usePolling: config.ueberwachung === 'abfragen',
    interval: 30_000,
    binaryInterval: 60_000,
  });
  const datei = (p: string) => {
    const rel = relativ(bib, p);
    if (rel !== null) vormerken(bib, rel.includes('/') ? rel.slice(0, rel.lastIndexOf('/')) : '');
  };
  w.on('add', datei).on('change', datei).on('unlink', datei).on('addDir', datei).on('unlinkDir', datei);
  w.on('error', (f) => log(`Dateiüberwachung ${bib.name} gestört`, f));
  waechter.set(bib.id, w);
}

export async function alleBeobachten(log: (t: string, f?: unknown) => void): Promise<void> {
  const bibs = await db.selectFrom('bibliothek').selectAll().execute();
  // In Portionen starten und dazwischen Anfragen durchlassen: jeder Wächter liest beim Start seinen ganzen Ordner ein,
  // bei tausenden Bereichen blockierte das den Server sonst minutenlang (Audit 2026-12)
  for (const [i, bib] of bibs.entries()) {
    beobachten(bib, log);
    if (i % 20 === 19) await new Promise((r) => setTimeout(r, 25));
  }
}

export async function nichtMehrBeobachten(bibId: string): Promise<void> {
  await waechter.get(bibId)?.close();
  waechter.delete(bibId);
}

export async function alleBeenden(): Promise<void> {
  await Promise.all([...waechter.values()].map((w) => w.close()));
  waechter.clear();
}
