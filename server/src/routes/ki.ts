import fs from 'node:fs/promises';
import type { FastifyInstance } from 'fastify';
import { sql } from 'kysely';
import sharp from 'sharp';
import { z } from 'zod';
import { config } from '../config.js';
import { db, einstellungSchreiben, type Benutzer } from '../db/db.js';
import { kiEinstellungen, kiFehlerWiederholen, kiWecken, kiZustand } from '../ki/analyse.js';
import { kiDienst, KiNichtErreichbar, textVektor } from '../ki/client.js';
import { landName, orteVerfuegbar } from '../ki/orte.js';
import { leerePersonenLoeschen } from '../ki/personen.js';
import { clipIndex } from '../ki/vektoren.js';
import { nichtGefunden, ungueltig, verboten } from '../lib/fehler.js';
import { mediumMitRecht, RASTER_SPALTEN } from '../library/medium.js';
import { BEARBEITEN, sichtbarSql, stufeSql, type Stufe } from '../library/rechte.js';
import { vorschauPfad } from '../media/vorschau.js';
import { angemeldet, nurAdmin, pruefen } from './hilfen.js';

/**
 * KI-Funktionen: Suche, erkannte Personen ("Leute", weil /personen die Benutzerliste ist),
 * Gesichter, Karte, Orte, Duplikate, Stand der KI.
 */

/** Ähnlichkeit Text ↔ Bild, ab der ein Foto als Treffer zählt (CLIP, mehrsprachig). */
const SUCHE_MIN = 0.12;
/** Treffer dürfen so viel schlechter sein als der beste. */
const SUCHE_SPANNE = 0.1;
/** Bildvektoren so ähnlich: fast dasselbe Foto (Serienbilder, leicht bearbeitete Kopien). */
const FAST_GLEICH = 0.95;

const uuid = z.string().uuid();

function likeMuster(text: string): string {
  return `%${text.replace(/[\\%_]/g, (z) => `\\${z}`)}%`;
}

/** Grundabfrage: Fotos, die dieser Benutzer sehen darf. */
function sichtbareMedien(b: Benutzer) {
  return db.selectFrom('medium as m')
    .innerJoin('ordner as o', 'o.id', 'm.ordner_id')
    .innerJoin('bibliothek as b', 'b.id', 'm.bibliothek_id')
    .where('m.vermisst_seit', 'is', null)
    .where(sichtbarSql(b));
}

/** Medien in genau der Reihenfolge der IDs (für Suchtreffer nach Ähnlichkeit). */
async function medienInReihenfolge(b: Benutzer, ids: string[]) {
  if (!ids.length) return [];
  const zeilen = await sichtbareMedien(b).select(RASTER_SPALTEN).where('m.id', 'in', ids).execute();
  const nachId = new Map(zeilen.map((z) => [z.id, z]));
  return ids.map((id) => nachId.get(id)).filter((z) => z !== undefined);
}

interface PersonZeile {
  id: string;
  name: string | null;
  versteckt: boolean;
  anzahl: number;
  gesicht_id: string;
}

/**
 * Erkannte Personen, die dieser Benutzer sehen darf: nur wenn mindestens ein Foto mit ihr sichtbar ist.
 * Anzahl und Titelbild zählen ebenfalls nur sichtbare Fotos. So bleiben private Fotos privat.
 */
async function leuteSichtbar(b: Benutzer, f: { alle?: boolean; name?: string; id?: string } = {}): Promise<PersonZeile[]> {
  const r = await sql<PersonZeile>`
    select p.id, p.name, p.versteckt, count(distinct g.medium_id)::int as anzahl,
      (array_agg(g.id order by (g.id = p.titel_gesicht_id) desc, g.score desc))[1]::text as gesicht_id
    from person p
    join gesicht g on g.person_id = p.id
    join medium m on m.id = g.medium_id
    join ordner o on o.id = m.ordner_id
    join bibliothek b on b.id = m.bibliothek_id
    where m.vermisst_seit is null and ${sichtbarSql(b)}
      ${f.alle || f.id ? sql`` : sql`and not p.versteckt`}
      ${f.name ? sql`and p.name ilike ${likeMuster(f.name)}` : sql``}
      ${f.id ? sql`and p.id = ${f.id}` : sql``}
    group by p.id
    order by (p.name is null), count(distinct g.medium_id) desc, p.name
    limit 2000`.execute(db);
  return r.rows;
}

async function personMitRecht(b: Benutzer, id: string): Promise<PersonZeile> {
  if (!uuid.safeParse(id).success) throw nichtGefunden('Person nicht gefunden.');
  const [p] = await leuteSichtbar(b, { id });
  if (!p) throw nichtGefunden('Person nicht gefunden.');
  return p;
}

