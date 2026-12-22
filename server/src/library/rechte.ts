import { sql, type RawBuilder } from 'kysely';
import { db, type Benutzer, type Bibliothek, type Ordner } from '../db/db.js';
import { nichtGefunden, verboten } from '../lib/fehler.js';
import { relEltern } from '../lib/pfad.js';

/**
 * Rechte-Stufen: 0 = nichts, 1 = ansehen, 2 = hochladen, 3 = bearbeiten/löschen/freigeben.
 *
 * - Der private Bereich gehört seinem Besitzer (Stufe 3). Andere sehen nur, was er freigibt.
 * - Familie und eingebundene Ordner: Admins haben Stufe 3, alle anderen über Freigaben.
 * - Freigaben gelten für den Ordner und alles darunter; es zählt die höchste.
 * - Nur-lesen-Bibliotheken (z. B. read-only eingebunden) erlauben höchstens Stufe 1.
 * - Admins sehen private Bereiche und Handy-Backups anderer NICHT (auch nicht im Papierkorb).
 */
export type Stufe = 0 | 1 | 2 | 3;
export const ANSEHEN = 1, HOCHLADEN = 2, BEARBEITEN = 3;

export type OrdnerMitBib = Ordner & { bib: Bibliothek };

export async function ordnerLaden(id: string): Promise<OrdnerMitBib> {
  if (!/^[0-9a-f-]{36}$/i.test(id)) throw nichtGefunden('Ordner nicht gefunden.');
  const o = await db.selectFrom('ordner').selectAll().where('id', '=', id).where('vermisst_seit', 'is', null).executeTakeFirst();
  if (!o) throw nichtGefunden('Ordner nicht gefunden.');
  const bib = await db.selectFrom('bibliothek').selectAll().where('id', '=', o.bibliothek_id).executeTakeFirstOrThrow();
  return { ...o, bib };
}

/** Bereiche, die Admins nicht automatisch sehen: private Bereiche und die Handy-Backups der anderen. */
export const PRIVATE_ARTEN: readonly string[] = ['benutzer', 'backup'];

function grundstufe(b: Benutzer, bib: Bibliothek): Stufe {
  if (bib.art === 'benutzer' && bib.besitzer_id === b.id) return 3;
  if (b.ist_admin && !PRIVATE_ARTEN.includes(bib.art)) return 3;
  return 0;
}

export async function stufeFuer(b: Benutzer, o: Pick<Ordner, 'bibliothek_id' | 'rel_pfad'>, bib: Bibliothek): Promise<Stufe> {
  let stufe: number = grundstufe(b, bib);
  if (stufe < 3) {
    const r = await sql<{ stufe: number | null }>`
      select max(f.stufe) as stufe from freigabe f join ordner fo on fo.id = f.ordner_id
      where f.benutzer_id = ${b.id} and fo.bibliothek_id = ${o.bibliothek_id}
        and (fo.rel_pfad = '' or fo.rel_pfad = ${o.rel_pfad} or starts_with(${o.rel_pfad}, fo.rel_pfad || '/'))`.execute(db);
    stufe = Math.max(stufe, r.rows[0]?.stufe ?? 0);
  }
  if (bib.nur_lesen) stufe = Math.min(stufe, 1);
  return stufe as Stufe;
}

/** Lädt einen Ordner und prüft die nötige Stufe. Wer gar nichts sehen darf, bekommt "nicht gefunden". */
export async function ordnerMitRecht(b: Benutzer, id: string, noetig: Stufe): Promise<OrdnerMitBib & { stufe: Stufe }> {
  const o = await ordnerLaden(id);
  const stufe = await stufeFuer(b, o, o.bib);
  if (stufe === 0) throw nichtGefunden('Ordner nicht gefunden.');
  if (stufe < noetig) {
    if (o.bib.nur_lesen) throw verboten('Dieser Ordner ist nur zum Ansehen eingebunden.');
    throw verboten();
  }
  return { ...o, stufe };
}

