import fs from 'node:fs';
import type { FastifyInstance } from 'fastify';
import { sql } from 'kysely';
import { z } from 'zod';
import { db } from '../db/db.js';
import { vorschauMachen } from '../jobs/bearbeiter.js';
import { HttpFehler } from '../lib/fehler.js';
import { medienLoeschen, medienVerschieben } from '../library/dateioperationen.js';
import { mediumMitRecht, RASTER_SPALTEN } from '../library/medium.js';
import { BEARBEITEN, brotkrumen, ordnerLaden, sichtbarSql } from '../library/rechte.js';
import { videoPfad } from '../media/video.js';
import { uhdErzeugen, vorschauPfad } from '../media/vorschau.js';
import { angemeldet, dateiSenden, pruefen } from './hilfen.js';

const id = z.object({ id: z.string() });
const ids = z.object({ ids: z.array(z.string().uuid()).min(1).max(5000) });
/** Vorschaubilder ändern sich nur, wenn sich das Foto ändert; die Oberfläche hängt ?v=<aktualisiert_am> an. */
const FUER_IMMER = 'private, max-age=31536000, immutable';
/** Zeitleiste: Platzhalter-Zeit für Fotos ohne Aufnahmedatum (die Oberflächen schicken ihn als «vor» zurück). */
const OHNE_DATUM = '0001-01-01T00:00:00.000Z';