/**
 * Personennamen gelten für alle. Ändern darf darum nur, wer mindestens ein Foto mit dieser Person bearbeiten darf
 * (Stufe 3), nicht wer sie nur ansehen kann (Audit 2026-12, H2).
 */
async function personBearbeitbar(b: Benutzer, id: string): Promise<PersonZeile> {
  const p = await personMitRecht(b, id);
  const r = await sql<{ ja: number }>`
    select 1 as ja from gesicht g join medium m on m.id = g.medium_id join ordner o on o.id = m.ordner_id
    join bibliothek b on b.id = m.bibliothek_id
    where g.person_id = ${p.id} and m.vermisst_seit is null and ${stufeSql(b, BEARBEITEN)} limit 1`.execute(db);
  if (!r.rows.length) throw verboten();
  return p;
}

function personAusgabe(p: PersonZeile) {
  return { id: p.id, name: p.name, versteckt: p.versteckt, anzahl: p.anzahl, gesichtId: Number(p.gesicht_id) };
}

export async function kiRouten(app: FastifyInstance): Promise<void> {
  // ── Suche ──────────────────────────────────────────────────────────────

  /**
   * Suche in Worten: Personen und Orte per Name, Text in Bildern, Dateinamen,
   * dazu die Inhaltssuche der KI ("Hund am Strand"). Genaue Treffer zuerst.
   */
  app.get('/suche', async (req) => {
    const b = angemeldet(req);
    const q = pruefen(z.object({ q: z.string().trim().min(1).max(200), anzahl: z.coerce.number().int().min(1).max(1000).default(400) }), req.query);
    const muster = likeMuster(q.q);
    const klein = q.q.toLowerCase();

    const leute = await leuteSichtbar(b, { name: q.q });
    const laender = (await db.selectFrom('medium').select('land').distinct().where('land', 'is not', null).execute())
      .map((z) => z.land!).filter((c) => c.toLowerCase() === klein || (klein.length >= 3 && landName(c)?.toLowerCase().includes(klein)));

    const genau = await sichtbareMedien(b).select(RASTER_SPALTEN)
      .where((eb) => eb.or([
        sql<boolean>`to_tsvector('simple', coalesce(m.bildtext, '')) @@ plainto_tsquery('simple', ${q.q})`,
        eb('m.dateiname', 'ilike', muster),
        eb('m.ort', 'ilike', muster),
        ...(laender.length ? [eb('m.land', 'in', laender)] : []),
        sql<boolean>`exists (select 1 from gesicht g join person p on p.id = g.person_id where g.medium_id = m.id and p.name ilike ${muster})`,
      ]))
      .orderBy('m.aufgenommen_am', 'desc').limit(q.anzahl).execute();

    let inhalt: typeof genau = [];
    let kiAus = !config.kiUrls.length;
    // Wer nach einem Namen sucht, will diese Person, nicht ähnlich aussehende Bilder
    const nameGefunden = leute.some((p) => p.name?.toLowerCase() === q.q.trim().toLowerCase());
    if (!kiAus && clipIndex.anzahl && !nameGefunden) {
      try {
        const v = await textVektor(q.q);
        const kandidaten = clipIndex.suchen(v, 3000, SUCHE_MIN);
        const grenze = (kandidaten[0]?.score ?? 0) - SUCHE_SPANNE;
        const schon = new Set(genau.map((m) => m.id));
        const ids = kandidaten.filter((k) => k.score >= grenze && !schon.has(k.id)).map((k) => k.id);
        inhalt = (await medienInReihenfolge(b, ids)).slice(0, Math.max(0, q.anzahl - genau.length));
      } catch (f) {
        if (!(f instanceof KiNichtErreichbar)) throw f;
        kiAus = true;
      }
    }
    return { leute: leute.map(personAusgabe), medien: [...genau, ...inhalt], genau: genau.length, kiAus };
  });

  // ── Erkannte Personen ("Leute") ────────────────────────────────────────

  app.get('/leute', async (req) => {
    const b = angemeldet(req);
    const q = pruefen(z.object({ alle: z.enum(['1']).optional() }), req.query);
    return { leute: (await leuteSichtbar(b, { alle: Boolean(q.alle) })).map(personAusgabe) };
  });

  app.get('/leute/:id', async (req) => {
    const b = angemeldet(req);
    const p = await personMitRecht(b, (req.params as { id: string }).id);
    const medien = await sichtbareMedien(b).select(RASTER_SPALTEN)
      .where(sql<boolean>`exists (select 1 from gesicht g where g.medium_id = m.id and g.person_id = ${p.id})`)
      .orderBy('m.aufgenommen_am', 'desc').limit(5000).execute();
    return { person: personAusgabe(p), medien };
  });

  /** Namen geben, verstecken, Titelbild wählen. Namen gelten für die ganze Familie. */
  app.patch('/leute/:id', async (req) => {
    const b = angemeldet(req);
    const p = await personBearbeitbar(b, (req.params as { id: string }).id);
    const e = pruefen(z.object({
      name: z.string().trim().max(80).nullable().optional(),
      versteckt: z.boolean().optional(),
      titelGesichtId: z.number().int().positive().optional(),
    }), req.body);
    const werte: { name?: string | null; versteckt?: boolean; titel_gesicht_id?: number } = {};
    if (e.name !== undefined) werte.name = e.name || null;
    if (e.versteckt !== undefined) werte.versteckt = e.versteckt;
    if (e.titelGesichtId !== undefined) {
      const eigenes = await db.selectFrom('gesicht').select('id').where('id', '=', e.titelGesichtId).where('person_id', '=', p.id).executeTakeFirst();
      if (!eigenes) throw ungueltig('Das Titelbild muss ein Gesicht dieser Person sein.');
      werte.titel_gesicht_id = e.titelGesichtId;
    }
    if (Object.keys(werte).length) await db.updateTable('person').set(werte).where('id', '=', p.id).execute();
    return { ok: true };
  });

  /** Zwei Personen sind dieselbe: alle Gesichter der zweiten zur ersten. */
  app.post('/leute/:id/zusammenfuehren', async (req) => {
    const b = angemeldet(req);
    const ziel = await personBearbeitbar(b, (req.params as { id: string }).id);
    const e = pruefen(z.object({ mitId: uuid }), req.body);
    if (e.mitId === ziel.id) return { ok: true };
    const quelle = await personBearbeitbar(b, e.mitId);
    await db.transaction().execute(async (t) => {
      await t.updateTable('gesicht').set({ person_id: ziel.id }).where('person_id', '=', quelle.id).execute();
      if (!ziel.name && quelle.name) await t.updateTable('person').set({ name: quelle.name }).where('id', '=', ziel.id).execute();
      await t.deleteFrom('person').where('id', '=', quelle.id).execute();
    });
    return { ok: true };
  });

  // ── Gesichter ──────────────────────────────────────────────────────────

  /** Gesichter, Ort und erkannter Text eines Fotos (für den Betrachter). */
  app.get('/medien/:id/ki', async (req) => {
    const b = angemeldet(req);
    const m = await mediumMitRecht(b, (req.params as { id: string }).id);
    const gesichter = await db.selectFrom('gesicht as g').leftJoin('person as p', 'p.id', 'g.person_id')
      .select(['g.id', 'g.x', 'g.y', 'g.b', 'g.h', 'g.person_id', 'p.name'])
      .where('g.medium_id', '=', m.id).orderBy('g.x').execute();
    return {
      gesichter: gesichter.map((g) => ({ id: Number(g.id), x: g.x, y: g.y, b: g.b, h: g.h, person: g.person_id ? { id: g.person_id, name: g.name } : null })),
      ort: m.ort, land: landName(m.land), bildtext: m.bildtext, kiStatus: m.ki_status,
    };
  });

  async function gesichtMitRecht(b: Benutzer, idText: string, noetig: Stufe = 1) {
    const id = Number(idText);
    if (!Number.isInteger(id) || id <= 0) throw nichtGefunden('Gesicht nicht gefunden.');
    const g = await db.selectFrom('gesicht').selectAll().where('id', '=', id).executeTakeFirst();
    if (!g) throw nichtGefunden('Gesicht nicht gefunden.');
    const m = await mediumMitRecht(b, g.medium_id, noetig);
    return { g, m };
  }

  /** Ausschnitt eines Gesichts, quadratisch, für Personenlisten. */
  app.get('/gesichter/:id/bild', async (req, antwort) => {
    const b = angemeldet(req);
    const { g, m } = await gesichtMitRecht(b, (req.params as { id: string }).id);
    const bild = await fs.readFile(vorschauPfad(m.id, 'gross')).catch(() => null);
    if (!bild) throw nichtGefunden('Vorschaubild fehlt noch.');
    const { width = 1, height = 1 } = await sharp(bild).metadata();
    // Etwas Rand um das Gesicht, quadratisch, im Bild bleiben
    const seite = Math.max(1, Math.floor(Math.min(Math.max(g.b * width, g.h * height) * 1.6, width, height)));
    const mx = (g.x + g.b / 2) * width;
    const my = (g.y + g.h / 2) * height;
    const left = Math.round(Math.min(Math.max(0, mx - seite / 2), width - seite));
    const top = Math.round(Math.min(Math.max(0, my - seite / 2), height - seite));
    const ausschnitt = await sharp(bild).extract({ left, top, width: seite, height: seite })
      .resize(192, 192).webp({ quality: 80 }).toBuffer();
    antwort.header('Content-Type', 'image/webp');
    antwort.header('Cache-Control', 'private, max-age=86400');
    return antwort.send(ausschnitt);
  });

  /**
   * Gesicht von Hand zuordnen: zu einer bestehenden Person, zu einer neuen (per Name) oder zu niemandem.
   * Von Hand Zugeordnetes ändert die Automatik nie mehr.
   */
  app.patch('/gesichter/:id', async (req) => {
    const b = angemeldet(req);
    const { g } = await gesichtMitRecht(b, (req.params as { id: string }).id, BEARBEITEN);
    const e = pruefen(z.object({ personId: uuid.nullable().optional(), name: z.string().trim().min(1).max(80).optional() }), req.body);
    let personId: string | null = null;
    if (e.name) {
      // Nur Personen, die diese Person schon sehen kann: sonst verriete der Name fremde Personen (Audit 2026-12)
      const da = (await sql<{ id: string }>`
        select p.id from person p where lower(p.name) = lower(${e.name}) and exists (
          select 1 from gesicht g join medium m on m.id = g.medium_id join ordner o on o.id = m.ordner_id
          join bibliothek b on b.id = m.bibliothek_id
          where g.person_id = p.id and m.vermisst_seit is null and ${sichtbarSql(b)})
        limit 1`.execute(db)).rows[0];
      personId = da?.id ?? (await db.insertInto('person').values({ name: e.name }).returning('id').executeTakeFirstOrThrow()).id;
    } else if (e.personId) {
      personId = (await personMitRecht(b, e.personId)).id;
    }
    await db.updateTable('gesicht').set({ person_id: personId, manuell: true }).where('id', '=', g.id).execute();
    await leerePersonenLoeschen();
    return { ok: true, personId };
  });

  // ── Karte und Orte ─────────────────────────────────────────────────────

  /** Alle Fotos mit GPS als kompakte Liste [id, breite, länge]. */
  app.get('/karte', async (req) => {
    const b = angemeldet(req);
    const zeilen = await sichtbareMedien(b).select(['m.id', 'm.breitengrad', 'm.laengengrad'])
      .where('m.breitengrad', 'is not', null).where('m.laengengrad', 'is not', null)
      .where(sql<boolean>`not (m.breitengrad = 0 and m.laengengrad = 0)`)
      .execute();
    return { punkte: zeilen.map((z) => [z.id, Math.round(z.breitengrad! * 1e5) / 1e5, Math.round(z.laengengrad! * 1e5) / 1e5]) };
  });

  /** Orte mit Anzahl Fotos und einem Titelbild. */
  app.get('/orte', async (req) => {
    const b = angemeldet(req);
    const zeilen = await sichtbareMedien(b)
      .select(['m.land', 'm.ort', sql<number>`count(*)::int`.as('anzahl'), sql<string>`(array_agg(m.id order by m.aufgenommen_am desc nulls last))[1]`.as('titel_id')])
      .where('m.land', 'is not', null).groupBy(['m.land', 'm.ort']).orderBy(sql`count(*)`, 'desc').limit(3000).execute();
    return { orte: zeilen.map((z) => ({ land: z.land, landName: landName(z.land), ort: z.ort, anzahl: z.anzahl, titelId: z.titel_id })) };
  });

  // ── Duplikate ──────────────────────────────────────────────────────────

  /**
   * Gleiche Dateien (gleicher Inhalt, z. B. doppelt kopiert) und fast gleiche Fotos
   * (Serienbilder, leicht bearbeitete Kopien: kurz nacheinander und sehr ähnlicher Bildvektor).
   */
  app.get('/duplikate', async (req) => {
    const b = angemeldet(req);
    const gleich = await sql<{ ids: string[] }>`
      select array_agg(m.id order by m.erstellt_am) as ids
      from medium m join ordner o on o.id = m.ordner_id join bibliothek b on b.id = m.bibliothek_id
      where m.vermisst_seit is null and m.fingerabdruck is not null and ${sichtbarSql(b)}
      group by m.fingerabdruck having count(*) > 1
      order by max(m.aufgenommen_am) desc nulls last limit 300`.execute(db);
    const inGleich = new Set(gleich.rows.flatMap((g) => g.ids));

    const reihe = await sichtbareMedien(b).select(['m.id', 'm.aufgenommen_am'])
      .where('m.clip', 'is not', null).where('m.aufgenommen_am', 'is not', null)
      .orderBy('m.aufgenommen_am').execute();
    const eltern = new Map<string, string>();
    const wurzel = (x: string): string => {
      let w = x;
      while (eltern.get(w) !== w) w = eltern.get(w)!;
      eltern.set(x, w);
      return w;
    };
    for (let i = 0; i < reihe.length; i++) {
      const a = reihe[i];
      if (inGleich.has(a.id)) continue;
      // Nur Fotos vergleichen, die höchstens 10 Minuten auseinander liegen
      for (let j = i + 1; j < Math.min(reihe.length, i + 12); j++) {
        const c = reihe[j];
        if (c.aufgenommen_am!.getTime() - a.aufgenommen_am!.getTime() > 10 * 60_000) break;
        if (inGleich.has(c.id)) continue;
        if (clipIndex.aehnlichkeit(a.id, c.id) >= FAST_GLEICH) {
          if (!eltern.has(a.id)) eltern.set(a.id, a.id);
          if (!eltern.has(c.id)) eltern.set(c.id, c.id);
          eltern.set(wurzel(c.id), wurzel(a.id));
        }
      }
    }
    const aehnlich = new Map<string, string[]>();
    for (const id of eltern.keys()) {
      const w = wurzel(id);
      aehnlich.set(w, [...(aehnlich.get(w) ?? []), id]);
    }

    const gruppen = [
      ...gleich.rows.map((g) => ({ art: 'gleich' as const, ids: g.ids })),
      ...[...aehnlich.values()].filter((g) => g.length > 1).reverse().slice(0, 300).map((ids) => ({ art: 'aehnlich' as const, ids })),
    ];
    const medien = await medienInReihenfolge(b, gruppen.flatMap((g) => g.ids));
    const nachId = new Map(medien.map((m) => [m.id, m]));
    return {
      gruppen: gruppen
        .map((g) => ({ art: g.art, medien: g.ids.map((id) => nachId.get(id)).filter((m) => m !== undefined) }))
        .filter((g) => g.medien.length > 1),
    };
  });

  // ── Stand und Einstellungen ────────────────────────────────────────────

  app.get('/ki/stand', async (req) => {
    const b = angemeldet(req);
    const e = await kiEinstellungen();
    const dienst = config.kiUrls.length ? await kiDienst() : null;
    const zaehlung = await sql<{ offen: number; fertig: number; fehler: number; gesichter_offen: number }>`
      select count(*) filter (where ki_status = 'offen')::int as offen,
             count(*) filter (where ki_status = 'fertig')::int as fertig,
             count(*) filter (where ki_status = 'fehler')::int as fehler,
             count(*) filter (where gesicht_status = 'offen')::int as gesichter_offen
      from medium where vermisst_seit is null`.execute(db);
    const leute = await db.selectFrom('person').select(db.fn.countAll<number>().as('n')).executeTakeFirst();
    return {
      eingerichtet: config.kiUrls.length > 0,
      ...e,
      erreichbar: Boolean(dienst),
      geraet: dienst?.geraet ?? null,
      laedtModell: dienst?.laedt ?? null,
      offen: zaehlung.rows[0].offen,
      fertig: zaehlung.rows[0].fertig,
      fehler: zaehlung.rows[0].fehler,
      // Gesichter erkennt der Server auch ohne KI-Dienst
      gesichterOhneKi: true,
      gesichterOffen: zaehlung.rows[0].gesichter_offen,
      rechnetSelbst: e.an && kiZustand.modus === 'server',
      leute: Number(leute?.n ?? 0),
      proMinute: kiZustand.proMinute,
      orte: orteVerfuegbar(),
      // Technische Angaben nur für Admins
      ...(b.ist_admin ? { dienste: config.kiUrls, aktiverDienst: dienst?.url ?? null, version: dienst?.version ?? null, letzterFehler: kiZustand.letzterFehler } : {}),
    };
  });

  app.put('/ki/einstellungen', async (req) => {
    nurAdmin(req);
    const e = pruefen(z.object({ an: z.boolean().optional(), nurNachts: z.boolean().optional() }), req.body);
    const neu = { ...(await kiEinstellungen()), ...e };
    await einstellungSchreiben('ki', neu);
    kiWecken();
    return neu;
  });

  app.post('/ki/wiederholen', async (req) => {
    nurAdmin(req);
    return { anzahl: await kiFehlerWiederholen() };
  });
}
