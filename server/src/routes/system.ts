import crypto from 'node:crypto';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import { z } from 'zod';
import {
  alleSitzungenBeenden, bremsePruefen, cookieLoeschen, cookieSetzen, fehlversuchMerken, fehlversucheVergessen, KONTO_GRENZE,
  passwortGenug, passwortHashen, passwortPruefen, sitzungBeenden, sitzungErstellen, tokenAus,
} from '../auth/anmeldung.js';
import { config } from '../config.js';
import { db, einstellungLesen, einstellungSchreiben } from '../db/db.js';
import { stand } from '../jobs/warteschlange.js';
import { TEMPI, tempo, tempoSetzen } from '../jobs/tempo.js';
import { videoHardwareStand } from '../media/video.js';
import { HttpFehler, konflikt } from '../lib/fehler.js';
import { benutzerAnlegen, familieSicherstellen } from '../library/bibliotheken.js';
import { angemeldet, nurAdmin, pruefen } from './hilfen.js';

/** Unter welchen Adressen Pictscher erreichbar ist (für die App und Hinweise in der Oberfläche). */
export interface Adressen {
  heimnetz: string | null;
  tailscale: string | null;
}

const adresse = z.string().trim().max(300).regex(/^https?:\/\/[^\s]+$/i, 'muss mit http:// oder https:// beginnen').nullable().or(z.literal('').transform(() => null));

// ── Update-Hinweis: einmal am Tag auf GitHub nachschauen, Fehler still ignorieren ──
let neueste: { version: string; url: string; geprueft: number } | null = null;
async function updatePruefen(): Promise<{ version: string; url: string } | null> {
  if (neueste && Date.now() - neueste.geprueft < 86_400_000) return neueste.version !== config.version ? neueste : null;
  try {
    const r = await fetch('https://api.github.com/repos/blauersamtt/pictscher/releases/latest', {
      headers: { accept: 'application/vnd.github+json', 'user-agent': 'pictscher' }, signal: AbortSignal.timeout(5000),
    });
    if (!r.ok) throw new Error(String(r.status));
    const j = (await r.json()) as { tag_name?: string; html_url?: string };
    const version = (j.tag_name ?? '').replace(/^v/, '');
    neueste = { version: version || config.version, url: j.html_url ?? '', geprueft: Date.now() };
  } catch {
    neueste = { version: config.version, url: '', geprueft: Date.now() };
  }
  return neueste.version !== config.version && neueste.url ? neueste : null;
}

function istNeuer(a: string, b: string): boolean {
  const x = a.split('.').map(Number), y = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) if ((x[i] ?? 0) !== (y[i] ?? 0)) return (x[i] ?? 0) > (y[i] ?? 0);
  return false;
}

export function benutzerAntwort(b: { id: string; benutzername: string; anzeigename: string; ist_admin: boolean }) {
  return { id: b.id, benutzername: b.benutzername, anzeigename: b.anzeigename, istAdmin: b.ist_admin };
}

let einrichtungLaeuft = false;

/**
 * Einmal-Code für die Einrichtung. Ohne ihn könnte auf einem Server im Internet jemand Fremdes als Erster
 * die Einrichtung abschliessen und Admin werden. Er steht beim Start im Protokoll des Servers.
 * Im Heimnetz (direkte Anfrage von einer privaten Adresse) braucht es ihn nicht.
 */
const einrichtungsCode = crypto.randomBytes(5).toString('hex').toUpperCase().replace(/(.{5})/, '$1-');

/** 127/8, 10/8, 172.16/12, 192.168/16, 100.64/10 (Tailscale), ::1, fc00::/7, fe80::/10 */
export function istPrivateAdresse(ip: string): boolean {
  const v4 = ip.replace(/^::ffff:/i, '');
  const t = v4.split('.').map(Number);
  if (t.length === 4 && t.every((x) => Number.isInteger(x) && x >= 0 && x <= 255)) {
    const [a, b] = t as [number, number];
    return a === 127 || a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) || (a === 100 && b >= 64 && b <= 127);
  }
  const v6 = ip.toLowerCase();
  return v6 === '::1' || /^f[cd][0-9a-f]{2}:/.test(v6) || /^fe[89ab][0-9a-f]:/.test(v6);
}