/**
 * SQL-Bedingung "darf Benutzer dieses Medium sehen?" für Abfragen über viele Ordner (Zeitleiste, Suche).
 * Erwartet die Aliase o (ordner) und b (bibliothek).
 */
export function sichtbarSql(b: Benutzer): RawBuilder<boolean> {
  return stufeSql(b, ANSEHEN);
}

/** Wie sichtbarSql, aber mit Mindeststufe (z. B. BEARBEITEN). Nur-lesen-Bibliotheken erlauben nie mehr als ansehen. */
export function stufeSql(b: Benutzer, mindestens: Stufe): RawBuilder<boolean> {
  const bedingung = sql<boolean>`(
    (b.art = 'benutzer' and b.besitzer_id = ${b.id})
    or (${b.ist_admin} and b.art not in ('benutzer', 'backup'))
    or (
      -- Zuerst einmal die (wenigen) Bereiche mit Freigabe holen, erst dann pro Foto den Pfad prüfen.
      -- Ohne diese Vorstufe prüfte Postgres jedes fremde Foto einzeln gegen alle Ordner (Audit 2026-12: 6,3 s statt 0,15 s bei 100'000 Fotos)
      o.bibliothek_id = any(array(select fo.bibliothek_id from freigabe f join ordner fo on fo.id = f.ordner_id
        where f.benutzer_id = ${b.id} and f.stufe >= ${mindestens}))
      and exists (select 1 from freigabe f join ordner fo on fo.id = f.ordner_id
        where f.benutzer_id = ${b.id} and fo.bibliothek_id = o.bibliothek_id and f.stufe >= ${mindestens}
          and (fo.rel_pfad = '' or o.rel_pfad = fo.rel_pfad or starts_with(o.rel_pfad, fo.rel_pfad || '/'))))
  )`;
  return mindestens > ANSEHEN ? sql<boolean>`(not b.nur_lesen and ${bedingung})` : bedingung;
}

export interface Bereich {
  ordnerId: string;
  name: string;
  art: 'eigen' | 'familie' | 'gemeinsam' | 'backup' | 'extern' | 'geteilt';
  von: string | null;
  stufe: Stufe;
  /** Von der Person in der Seitenleiste ausgeblendet (bleibt erreichbar, z. B. für die App). */
  ausgeblendet: boolean;
}

