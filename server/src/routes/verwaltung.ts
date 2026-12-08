import type { FastifyInstance } from 'fastify';
import { sql } from 'kysely';
import { z } from 'zod';
import { alleSitzungenBeenden, passwortGenug, passwortHashen } from '../auth/anmeldung.js';
import { db } from '../db/db.js';
import { einreihen } from '../jobs/warteschlange.js';
import { nichtGefunden, ungueltig } from '../lib/fehler.js';
import { bibliothekAnlegen, bibliothekEntfernen, benutzerAnlegen } from '../library/bibliotheken.js';
import { endgueltigLoeschen, papierkorbListe, wiederherstellen } from '../library/dateioperationen.js';
import { angemeldet, nurAdmin, pruefen } from './hilfen.js';
import { benutzerAntwort } from './system.js';

const id = z.object({ id: z.string().uuid() });

export async function verwaltungRouten(app: FastifyInstance): Promise<void> {
  // ── Personen ──

  /** Kurze Liste aller aktiven Personen, z. B. um einen Ordner freizugeben. Für alle Angemeldeten. */
  app.get('/personen', async (req) => {
    angemeldet(req);
    const personen = await db.selectFrom('benutzer').select(['id', 'anzeigename', 'benutzername'])
      .where('deaktiviert_am', 'is', null).orderBy('anzeigename').execute();
    return { personen };
  });

  app.get('/benutzer', async (req) => {
    nurAdmin(req);
    const liste = await db.selectFrom('benutzer as u')
      .select(['u.id', 'u.benutzername', 'u.anzeigename', 'u.ist_admin', 'u.erstellt_am', 'u.deaktiviert_am', 'u.speicherlimit_bytes'])
      .select(sql<Date | null>`(select max(s.zuletzt_am) from sitzung s where s.benutzer_id = u.id)`.as('zuletzt_aktiv'))
      .orderBy('u.anzeigename').execute();
    return { benutzer: liste };
  });

  app.post('/benutzer', async (req) => {
    const admin = nurAdmin(req);
    const e = pruefen(z.object({
      benutzername: z.string(), anzeigename: z.string().max(80), passwort: z.string(), istAdmin: z.boolean().default(false),
    }), req.body);
    const b = await benutzerAnlegen(e, admin.id);
    return { benutzer: benutzerAntwort(b) };
  });

  app.patch('/benutzer/:id', async (req) => {
    const admin = nurAdmin(req);
    const { id: bid } = pruefen(id, req.params);
    const e = pruefen(z.object({
      anzeigename: z.string().trim().min(1).max(80).optional(),
      passwort: z.string().optional(),
      istAdmin: z.boolean().optional(),
      deaktiviert: z.boolean().optional(),
    }), req.body);
    const b = await db.selectFrom('benutzer').selectAll().where('id', '=', bid).executeTakeFirst();
    if (!b) throw nichtGefunden('Person nicht gefunden.');
    if (bid === admin.id && (e.istAdmin === false || e.deaktiviert)) throw ungueltig('Du kannst dir nicht selbst die Admin-Rechte nehmen oder dich sperren.');
    const werte: Record<string, unknown> = {};
    if (e.anzeigename !== undefined) werte.anzeigename = e.anzeigename;
    if (e.istAdmin !== undefined) werte.ist_admin = e.istAdmin;
    if (e.deaktiviert !== undefined) werte.deaktiviert_am = e.deaktiviert ? new Date() : null;
    if (e.passwort !== undefined) {
      passwortGenug(e.passwort);
      werte.passwort_hash = await passwortHashen(e.passwort);
    }
    if (Object.keys(werte).length) await db.updateTable('benutzer').set(werte).where('id', '=', bid).execute();
    if (e.passwort !== undefined || e.deaktiviert) await alleSitzungenBeenden(bid);
    return { ok: true };
  });

  // ── Bibliotheken / eingebundene Ordner ──

  app.get('/bibliotheken', async (req) => {
    nurAdmin(req);
    const liste = await db.selectFrom('bibliothek as b').leftJoin('benutzer as u', 'u.id', 'b.besitzer_id')
      .select(['b.id', 'b.name', 'b.pfad', 'b.art', 'b.nur_lesen', 'b.zuletzt_gescannt_am', 'u.anzeigename as besitzer'])
      .select((eb) => eb.selectFrom('medium as m').select(eb.fn.countAll<number>().as('n')).whereRef('m.bibliothek_id', '=', 'b.id').where('m.vermisst_seit', 'is', null).as('medien'))
      .orderBy('b.art').orderBy('b.name').execute();
    return { bibliotheken: liste };
  });

  /** Einen vorhandenen Ordner einbinden (z. B. das alte Fotoarchiv), optional nur zum Ansehen. */
  app.post('/bibliotheken', async (req) => {
    nurAdmin(req);
    const e = pruefen(z.object({ name: z.string().trim().min(1).max(80), pfad: z.string().trim().min(1), nurLesen: z.boolean().default(false) }), req.body);
    if (!e.pfad.startsWith('/') && !/^[a-z]:[\\/]/i.test(e.pfad)) throw ungueltig('Bitte den vollständigen Pfad angeben, z. B. /extern/Fotoarchiv.');
    const bib = await bibliothekAnlegen({ name: e.name, pfad: e.pfad, art: 'extern', besitzerId: null, nurLesen: e.nurLesen });
    return { id: bib.id };
  });

  app.post('/bibliotheken/:id/scannen', async (req) => {
    nurAdmin(req);
    const { id: bid } = pruefen(id, req.params);
    await einreihen('vollscan', { bibliothek: bid });
    return { ok: true };
  });

  app.delete('/bibliotheken/:id', async (req) => {
    nurAdmin(req);
    await bibliothekEntfernen(pruefen(id, req.params).id);
    return { ok: true };
  });

  // ── Papierkorb ──

  app.get('/papierkorb', async (req) => {
    const b = angemeldet(req);
    return { eintraege: await papierkorbListe(b) };
  });

  app.post('/papierkorb/:id/wiederherstellen', async (req) => {
    const b = angemeldet(req);
    await wiederherstellen(b, pruefen(id, req.params).id);
    return { ok: true };
  });

  app.delete('/papierkorb/:id', async (req) => {
    const b = angemeldet(req);
    await endgueltigLoeschen(b, pruefen(id, req.params).id);
    return { ok: true };
  });
}
