import type { FastifyInstance } from 'fastify';
import { sql } from 'kysely';
import { db, type Benutzer } from '../db/db.js';
import { sichtbarSql } from '../library/rechte.js';
import { angemeldet } from './hilfen.js';

/**
 * Zahlen zur eigenen Sammlung: wie viel, wie gross, aus welchen Bereichen, aus welchen Jahren, mit welchen Kameras.
 *
 * Datenschutz (so entschieden): Gezählt wird nur, was die anfragende Person sehen darf. Auch ein Admin zählt
 * private Bereiche und Handy-Backups der anderen NICHT mit, nicht einmal als Summe. Darum läuft jede Abfrage
 * über sichtbarSql, wie die Zeitleiste und die Suche.
 */

export type BereichArt = 'eigen' | 'familie' | 'gemeinsam' | 'backup' | 'extern' | 'geteilt';

export interface StatistikBereich {
  art: BereichArt;
  name: string;
  anzahl: number;
  fotos: number;
  videos: number;
  bytes: number;
}

export interface Statistik {
  fotos: number;
  videos: number;
  bytes: number;
  favoriten: number;
  ohneDatum: number;
  mitOrt: number;
  zeitraum: { von: string | null; bis: string | null };
  bereiche: StatistikBereich[];
  backup: { anzahl: number; bytes: number };
  jahre: { jahr: number; anzahl: number }[];
  kameras: { name: string; anzahl: number }[];
  orte: number;
  laender: number;
  leute: number;
  tage: { tag: string; anzahl: number }[];
  /** Neu in Pictscher dazugekommen, pro Monat, die letzten 12 Monate (älteste zuerst). */
  neu: { monat: string; anzahl: number }[];
}

/** «FROM … WHERE …» für alle Medien, die b sehen darf (Aliase m, o, b wie in sichtbarSql). */
function sichtbar(b: Benutzer) {
  return sql`from medium m join ordner o on o.id = m.ordner_id join bibliothek b on b.id = m.bibliothek_id
    where m.vermisst_seit is null and ${sichtbarSql(b)}`;
}

/** Kamera-Name ohne doppelte Marke: «Apple» + «iPhone 15» → «Apple iPhone 15», «Canon» + «Canon EOS R6» → «Canon EOS R6». */
export function kameraName(marke: string | null, modell: string): string {
  const m = modell.trim();
  const mk = (marke ?? '').trim();
  if (!mk) return m;
  const erstesWort = mk.split(/\s+/)[0]!.toLowerCase();
  return m.toLowerCase().startsWith(erstesWort) ? m : `${mk} ${m}`;
}

/** Die letzten 12 Monate als «JJJJ-MM», älteste zuerst. */
function letzteMonate(jetzt = new Date()): string[] {
  const liste: string[] = [];
  for (let i = 11; i >= 0; i--) {
    const d = new Date(Date.UTC(jetzt.getUTCFullYear(), jetzt.getUTCMonth() - i, 1));
    liste.push(`${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`);
  }
  return liste;
}

