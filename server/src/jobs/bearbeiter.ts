import { config } from '../config.js';
import { db } from '../db/db.js';
import { bibliothekScannen, verzeichnisAbgleichen } from '../library/scanner.js';
import { mediumMitDatei } from '../library/medium.js';
import { videoUmwandeln } from '../media/video.js';
import { vorschauErzeugen } from '../media/vorschau.js';
import { kiWecken } from '../ki/analyse.js';
import { orteWecken } from '../ki/orte.js';
import { registrieren } from './warteschlange.js';

/**
 * Die Arbeit im Hintergrund: Vorschaubilder, Videos fürs Web umwandeln, Ordner abgleichen.
 * Vorschaubilder können auch sofort angefordert werden (wenn jemand den Ordner öffnet, bevor der Auftrag dran war).
 */

const vorschauLaeuft = new Map<string, Promise<boolean>>();

/** Erzeugt die Vorschaubilder eines Mediums. Gleichzeitige Anfragen für dasselbe Medium teilen sich die Arbeit. */
export function vorschauMachen(id: string): Promise<boolean> {
  const laufend = vorschauLaeuft.get(id);
  if (laufend) return laufend;
  const arbeit = (async () => {
    const m = await mediumMitDatei(id);
    if (!m || m.vermisst_seit) return false;
    try {
      await vorschauErzeugen(m.datei, m.id, m.art, m.mime, m.dauer_ms);
      await db.updateTable('medium').set({ vorschau_status: 'fertig' }).where('id', '=', id).execute();
      kiWecken();
      orteWecken();
      return true;
    } catch (fehler) {
      await db.updateTable('medium').set({ vorschau_status: 'fehler' }).where('id', '=', id).execute();
      throw fehler;
    }
  })().finally(() => vorschauLaeuft.delete(id));
  vorschauLaeuft.set(id, arbeit);
  return arbeit;
}

async function videoMachen(id: string): Promise<void> {
  const m = await mediumMitDatei(id);
  if (!m || m.vermisst_seit || m.video_status === 'unnoetig') return;
  try {
    await videoUmwandeln(m.datei, m.id);
    await db.updateTable('medium').set({ video_status: 'fertig' }).where('id', '=', id).execute();
  } catch (fehler) {
    await db.updateTable('medium').set({ video_status: 'fehler' }).where('id', '=', id).execute();
    throw fehler;
  }
}

export function bearbeiterRegistrieren(): void {
  registrieren('abgleich', async (n) => {
    const bib = await db.selectFrom('bibliothek').selectAll().where('id', '=', String(n.bibliothek)).executeTakeFirst();
    if (bib) await verzeichnisAbgleichen(bib, String(n.rel ?? ''), Boolean(n.rekursiv));
  }, 1);
  registrieren('vollscan', async (n) => {
    const bib = await db.selectFrom('bibliothek').select('id').where('id', '=', String(n.bibliothek)).executeTakeFirst();
    if (bib) await bibliothekScannen(bib.id);
  }, 1, 1);
  registrieren('vorschau', async (n) => {
    await vorschauMachen(String(n.id));
  }, config.vorschauParallel, 2, true);
  registrieren('video', async (n) => {
    await videoMachen(String(n.id));
  }, 1, 2, true);
}