/** Die Einstiegspunkte für die Seitenleiste: eigener Bereich, Familie, weitere Hauptordner, Backup, eingebundene und geteilte Ordner. */
export async function bereicheFuer(b: Benutzer): Promise<Bereich[]> {
  const bereiche: Bereich[] = [];
  const bibs = await db.selectFrom('bibliothek').selectAll().orderBy('name').execute();
  const wurzeln = await db.selectFrom('ordner').select(['id', 'bibliothek_id']).where('rel_pfad', '=', '').execute();
  const wurzelVon = new Map(wurzeln.map((w) => [w.bibliothek_id, w.id]));
  const ganzeBibs = new Set<string>();
  // Freigaben auf ganze Bereiche einmal holen statt pro Bereich eine Abfrage (Audit 2026-12: 8,5 s bei 10'000 Bereichen)
  const ganzFreigegeben = new Map((await sql<{ bibliothek_id: string; stufe: number }>`
    select fo.bibliothek_id, max(f.stufe)::int as stufe from freigabe f join ordner fo on fo.id = f.ordner_id
    where f.benutzer_id = ${b.id} and fo.rel_pfad = '' group by 1`.execute(db)).rows.map((z) => [z.bibliothek_id, z.stufe]));

  for (const bib of bibs) {
    const wurzelId = wurzelVon.get(bib.id);
    if (!wurzelId) continue;
    // Gleich wie stufeFuer(b, Wurzel, bib), nur ohne eigene Abfrage
    let stufe = Math.max(grundstufe(b, bib), ganzFreigegeben.get(bib.id) ?? 0);
    if (bib.nur_lesen) stufe = Math.min(stufe, 1);
    if (stufe === 0) continue;
    ganzeBibs.add(bib.id);
    const art = bib.art === 'benutzer' ? (bib.besitzer_id === b.id ? 'eigen' : 'geteilt') : bib.art;
    bereiche.push({ ordnerId: wurzelId, name: bib.art === 'benutzer' && bib.besitzer_id === b.id ? 'Meine Fotos' : bib.name, art, von: null, stufe: stufe as Stufe, ausgeblendet: false });
  }

  // Freigaben auf Unterordner, deren Eltern ich nicht sehe: eigene Einstiegspunkte
  const freigaben = await db.selectFrom('freigabe as f')
    .innerJoin('ordner as o', 'o.id', 'f.ordner_id')
    .innerJoin('bibliothek as bib', 'bib.id', 'o.bibliothek_id')
    .leftJoin('benutzer as besitzer', 'besitzer.id', 'bib.besitzer_id')
    .select(['o.id', 'o.name', 'o.rel_pfad', 'o.bibliothek_id', 'besitzer.anzeigename as von'])
    .where('f.benutzer_id', '=', b.id).where('o.vermisst_seit', 'is', null).where('o.rel_pfad', '<>', '')
    .orderBy('o.name').execute();
  for (const f of freigaben) {
    if (ganzeBibs.has(f.bibliothek_id)) continue;
    const bib = bibs.find((x) => x.id === f.bibliothek_id)!;
    if ((await stufeFuer(b, { bibliothek_id: f.bibliothek_id, rel_pfad: relEltern(f.rel_pfad) }, bib)) > 0) continue;
    const stufe = await stufeFuer(b, f, bib);
    // Der eigene Backup-Ordner heisst in der Seitenleiste einfach «Backup»
    if (bib.art === 'backup') bereiche.push({ ordnerId: f.id, name: bib.name, art: 'backup', von: null, stufe, ausgeblendet: false });
    else bereiche.push({ ordnerId: f.id, name: f.name, art: 'geteilt', von: f.von ?? bib.name, stufe, ausgeblendet: false });
  }
  const aus = new Set(b.ausgeblendet ?? []);
  for (const x of bereiche) x.ausgeblendet = aus.has(x.ordnerId);
  const reihenfolge = { eigen: 0, familie: 1, gemeinsam: 2, backup: 3, extern: 4, geteilt: 5 };
  return bereiche.sort((x, y) => reihenfolge[x.art] - reihenfolge[y.art]);
}

/** Pfad von der obersten sichtbaren Stufe bis zum Ordner, für die Brotkrumen-Navigation. */
export async function brotkrumen(b: Benutzer, o: OrdnerMitBib): Promise<{ id: string; name: string }[]> {
  const pfade = [''];
  if (o.rel_pfad) {
    const teile = o.rel_pfad.split('/');
    for (let i = 1; i <= teile.length; i++) pfade.push(teile.slice(0, i).join('/'));
  }
  const ahnen = await db.selectFrom('ordner').select(['id', 'name', 'rel_pfad'])
    .where('bibliothek_id', '=', o.bibliothek_id).where('rel_pfad', 'in', pfade).execute();
  const nachPfad = new Map(ahnen.map((a) => [a.rel_pfad, a]));
  const kette: { id: string; name: string }[] = [];
  for (const p of pfade) {
    const a = nachPfad.get(p);
    if (!a) continue;
    if (!kette.length && (await stufeFuer(b, { bibliothek_id: o.bibliothek_id, rel_pfad: p }, o.bib)) === 0) continue;
    const istEigeneWurzel = p === '' && o.bib.art === 'benutzer' && o.bib.besitzer_id === b.id;
    kette.push({ id: a.id, name: istEigeneWurzel ? 'Meine Fotos' : a.name });
  }
  return kette;
}
