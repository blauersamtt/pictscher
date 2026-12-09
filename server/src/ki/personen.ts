import { sql } from 'kysely';
import { db } from '../db/db.js';
import { ausBytes, gesichtIndex } from './vektoren.js';

/**
 * Gesichter zu Personen gruppieren, Schritt für Schritt bei jedem neuen Gesicht:
 * - Ähnelt es Gesichtern einer bekannten Person, kommt es zu ihr (Mehrheit der Nachbarn).
 * - Sonst: Gibt es mindestens zwei ähnliche Gesichter ohne Person, entsteht eine neue, unbenannte Person.
 * - Einzelne Gesichter bleiben vorerst ohne Person, bis ein zweites und drittes dazukommt.
 * Von Hand zugeordnete Gesichter werden nie angefasst.
 */

/** Kosinus-Ähnlichkeit, ab der zwei Gesichter als dieselbe Person gelten (SFace; OpenCV empfiehlt 0.363). */
export const GLEICHE_PERSON = 0.42;
const NACHBARN = 24;
const MIN_FUER_NEUE_PERSON = 2;

// Gruppieren läuft nacheinander, damit nicht zwei neue Gesichter gleichzeitig dieselbe Person anlegen
let kette: Promise<unknown> = Promise.resolve();

export function gesichterZuordnen(ids: number[]): Promise<void> {
  const arbeit = kette.then(async () => {
    for (const id of ids) await zuordnen(id);
  });
  kette = arbeit.catch(() => {});
  return arbeit;
}

async function zuordnen(id: number): Promise<void> {
  const eigenes = await db.selectFrom('gesicht').select(['person_id', 'manuell']).where('id', '=', id).executeTakeFirst();
  if (!eigenes || eigenes.person_id || eigenes.manuell) return;

  const v = gesichtVektor(id);
  if (!v) return;
  const nachbarn = gesichtIndex.suchen(v, NACHBARN, GLEICHE_PERSON, (x) => x !== id);
  if (!nachbarn.length) return;

  const zeilen = await db.selectFrom('gesicht').select(['id', 'person_id'])
    .where('id', 'in', nachbarn.map((n) => n.id)).execute();
  const personVon = new Map(zeilen.map((z) => [Number(z.id), z.person_id]));

  const stimmen = new Map<string, number>();
  const ohnePerson: number[] = [];
  for (const n of nachbarn) {
    if (!personVon.has(n.id)) continue;
    const p = personVon.get(n.id);
    if (p) stimmen.set(p, (stimmen.get(p) ?? 0) + n.score);
    else ohnePerson.push(n.id);
  }

  if (stimmen.size) {
    const [person] = [...stimmen.entries()].sort((a, b) => b[1] - a[1])[0];
    await db.updateTable('gesicht').set({ person_id: person })
      .where('id', 'in', [id, ...ohnePerson]).where('person_id', 'is', null).where('manuell', '=', false).execute();
    return;
  }
  if (ohnePerson.length >= MIN_FUER_NEUE_PERSON) {
    await db.transaction().execute(async (t) => {
      const p = await t.insertInto('person').values({ name: null }).returning('id').executeTakeFirstOrThrow();
      await t.updateTable('gesicht').set({ person_id: p.id })
        .where('id', 'in', [id, ...ohnePerson]).where('person_id', 'is', null).where('manuell', '=', false).execute();
    });
  }
}

// Der Index hält nur die kompakte Form; für Nachbarschaftssuchen reicht sie.
const vektorCache = new Map<number, Float32Array>();
export function gesichtVektorMerken(id: number, v: Float32Array): void {
  vektorCache.set(id, v);
  if (vektorCache.size > 5000) vektorCache.delete(vektorCache.keys().next().value!);
}
function gesichtVektor(id: number): Float32Array | null {
  return vektorCache.get(id) ?? null;
}

/** Unbenannte Personen ohne Gesichter wegräumen (nach Löschen oder Umsortieren). */
export async function leerePersonenLoeschen(): Promise<void> {
  await sql`delete from person p where p.name is null
    and not exists (select 1 from gesicht g where g.person_id = p.id)`.execute(db);
}

/**
 * Nachholen: Gesichter, die beim ersten Mal allein waren, haben inzwischen vielleicht Geschwister.
 * Läuft regelmässig über alle Gesichter ohne Person, deren Vektor im Cache noch fehlt, aus der Datenbank.
 */
let nachholenAb = 0;
export async function verwaisteGesichterNachholen(): Promise<void> {
  // In Portionen reihum, damit viele Einzelgesichter nicht immer dieselben 2000 blockieren
  const zeilen = await db.selectFrom('gesicht').select(['id', 'vektor'])
    .where('person_id', 'is', null).where('manuell', '=', false).where('id', '>', nachholenAb)
    .orderBy('id').limit(2000).execute();
  nachholenAb = zeilen.length === 2000 ? Number(zeilen[zeilen.length - 1].id) : 0;
  for (const z of zeilen) gesichtVektorMerken(Number(z.id), ausBytes(z.vektor));
  await gesichterZuordnen(zeilen.map((z) => Number(z.id)));
}
