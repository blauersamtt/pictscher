import fs from 'node:fs';
import type { FastifyReply, FastifyRequest } from 'fastify';
import type { z } from 'zod';
import type { Benutzer } from '../db/db.js';
import { HttpFehler, ungueltig, verboten } from '../lib/fehler.js';

declare module 'fastify' {
  interface FastifyRequest {
    benutzer: Benutzer | null;
  }
}

export function angemeldet(req: FastifyRequest): Benutzer {
  if (!req.benutzer) throw new HttpFehler(401, 'Bitte zuerst anmelden.', 'nicht_angemeldet');
  return req.benutzer;
}

export function nurAdmin(req: FastifyRequest): Benutzer {
  const b = angemeldet(req);
  if (!b.ist_admin) throw verboten('Das dürfen nur Admins.');
  return b;
}

/** Prüft den Inhalt einer Anfrage gegen ein Schema; Fehler als verständliche Meldung. */
export function pruefen<T extends z.ZodType>(schema: T, wert: unknown): z.infer<T> {
  const r = schema.safeParse(wert ?? {});
  if (!r.success) {
    const p = r.error.issues[0];
    throw ungueltig(p ? `${p.path.join('.') || 'Eingabe'}: ${p.message}` : 'Ungültige Eingabe.');
  }
  return r.data;
}

/**
 * Schickt eine Datei mit Unterstützung für Range-Anfragen (Videos spulen, grosse Downloads fortsetzen).
 */
export async function dateiSenden(req: FastifyRequest, antwort: FastifyReply, datei: string, mime: string, optionen: { herunterladen?: string; cache?: string } = {}) {
  const st = await fs.promises.stat(datei).catch(() => null);
  if (!st?.isFile()) throw new HttpFehler(404, 'Die Datei ist auf der Festplatte nicht mehr da.', 'datei_fehlt');
  const groesse = st.size;
  antwort.header('Accept-Ranges', 'bytes');
  antwort.header('Content-Type', mime);
  antwort.header('Last-Modified', st.mtime.toUTCString());
  antwort.header('Cache-Control', optionen.cache ?? 'private, max-age=3600');
  if (optionen.herunterladen) {
    antwort.header('Content-Disposition', `attachment; filename*=UTF-8''${encodeURIComponent(optionen.herunterladen)}`);
  }
  const bereich = req.headers.range ? /^bytes=(\d*)-(\d*)$/.exec(req.headers.range) : null;
  if (bereich && (bereich[1] || bereich[2])) {
    let start: number;
    let ende: number;
    if (bereich[1]) {
      start = Number(bereich[1]);
      ende = bereich[2] ? Math.min(Number(bereich[2]), groesse - 1) : groesse - 1;
    } else {
      start = Math.max(0, groesse - Number(bereich[2]));
      ende = groesse - 1;
    }
    if (start > ende || start >= groesse) {
      antwort.header('Content-Range', `bytes */${groesse}`);
      return antwort.code(416).send();
    }
    antwort.code(206);
    antwort.header('Content-Range', `bytes ${start}-${ende}/${groesse}`);
    antwort.header('Content-Length', ende - start + 1);
    return antwort.send(fs.createReadStream(datei, { start, end: ende }));
  }
  antwort.header('Content-Length', groesse);
  return antwort.send(fs.createReadStream(datei));
}