export async function statistikFuer(b: Benutzer): Promise<Statistik> {
  const von = sichtbar(b);
  const [summe, bereiche, jahre, kameras, tage, leute, neu] = await Promise.all([
    sql<{
      fotos: number; videos: number; bytes: number; favoriten: number; ohne_datum: number; mit_ort: number;
      erstes: Date | null; letztes: Date | null; orte: number; laender: number;
    }>`
      select count(*) filter (where m.art <> 'video')::int as fotos,
             count(*) filter (where m.art = 'video')::int as videos,
             coalesce(sum(m.groesse), 0)::bigint as bytes,
             count(*) filter (where m.favorit)::int as favoriten,
             count(*) filter (where m.aufgenommen_am is null)::int as ohne_datum,
             count(*) filter (where m.breitengrad is not null and m.laengengrad is not null)::int as mit_ort,
             min(m.aufgenommen_am) as erstes, max(m.aufgenommen_am) as letztes,
             count(distinct (m.land, coalesce(m.ort, ''))) filter (where m.land is not null)::int as orte,
             count(distinct m.land)::int as laender
      ${von}`.execute(db),
    sql<{ art: string; name: string; besitzer_id: string | null; anzahl: number; fotos: number; videos: number; bytes: number }>`
      select b.art, b.name, b.besitzer_id, count(*)::int as anzahl,
             count(*) filter (where m.art <> 'video')::int as fotos,
             count(*) filter (where m.art = 'video')::int as videos,
             coalesce(sum(m.groesse), 0)::bigint as bytes
      ${von}
      group by b.id, b.art, b.name, b.besitzer_id
      order by bytes desc`.execute(db),
    sql<{ jahr: number; anzahl: number }>`
      select extract(year from m.aufgenommen_am)::int as jahr, count(*)::int as anzahl
      ${von} and m.aufgenommen_am is not null
      group by 1 order by 1`.execute(db),
    sql<{ marke: string | null; modell: string; anzahl: number }>`
      select m.kamera_marke as marke, m.kamera_modell as modell, count(*)::int as anzahl
      ${von} and nullif(trim(m.kamera_modell), '') is not null
      group by 1, 2 order by 3 desc limit 40`.execute(db),
    sql<{ tag: string; anzahl: number }>`
      select to_char(m.aufgenommen_am, 'YYYY-MM-DD') as tag, count(*)::int as anzahl
      ${von} and m.aufgenommen_am is not null
      group by 1 order by 2 desc, 1 desc limit 5`.execute(db),
    // Nur Personen, von denen ich mindestens ein Foto sehe (wie /leute), versteckte nicht
    sql<{ n: number }>`
      select count(distinct p.id)::int as n
      from person p join gesicht g on g.person_id = p.id
      join medium m on m.id = g.medium_id join ordner o on o.id = m.ordner_id join bibliothek b on b.id = m.bibliothek_id
      where not p.versteckt and m.vermisst_seit is null and ${sichtbarSql(b)}`.execute(db),
    sql<{ monat: string; anzahl: number }>`
      select to_char(date_trunc('month', m.erstellt_am at time zone 'UTC'), 'YYYY-MM') as monat, count(*)::int as anzahl
      ${von} and m.erstellt_am >= date_trunc('month', now() at time zone 'UTC') - interval '11 months'
      group by 1`.execute(db),
  ]);

  const s = summe.rows[0]!;
  const bereichListe: StatistikBereich[] = bereiche.rows.map((z) => {
    const art: BereichArt = z.art === 'benutzer' ? (z.besitzer_id === b.id ? 'eigen' : 'geteilt') : (z.art as BereichArt);
    return { art, name: art === 'eigen' ? 'Meine Fotos' : z.name, anzahl: z.anzahl, fotos: z.fotos, videos: z.videos, bytes: Number(z.bytes) };
  });
  const backup = bereichListe.filter((x) => x.art === 'backup')
    .reduce((a, x) => ({ anzahl: a.anzahl + x.anzahl, bytes: a.bytes + x.bytes }), { anzahl: 0, bytes: 0 });

  const kameraSumme = new Map<string, number>();
  for (const k of kameras.rows) {
    const name = kameraName(k.marke, k.modell);
    kameraSumme.set(name, (kameraSumme.get(name) ?? 0) + k.anzahl);
  }

  const neuNach = new Map(neu.rows.map((z) => [z.monat, z.anzahl]));
  return {
    fotos: s.fotos,
    videos: s.videos,
    bytes: Number(s.bytes),
    favoriten: s.favoriten,
    ohneDatum: s.ohne_datum,
    mitOrt: s.mit_ort,
    zeitraum: { von: s.erstes ? new Date(s.erstes).toISOString() : null, bis: s.letztes ? new Date(s.letztes).toISOString() : null },
    bereiche: bereichListe,
    backup,
    jahre: jahre.rows,
    kameras: [...kameraSumme].map(([name, anzahl]) => ({ name, anzahl })).sort((x, y) => y.anzahl - x.anzahl).slice(0, 8),
    orte: s.orte,
    laender: s.laender,
    leute: leute.rows[0]?.n ?? 0,
    tage: tage.rows,
    neu: letzteMonate().map((monat) => ({ monat, anzahl: neuNach.get(monat) ?? 0 })),
  };
}

export async function statistikRouten(app: FastifyInstance): Promise<void> {
  app.get('/statistik', async (req) => statistikFuer(angemeldet(req)));
}
