import fs from 'node:fs';
import path from 'node:path';
import { ZipArchive } from 'archiver';
import type { FastifyInstance } from 'fastify';
import { sql } from 'kysely';
import { z } from 'zod';
import { db } from '../db/db.js';
import { HttpFehler, ungueltig } from '../lib/fehler.js';
import { absolut, relVerbinden, wirdIgnoriert } from '../lib/pfad.js';
import { artVon } from '../media/arten.js';
import {
  dateiAufnehmen, ordnerAnlegen, ordnerLoeschen, ordnerUmbenennen, ordnerVerschieben, type HochladeErgebnis,
} from '../library/dateioperationen.js';
import { uploadBeginnt } from '../library/aktivitaet.js';
import { RASTER_SPALTEN } from '../library/medium.js';
import { ausblenden, backupZielFuer, hauptordnerAnlegen, hauptordnerEntfernen } from '../library/bibliotheken.js';
import { ANSEHEN, BEARBEITEN, bereicheFuer, brotkrumen, ordnerMitRecht } from '../library/rechte.js';
import { angemeldet, pruefen } from './hilfen.js';

const id = z.object({ id: z.string() });

export async function ordnerRouten(app: FastifyInstance): Promise<void> {
  app.get('/bereiche', async (req) => {
    const b = angemeldet(req);
    const bereiche = await bereicheFuer(b);
    // Titelbild und Anzahl für die Kacheln in der App (wie bei den Unterordnern)
    const ids = bereiche.map((x) => x.ordnerId);
    const extra = ids.length ? (await sql<{ id: string; anzahl: number; titel: string | null }>`
      select o.id,
        (select count(*)::int from medium m join ordner x on x.id = m.ordner_id
          where x.bibliothek_id = o.bibliothek_id and m.vermisst_seit is null
            and (o.rel_pfad = '' or x.rel_pfad = o.rel_pfad or starts_with(x.rel_pfad, o.rel_pfad || '/'))) as anzahl,
        (select m.id from medium m join ordner x on x.id = m.ordner_id
          where x.bibliothek_id = o.bibliothek_id and m.vermisst_seit is null and m.vorschau_status = 'fertig'
            and (o.rel_pfad = '' or x.rel_pfad = o.rel_pfad or starts_with(x.rel_pfad, o.rel_pfad || '/'))
          order by m.aufgenommen_am desc nulls last limit 1) as titel
      from ordner o where o.id in (${sql.join(ids)})`.execute(db)).rows : [];
    const nachId = new Map(extra.map((e) => [e.id, e]));
    return { bereiche: bereiche.map((x) => ({ ...x, anzahl: nachId.get(x.ordnerId)?.anzahl ?? 0, titel: nachId.get(x.ordnerId)?.titel ?? null })) };
  });

  /** Neuer Hauptordner in der Seitenleiste (neben «Familie»). */
  app.post('/hauptordner', async (req) => {
    const b = angemeldet(req);
    const { name, fuerAlle } = pruefen(z.object({ name: z.string(), fuerAlle: z.boolean().default(true) }), req.body);
    return hauptordnerAnlegen(b, name, fuerAlle);
  });

  app.delete('/hauptordner/:id', async (req) => {
    const b = angemeldet(req);
    await hauptordnerEntfernen(b, pruefen(id, req.params).id);
    return { ok: true };
  });

  /** Eintrag der Seitenleiste aus- oder wieder einblenden. */
  app.put('/bereiche/:id/ausgeblendet', async (req) => {
    const b = angemeldet(req);
    const { aus } = pruefen(z.object({ aus: z.boolean() }), req.body);
    await ausblenden(b, pruefen(id, req.params).id, aus);
    return { ok: true };
  });

  /** Wohin das Handy-Backup dieser Person geht: `Backup/<Name>`, entsteht beim ersten Mal. */
  app.post('/backup/ziel', async (req) => {
    const b = angemeldet(req);
    return { ordnerId: await backupZielFuer(b) };
  });

  /**
   * Welche dieser NAS-IDs (aus der Merkliste der App) liegen NICHT im eigenen Backup-Ordner?
   * Frühere Versionen haben Fotos, die schon in einem anderen Bereich lagen, nicht ins Backup gelegt.
   * Die App lädt diese einmal nach.
   */
  app.post('/backup/pruefen', async (req) => {
    const b = angemeldet(req);
    const { ids } = pruefen(z.object({ ids: z.array(z.string().uuid()).max(5000) }), req.body);
    if (!ids.length) return { fehlen: [] };
    const ziel = await db.selectFrom('ordner').select(['bibliothek_id', 'rel_pfad']).where('id', '=', await backupZielFuer(b)).executeTakeFirstOrThrow();
    const drin = await db.selectFrom('medium as m').innerJoin('ordner as o', 'o.id', 'm.ordner_id').select('m.id')
      .where('m.id', 'in', ids).where('m.vermisst_seit', 'is', null).where('m.bibliothek_id', '=', ziel.bibliothek_id)
      .where((w) => w.or([w('o.rel_pfad', '=', ziel.rel_pfad), w(sql<boolean>`starts_with(o.rel_pfad, ${ziel.rel_pfad + '/'})`, '=', true)]))
      .execute();
    const da = new Set(drin.map((m) => m.id));
    return { fehlen: ids.filter((i) => !da.has(i)) };
  });

  /** Ein Ordner mit Unterordnern (inkl. Anzahl und 3 Vorschaubildern) und den Fotos direkt darin. */
  app.get('/ordner/:id', async (req) => {
    const b = angemeldet(req);
    const o = await ordnerMitRecht(b, pruefen(id, req.params).id, ANSEHEN);
    const unterordner = await sql<{ id: string; name: string; anzahl: number; vorschau: string[] | null }>`
      select o.id, o.name,
        (select count(*)::int from medium m join ordner x on x.id = m.ordner_id
          where x.bibliothek_id = o.bibliothek_id and m.vermisst_seit is null
            and (x.rel_pfad = o.rel_pfad or starts_with(x.rel_pfad, o.rel_pfad || '/'))) as anzahl,
        (select array_agg(t.id) from (
          select m.id from medium m join ordner x on x.id = m.ordner_id
          where x.bibliothek_id = o.bibliothek_id and m.vermisst_seit is null and m.vorschau_status = 'fertig'
            and (x.rel_pfad = o.rel_pfad or starts_with(x.rel_pfad, o.rel_pfad || '/'))
          order by m.aufgenommen_am desc nulls last limit 3) t) as vorschau
      from ordner o
      where o.eltern_id = ${o.id} and o.vermisst_seit is null
      order by lower(o.name)`.execute(db);
    const medien = await db.selectFrom('medium as m').select(RASTER_SPALTEN)
      .where('m.ordner_id', '=', o.id).where('m.vermisst_seit', 'is', null)
      .orderBy('m.aufgenommen_am', 'asc').orderBy('m.dateiname', 'asc').execute();
    return {
      ordner: { id: o.id, name: o.rel_pfad === '' && o.bib.art === 'benutzer' && o.bib.besitzer_id === b.id ? 'Meine Fotos' : o.name, stufe: o.stufe, istWurzel: o.rel_pfad === '', nurLesen: o.bib.nur_lesen },
      brotkrumen: await brotkrumen(b, o),
      unterordner: unterordner.rows.map((u) => ({ ...u, vorschau: u.vorschau ?? [] })),
      medien,
    };
  });

  /** Nur die Unterordner (für den "Verschieben nach…"-Dialog). */
  app.get('/ordner/:id/unterordner', async (req) => {
    const b = angemeldet(req);
    const o = await ordnerMitRecht(b, pruefen(id, req.params).id, ANSEHEN);
    const kinder = await db.selectFrom('ordner as o')
      .select(['o.id', 'o.name', sql<boolean>`exists (select 1 from ordner k where k.eltern_id = o.id and k.vermisst_seit is null)`.as('hatKinder')])
      .where('o.eltern_id', '=', o.id).where('o.vermisst_seit', 'is', null).orderBy(sql`lower(o.name)`).execute();
    return { ordner: { id: o.id, name: o.name, stufe: o.stufe }, unterordner: kinder };
  });

  app.post('/ordner/:id/unterordner', async (req) => {
    const b = angemeldet(req);
    const { name } = pruefen(z.object({ name: z.string() }), req.body);
    return ordnerAnlegen(b, pruefen(id, req.params).id, name);
  });

  app.patch('/ordner/:id', async (req) => {
    const b = angemeldet(req);
    const { name } = pruefen(z.object({ name: z.string() }), req.body);
    await ordnerUmbenennen(b, pruefen(id, req.params).id, name);
    return { ok: true };
  });

  app.post('/ordner/:id/verschieben', async (req) => {
    const b = angemeldet(req);
    const { zielId } = pruefen(z.object({ zielId: z.string() }), req.body);
    await ordnerVerschieben(b, pruefen(id, req.params).id, zielId);
    return { ok: true };
  });

  app.delete('/ordner/:id', async (req) => {
    const b = angemeldet(req);
    await ordnerLoeschen(b, pruefen(id, req.params).id);
    return { ok: true };
  });

  /** Ganzen Ordner als ZIP (ohne Komprimierung: Fotos sind schon komprimiert, so geht es schnell). */
  app.get('/ordner/:id/zip', async (req, antwort) => {
    const b = angemeldet(req);
    const o = await ordnerMitRecht(b, pruefen(id, req.params).id, ANSEHEN);
    const wurzel = absolut(o.bib.pfad, o.rel_pfad);
    const name = (o.rel_pfad === '' ? o.bib.name : o.name) || 'Fotos';
    const zip = new ZipArchive({ store: true });
    zip.on('warning', (f: Error) => req.log.warn(f));
    zip.on('error', (f: Error) => req.log.error(f));
    async function hinzufuegen(abs: string, rel: string): Promise<void> {
      const eintraege = await fs.promises.readdir(abs, { withFileTypes: true }).catch(() => []);
      for (const e of eintraege) {
        if (wirdIgnoriert(e.name)) continue;
        const a = path.join(abs, e.name);
        if (e.isDirectory()) await hinzufuegen(a, relVerbinden(rel, e.name));
        else if (e.isFile() && (artVon(e.name) || e.name.toLowerCase().endsWith('.xmp'))) zip.file(a, { name: relVerbinden(name, rel, e.name) });
      }
    }
    antwort.header('Content-Type', 'application/zip');
    antwort.header('Content-Disposition', `attachment; filename*=UTF-8''${encodeURIComponent(name)}.zip`);
    void hinzufuegen(wurzel, '').then(() => zip.finalize(), (f) => {
      req.log.error(f);
      zip.abort();
    });
    return antwort.send(zip);
  });

  /**
   * Hochladen: multipart, beliebig viele Dateien. Vor jeder Datei darf ein Feld "relpfad" stehen
   * (z. B. "Ferien/Tag 1"), dann landet die Datei in diesem Unterordner. So kann man ganze Ordner hochladen.
   */
  app.post('/ordner/:id/hochladen', async (req) => {
    const b = angemeldet(req);
    const zielId = pruefen(id, req.params).id;
    const ziel = await ordnerMitRecht(b, zielId, 2);
    if (!req.isMultipart()) throw ungueltig('Erwartet wird ein Datei-Upload (multipart/form-data).');
    let relpfad = '';
    const ergebnisse: (HochladeErgebnis & { datei: string })[] = [];
    // Für die Statusanzeige in der Seitenleiste: «Backup läuft» bzw. «Hochladen läuft»
    const fertig = uploadBeginnt(b.id, b.anzeigename, ziel.bib.art === 'backup');
    try {
      for await (const teil of req.parts()) {
        if (teil.type === 'field') {
          if (teil.fieldname === 'relpfad') relpfad = String(teil.value ?? '');
          continue;
        }
        try {
          const r = await dateiAufnehmen(b, zielId, relpfad, teil.filename, teil.file);
          ergebnisse.push({ ...r, datei: teil.filename });
        } catch (fehler) {
          teil.file.resume();
          // Eigene Meldungen weitergeben; technische Fehler (mit Pfaden des Servers) nur ins Protokoll
          if (!(fehler instanceof HttpFehler)) req.log.error(fehler);
          const grund = fehler instanceof HttpFehler ? fehler.message : 'Die Datei konnte nicht gespeichert werden.';
          ergebnisse.push({ status: 'uebersprungen', grund, datei: teil.filename });
        }
        relpfad = '';
      }
    } finally {
      fertig(ergebnisse.length);
    }
    return { ergebnisse };
  });

  // ── Freigaben ──
  app.get('/ordner/:id/freigaben', async (req) => {
    const b = angemeldet(req);
    const o = await ordnerMitRecht(b, pruefen(id, req.params).id, BEARBEITEN);
    const freigaben = await db.selectFrom('freigabe as f').innerJoin('benutzer as u', 'u.id', 'f.benutzer_id')
      .select(['u.id as benutzerId', 'u.anzeigename', 'u.benutzername', 'f.stufe'])
      .where('f.ordner_id', '=', o.id).orderBy('u.anzeigename').execute();
    return { freigaben };
  });

  app.put('/ordner/:id/freigaben', async (req) => {
    const b = angemeldet(req);
    const o = await ordnerMitRecht(b, pruefen(id, req.params).id, BEARBEITEN);
    const e = pruefen(z.object({ benutzerId: z.string().uuid(), stufe: z.number().int().min(0).max(3) }), req.body);
    if (e.benutzerId === b.id) throw ungueltig('Dir selbst musst du nichts freigeben.');
    if (o.bib.art === 'benutzer' && o.bib.besitzer_id === e.benutzerId) throw ungueltig('Das ist der eigene Bereich dieser Person.');
    if (e.stufe === 0) {
      await db.deleteFrom('freigabe').where('ordner_id', '=', o.id).where('benutzer_id', '=', e.benutzerId).execute();
    } else {
      await db.insertInto('freigabe').values({ ordner_id: o.id, benutzer_id: e.benutzerId, stufe: e.stufe, erteilt_von: b.id })
        .onConflict((oc) => oc.columns(['ordner_id', 'benutzer_id']).doUpdateSet({ stufe: e.stufe, erteilt_von: b.id, erteilt_am: new Date() }))
        .execute();
    }
    return { ok: true };
  });
}
