import { EventEmitter } from 'node:events';
import { sql } from 'kysely';
import { db } from '../db/db.js';
import { atempause, parallelGrenze } from './tempo.js';

/**
 * Einfache Auftrags-Warteschlange in Postgres: überlebt Neustarts, braucht keinen extra Dienst.
 * Jede Art hat eigene Arbeiter mit fester Parallelität.
 */
type Bearbeiter = (nutzlast: Record<string, unknown>) => Promise<void>;

interface Art {
  bearbeiter: Bearbeiter;
  parallel: number;
  laufend: number;
  maxVersuche: number;
  /** Rechenintensiv: hält sich an das Arbeitstempo (Pausen, weniger gleichzeitig). */
  schonen: boolean;
}

const arten = new Map<string, Art>();
const signal = new EventEmitter();
signal.setMaxListeners(100);
let aktiv = false;
let log: (text: string, fehler?: unknown) => void = () => {};

export function registrieren(art: string, bearbeiter: Bearbeiter, parallel = 1, maxVersuche = 3, schonen = false): void {
  arten.set(art, { bearbeiter, parallel, laufend: 0, maxVersuche, schonen });
}

/** Neuen Auftrag einreihen. Gleiche offene Aufträge (gleiche Art und Nutzlast) werden nicht doppelt angelegt. */
export async function einreihen(art: string, nutzlast: Record<string, unknown> = {}): Promise<void> {
  const json = JSON.stringify(nutzlast);
  await sql`insert into auftrag (art, nutzlast)
    select ${art}, ${json}::jsonb
    where not exists (select 1 from auftrag where art = ${art} and status = 'offen' and nutzlast = ${json}::jsonb)`.execute(db);
  signal.emit(art);
}

export async function vieleEinreihen(art: string, nutzlasten: Record<string, unknown>[]): Promise<void> {
  if (!nutzlasten.length) return;
  for (let i = 0; i < nutzlasten.length; i += 500) {
    await db.insertInto('auftrag').values(nutzlasten.slice(i, i + 500).map((n) => ({ art, nutzlast: JSON.stringify(n) }))).execute();
  }
  signal.emit(art);
}

async function naechster(art: string) {
  const r = await sql<{ id: number; nutzlast: Record<string, unknown>; versuche: number }>`
    update auftrag set status = 'laeuft', gestartet_am = now(), versuche = versuche + 1
    where id = (select id from auftrag where art = ${art} and status = 'offen' order by id for update skip locked limit 1)
    returning id, nutzlast, versuche`.execute(db);
  return r.rows[0];
}

async function arbeiter(name: string, art: Art): Promise<void> {
  art.laufend++;
  try {
    while (aktiv) {
      // Im sanften Tempo tagsüber nur ein Arbeiter: überzählige hören hier auf
      if (art.schonen && art.laufend > parallelGrenze(art.parallel)) break;
      const auftrag = await naechster(name);
      if (!auftrag) break;
      const beginn = Date.now();
      try {
        await art.bearbeiter(auftrag.nutzlast);
        await db.updateTable('auftrag').set({ status: 'fertig', beendet_am: new Date() }).where('id', '=', auftrag.id).execute();
      } catch (fehler) {
        const nochmal = auftrag.versuche < art.maxVersuche;
        log(`Auftrag ${name} #${auftrag.id} fehlgeschlagen${nochmal ? ', wird wiederholt' : ''}`, fehler);
        await db.updateTable('auftrag')
          .set({ status: nochmal ? 'offen' : 'fehler', fehler: String((fehler as Error)?.message ?? fehler).slice(0, 2000), beendet_am: new Date() })
          .where('id', '=', auftrag.id).execute();
      }
      if (art.schonen) await atempause(Date.now() - beginn);
    }
  } catch (fehler) {
    log(`Warteschlange ${name} gestört`, fehler);
  } finally {
    art.laufend--;
  }
}

function wecken(name: string): void {
  const art = arten.get(name);
  if (!art || !aktiv) return;
  const grenze = art.schonen ? parallelGrenze(art.parallel) : art.parallel;
  while (art.laufend < grenze) void arbeiter(name, art);
}

export async function starten(logger: typeof log): Promise<void> {
  log = logger;
  aktiv = true;
  // Nach einem Absturz: halb erledigte Aufträge neu einreihen
  await db.updateTable('auftrag').set({ status: 'offen' }).where('status', '=', 'laeuft').execute();
  for (const name of arten.keys()) {
    signal.on(name, () => wecken(name));
    wecken(name);
  }
  // Sicherheitsnetz: alle 15 s nachschauen (z. B. Aufträge einer zweiten Instanz)
  setInterval(() => arten.forEach((_, name) => wecken(name)), 15_000).unref();
  // Erledigtes nach einem Tag wegräumen
  setInterval(() => {
    void db.deleteFrom('auftrag').where('status', '=', 'fertig').where('beendet_am', '<', new Date(Date.now() - 86_400_000)).execute();
  }, 3_600_000).unref();
}

export function stoppen(): void {
  aktiv = false;
}

export async function stand(): Promise<Record<string, { offen: number; laeuft: number; fehler: number }>> {
  const zeilen = await db.selectFrom('auftrag').select(['art', 'status', db.fn.countAll<number>().as('anzahl')])
    .where('status', 'in', ['offen', 'laeuft', 'fehler']).groupBy(['art', 'status']).execute();
  const ergebnis: Record<string, { offen: number; laeuft: number; fehler: number }> = {};
  for (const z of zeilen) {
    ergebnis[z.art] ??= { offen: 0, laeuft: 0, fehler: 0 };
    ergebnis[z.art][z.status as 'offen' | 'laeuft' | 'fehler'] = Number(z.anzahl);
  }
  return ergebnis;
}