export async function medienRouten(app: FastifyInstance): Promise<void> {
  /** Alle Angaben zu einem Foto (für die Infoleiste im Betrachter). */
  app.get('/medien/:id', async (req) => {
    const b = angemeldet(req);
    const m = await mediumMitRecht(b, pruefen(id, req.params).id);
    const ordner = await ordnerLaden(m.ordner_id);
    const { fingerabdruck: _f, bib, datei: _d, clip: _c, ...rest } = m;
    return { medium: { ...rest, bereich: bib.name }, ordner: { id: ordner.id, brotkrumen: await brotkrumen(b, ordner) } };
  });

  app.get('/medien/:id/vorschau/:groesse', async (req, antwort) => {
    const b = angemeldet(req);
    const p = pruefen(z.object({ id: z.string(), groesse: z.enum(['klein', 'gross', 'uhd']) }), req.params);
    const m = await mediumMitRecht(b, p.id);
    if (p.groesse === 'uhd' && m.art !== 'video') {
      const uhd = vorschauPfad(m.id, 'uhd');
      if (!fs.existsSync(uhd)) {
        try {
          await uhdErzeugen(m.datei, m.id, m.art, m.mime);
        } catch {
          /* dann eben die normale grosse Vorschau */
        }
      }
      if (fs.existsSync(uhd)) return dateiSenden(req, antwort, uhd, 'image/webp', { cache: FUER_IMMER });
    }
    const datei = vorschauPfad(m.id, p.groesse === 'uhd' ? 'gross' : p.groesse);
    if (!fs.existsSync(datei)) {
      // Noch nicht erzeugt (Auftrag noch nicht dran): jetzt sofort machen
      try {
        await vorschauMachen(m.id);
      } catch {
        throw new HttpFehler(422, 'Für diese Datei lässt sich kein Vorschaubild erzeugen.', 'keine_vorschau');
      }
    }
    return dateiSenden(req, antwort, datei, 'image/webp', { cache: FUER_IMMER });
  });

  /** Die Originaldatei, unverändert. ?herunterladen=1 für den Download-Dialog. */
  app.get('/medien/:id/original', async (req, antwort) => {
    const b = angemeldet(req);
    const m = await mediumMitRecht(b, pruefen(id, req.params).id);
    const herunterladen = (req.query as Record<string, string>).herunterladen === '1';
    return dateiSenden(req, antwort, m.datei, m.mime ?? 'application/octet-stream', { herunterladen: herunterladen ? m.dateiname : undefined });
  });

  /** Video zum Abspielen im Browser: die umgewandelte Fassung, sonst das Original. */
  app.get('/medien/:id/video', async (req, antwort) => {
    const b = angemeldet(req);
    const m = await mediumMitRecht(b, pruefen(id, req.params).id);
    if (m.art !== 'video') throw new HttpFehler(400, 'Das ist kein Video.', 'kein_video');
    if (m.video_status === 'fertig' && fs.existsSync(videoPfad(m.id))) {
      return dateiSenden(req, antwort, videoPfad(m.id), 'video/mp4', { cache: FUER_IMMER });
    }
    return dateiSenden(req, antwort, m.datei, m.mime ?? 'video/mp4');
  });

  app.patch('/medien/:id', async (req) => {
    const b = angemeldet(req);
    // Favoriten gelten für alle, die das Foto sehen: darum nur mit Bearbeitungsrecht (Audit 2026-12, H2)
    const m = await mediumMitRecht(b, pruefen(id, req.params).id, BEARBEITEN);
    const e = pruefen(z.object({ favorit: z.boolean() }), req.body);
    await db.updateTable('medium').set({ favorit: e.favorit }).where('id', '=', m.id).execute();
    return { ok: true };
  });

  app.post('/medien/verschieben', async (req) => {
    const b = angemeldet(req);
    const e = pruefen(ids.extend({ zielId: z.string() }), req.body);
    return { anzahl: await medienVerschieben(b, e.ids, e.zielId) };
  });

  app.post('/medien/loeschen', async (req) => {
    const b = angemeldet(req);
    const e = pruefen(ids, req.body);
    return { anzahl: await medienLoeschen(b, e.ids) };
  });

  /**
   * Welche dieser Fingerabdrücke (SHA-1, hex) liegen sicher auf dem NAS, und zwar so, dass ich sie sehe?
   * Die App fragt das, bevor sie Fotos vom Handy löscht («Platz freigeben»).
   */
  app.post('/medien/abdruecke', async (req) => {
    const b = angemeldet(req);
    const e = pruefen(z.object({ abdruecke: z.array(z.string().regex(/^[0-9a-f]{40}$/i)).min(1).max(1000) }), req.body);
    const gesucht = [...new Set(e.abdruecke.map((a) => a.toLowerCase()))].map((a) => Buffer.from(a, 'hex'));
    const treffer = await db.selectFrom('medium as m')
      .innerJoin('ordner as o', 'o.id', 'm.ordner_id')
      .innerJoin('bibliothek as b', 'b.id', 'm.bibliothek_id')
      .select(['m.fingerabdruck', 'm.id'])
      .where('m.fingerabdruck', 'in', gesucht)
      .where('m.vermisst_seit', 'is', null)
      .where(sichtbarSql(b))
      .execute();
    const vorhanden: Record<string, string> = {};
    for (const t of treffer) if (t.fingerabdruck) vorhanden[Buffer.from(t.fingerabdruck).toString('hex')] = t.id;
    return { vorhanden };
  });

  /** Zeitleiste: alle Fotos, die ich sehen darf, neueste zuerst, seitenweise. */
  app.get('/zeitleiste', async (req) => {
    const b = angemeldet(req);
    const q = pruefen(z.object({
      vor: z.string().datetime().optional(),
      vorId: z.string().uuid().optional(),
      anzahl: z.coerce.number().int().min(1).max(1000).default(300),
      favoriten: z.enum(['1']).optional(),
    }), req.query);
    let abfrage = db.selectFrom('medium as m')
      .innerJoin('ordner as o', 'o.id', 'm.ordner_id')
      .innerJoin('bibliothek as b', 'b.id', 'm.bibliothek_id')
      .select(RASTER_SPALTEN).select('m.ordner_id')
      .where('m.vermisst_seit', 'is', null)
      .where(sichtbarSql(b));
    if (q.favoriten) abfrage = abfrage.where('m.favorit', '=', true);
    // Fotos ohne Datum zählen als «ganz alt»: so kommen sie am Schluss und lassen sich trotzdem seitenweise holen
    const zeit = sql<Date>`coalesce(m.aufgenommen_am, ${OHNE_DATUM}::timestamptz)`;
    if (q.vor && q.vorId) {
      const vor = new Date(q.vor);
      abfrage = abfrage.where(sql<boolean>`(${zeit}, m.id) < (${vor}, ${q.vorId}::uuid)`);
    }
    const medien = await abfrage.orderBy(zeit, 'desc').orderBy('m.id', 'desc').limit(q.anzahl).execute();
    return { medien, mehr: medien.length === q.anzahl };
  });

  /** Wie viele Fotos pro Monat (für die Sprungleiste rechts in der Zeitleiste). */
  app.get('/zeitleiste/monate', async (req) => {
    const b = angemeldet(req);
    const r = await sql<{ monat: string; anzahl: number }>`
      select to_char(date_trunc('month', m.aufgenommen_am), 'YYYY-MM') as monat, count(*)::int as anzahl
      from medium m join ordner o on o.id = m.ordner_id join bibliothek b on b.id = m.bibliothek_id
      where m.vermisst_seit is null and m.aufgenommen_am is not null and ${sichtbarSql(b)}
      group by 1 order by 1 desc`.execute(db);
    return { monate: r.rows };
  });
}