/** Kommt die Anfrage direkt aus dem Heimnetz? Hinter einem Proxy (X-Forwarded-For) zählt nur, was dieser meldet. */
function codeNoetig(req: FastifyRequest): boolean {
  const ueberProxy = !!req.headers['x-forwarded-for'] && process.env.PZ_HINTER_PROXY !== '1';
  return ueberProxy || !istPrivateAdresse(req.ip);
}

function codeStimmt(eingabe: string | undefined): boolean {
  const a = Buffer.from((eingabe ?? '').trim().toUpperCase()), b = Buffer.from(einrichtungsCode);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

export async function systemRouten(app: FastifyInstance): Promise<void> {
  const anfangs = await db.selectFrom('benutzer').select(db.fn.countAll<number>().as('n')).executeTakeFirst().catch(() => null);
  if (anfangs && Number(anfangs.n) === 0) {
    app.log.warn(`Pictscher ist noch nicht eingerichtet. Einrichtungs-Code (nur nötig ausserhalb des Heimnetzes): ${einrichtungsCode}`);
  }

  app.get('/einrichtung', async (req) => {
    const anzahl = await db.selectFrom('benutzer').select(db.fn.countAll<number>().as('n')).executeTakeFirstOrThrow();
    const eingerichtet = Number(anzahl.n) > 0;
    // Den Pfad der Bibliothek nur zeigen, solange die Einrichtung noch läuft (der Assistent braucht ihn)
    return eingerichtet
      ? { eingerichtet, version: config.version }
      : { eingerichtet, version: config.version, bibliothek: config.bibliothekPfad, codeNoetig: codeNoetig(req) };
  });

  /** Erster Start: Admin anlegen, Bereiche anlegen, Adressen speichern, gleich anmelden. */
  app.post('/einrichtung', async (req, antwort) => {
    const e = pruefen(z.object({
      anzeigename: z.string().trim().min(1).max(80),
      benutzername: z.string().trim().min(2).max(32),
      passwort: z.string(),
      heimnetz: adresse.optional(),
      tailscale: adresse.optional(),
      code: z.string().max(40).optional(),
    }), req.body);
    if (codeNoetig(req)) {
      const bremse = `einrichtung|${req.ip}`;
      bremsePruefen(bremse);
      if (!codeStimmt(e.code)) {
        fehlversuchMerken(bremse);
        throw new HttpFehler(403, 'Der Einrichtungs-Code stimmt nicht. Er steht im Protokoll des Servers (Docker-Log).', 'code_falsch');
      }
    }
    // Zwei gleichzeitige Einrichtungen dürfen nicht beide einen Admin anlegen
    if (einrichtungLaeuft) throw konflikt('Die Einrichtung läuft gerade schon.');
    einrichtungLaeuft = true;
    let b;
    try {
      const anzahl = await db.selectFrom('benutzer').select(db.fn.countAll<number>().as('n')).executeTakeFirstOrThrow();
      if (Number(anzahl.n) > 0) throw konflikt('Pictscher ist schon eingerichtet.');
      await familieSicherstellen();
      b = await benutzerAnlegen({ benutzername: e.benutzername, anzeigename: e.anzeigename, passwort: e.passwort, istAdmin: true }, null);
      await einstellungSchreiben('adressen', { heimnetz: e.heimnetz ?? null, tailscale: e.tailscale ?? null } satisfies Adressen);
    } finally {
      einrichtungLaeuft = false;
    }
    const token = await sitzungErstellen(b.id, req.headers['user-agent'] ?? null);
    cookieSetzen(antwort, token);
    return { benutzer: benutzerAntwort(b) };
  });

  app.post('/anmelden', async (req, antwort) => {
    const e = pruefen(z.object({ benutzername: z.string().trim().min(1).max(64), passwort: z.string().min(1).max(512), geraet: z.string().max(200).optional() }), req.body);
    const name = e.benutzername.toLowerCase();
    const bremse = `${req.ip}|${name}`, konto = `konto|${name}`;
    bremsePruefen(bremse);
    bremsePruefen(konto, KONTO_GRENZE);
    const b = await db.selectFrom('benutzer').selectAll().where('benutzername', '=', name).executeTakeFirst();
    // Auch bei unbekanntem Namen gleich lange rechnen, damit man Namen nicht erraten kann
    const ok = await passwortPruefen(b?.passwort_hash ?? '$argon2id$v=19$m=19456,t=2,p=1$AAAAAAAAAAAAAAAAAAAAAA$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', e.passwort);
    if (!b || !ok || b.deaktiviert_am) {
      fehlversuchMerken(bremse);
      fehlversuchMerken(konto);
      throw new HttpFehler(401, 'Benutzername oder Passwort stimmt nicht.', 'anmeldung_falsch');
    }
    fehlversucheVergessen(bremse);
    fehlversucheVergessen(konto);
    const token = await sitzungErstellen(b.id, e.geraet ?? req.headers['user-agent'] ?? null);
    cookieSetzen(antwort, token);
    // Die App braucht das Token selbst (Bearer); der Browser nutzt das Cookie
    return { benutzer: benutzerAntwort(b), token: e.geraet ? token : undefined };
  });

  app.post('/abmelden', async (req, antwort) => {
    const token = tokenAus(req);
    if (token) await sitzungBeenden(token);
    cookieLoeschen(antwort);
    return { ok: true };
  });

  app.get('/ich', async (req) => {
    const b = angemeldet(req);
    return { benutzer: benutzerAntwort(b) };
  });

  app.post('/ich/passwort', async (req, antwort) => {
    const b = angemeldet(req);
    const e = pruefen(z.object({ alt: z.string(), neu: z.string() }), req.body);
    // Gleiche Bremse wie bei der Anmeldung: mit einer gestohlenen Sitzung soll man das Passwort nicht raten können
    const bremse = `passwort:${b.id}`;
    bremsePruefen(bremse);
    if (!(await passwortPruefen(b.passwort_hash, e.alt))) {
      fehlversuchMerken(bremse);
      throw new HttpFehler(400, 'Das bisherige Passwort stimmt nicht.', 'passwort_falsch');
    }
    fehlversucheVergessen(bremse);
    passwortGenug(e.neu);
    await db.updateTable('benutzer').set({ passwort_hash: await passwortHashen(e.neu) }).where('id', '=', b.id).execute();
    // Alle Geräte abmelden; dieses bekommt gleich eine neue Sitzung
    await alleSitzungenBeenden(b.id);
    cookieSetzen(antwort, await sitzungErstellen(b.id, req.headers['user-agent'] ?? null));
    return { ok: true };
  });

  app.get('/adressen', async (req) => {
    angemeldet(req);
    return einstellungLesen<Adressen>('adressen', { heimnetz: null, tailscale: null });
  });

  app.put('/adressen', async (req) => {
    nurAdmin(req);
    const e = pruefen(z.object({ heimnetz: adresse, tailscale: adresse }), req.body);
    await einstellungSchreiben('adressen', e);
    return e;
  });

  // Wie stark Pictscher im Hintergrund rechnen darf (Vorschaubilder, Videos, KI)
  app.get('/arbeitstempo', async (req) => {
    nurAdmin(req);
    return { tempo: tempo(), videoHardware: videoHardwareStand() };
  });

  app.put('/arbeitstempo', async (req) => {
    nurAdmin(req);
    const e = pruefen(z.object({ tempo: z.enum(TEMPI) }), req.body);
    await tempoSetzen(e.tempo);
    return { tempo: tempo(), videoHardware: videoHardwareStand() };
  });

  app.get('/status', async (req) => {
    const b = angemeldet(req);
    const zahlen = await db.selectFrom('medium').select([
      db.fn.countAll<number>().as('medien'),
      db.fn.sum<number>('groesse').as('bytes'),
    ]).where('vermisst_seit', 'is', null).executeTakeFirstOrThrow();
    const update = b.ist_admin ? await updatePruefen() : null;
    return {
      version: config.version,
      update: update && istNeuer(update.version, config.version) ? update : null,
      medien: Number(zahlen.medien),
      bytes: Number(zahlen.bytes ?? 0),
      arbeit: await stand(),
    };
  });
}
