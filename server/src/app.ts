import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import cookie from '@fastify/cookie';
import multipart from '@fastify/multipart';
import statisch from '@fastify/static';
import Fastify, { type FastifyError } from 'fastify';
import { benutzerAusAnfrage } from './auth/anmeldung.js';
import { config } from './config.js';
import { HttpFehler } from './lib/fehler.js';
import { kiRouten } from './routes/ki.js';
import { medienRouten } from './routes/medien.js';
import { ordnerRouten } from './routes/ordner.js';
import { statistikRouten } from './routes/statistik.js';
import { systemRouten } from './routes/system.js';
import { verwaltungRouten } from './routes/verwaltung.js';
import { zustandRouten } from './routes/zustand.js';
import './routes/hilfen.js';

const GIB = 1024 ** 3;

/** Prüfsummen der Inline-Skripte der Startseite, damit die CSP genau diese erlaubt und sonst keine. */
async function inlineSkriptHashes(datei: string): Promise<string[]> {
  const html = await fs.readFile(datei, 'utf8').catch(() => '');
  return [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map((m) => crypto.createHash('sha256').update(m[1]!).digest('base64'));
}

export async function appBauen() {
  const app = Fastify({
    logger: { level: config.logStufe },
    bodyLimit: 2 * 1024 * 1024,
    trustProxy: process.env.PZ_HINTER_PROXY === '1',
  });

  await app.register(cookie);
  await app.register(multipart, { limits: { fileSize: config.maxDateiGb * GIB, files: 5000, fields: 10000, fieldSize: 4096 } });

  // Sicherheits-Header für alle Antworten. Die CSP erlaubt nur eigene Skripte (plus die zwei kleinen
  // Inline-Skripte der Startseite, per Prüfsumme) und für die Karte die Kacheln von OpenFreeMap.
  const skriptHashes = config.webPfad ? await inlineSkriptHashes(path.join(config.webPfad, 'index.html')) : [];
  const csp = [
    "default-src 'self'",
    `script-src 'self' ${skriptHashes.map((h) => `'sha256-${h}'`).join(' ')}`.trim(),
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob: https://tiles.openfreemap.org",
    "connect-src 'self' https://tiles.openfreemap.org",
    "font-src 'self' data:",
    "media-src 'self' blob:",
    "worker-src 'self' blob:",
    "child-src 'self' blob:",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
  ].join('; ');
  app.addHook('onSend', async (req, antwort, daten) => {
    antwort.header('X-Content-Type-Options', 'nosniff');
    antwort.header('X-Frame-Options', 'DENY');
    antwort.header('Referrer-Policy', 'same-origin');
    antwort.header('Cross-Origin-Opener-Policy', 'same-origin');
    antwort.header('Permissions-Policy', 'camera=(), microphone=(), payment=(), usb=()');
    antwort.header('Content-Security-Policy', csp);
    if (req.protocol === 'https') antwort.header('Strict-Transport-Security', 'max-age=15552000');
    // Antworten der Schnittstelle enthalten private Daten: nicht zwischenspeichern (Dateien setzen ihr eigenes Cache-Control)
    if (req.url.startsWith('/api/') && !antwort.getHeader('cache-control')) antwort.header('Cache-Control', 'no-store');
    return daten;
  });

  app.decorateRequest('benutzer', null);
  app.addHook('onRequest', async (req) => {
    if (!req.url.startsWith('/api/')) return;
    // Schutz gegen fremde Webseiten, die Aktionen im Namen der angemeldeten Person auslösen wollen
    if (!['GET', 'HEAD', 'OPTIONS'].includes(req.method) && req.headers.origin) {
      let host = '';
      try {
        host = new URL(req.headers.origin).host;
      } catch { /* ungültig = fremd */ }
      if (host !== req.headers.host) throw new HttpFehler(403, 'Anfrage von einer fremden Seite abgelehnt.', 'fremde_herkunft');
    }
    req.benutzer = await benutzerAusAnfrage(req);
  });

  app.setErrorHandler((fehler: FastifyError | HttpFehler, req, antwort) => {
    if (fehler instanceof HttpFehler) return antwort.code(fehler.status).send({ fehler: fehler.message, code: fehler.code });
    // Zwei gleichzeitige Anfragen wollten dasselbe anlegen (z. B. Doppelklick): das ist ein Konflikt, kein Absturz
    if ((fehler as { code?: string }).code === '23505') {
      // Trotzdem protokollieren: steckt ein echter Programmfehler dahinter, soll er im Protokoll stehen (Codex-Review)
      req.log.warn({ constraint: (fehler as { constraint?: string }).constraint, url: req.url }, 'Eindeutigkeit verletzt (409)');
      return antwort.code(409).send({ fehler: 'Das gibt es schon (gleichzeitig angelegt).', code: 'konflikt' });
    }
    const status = (fehler as FastifyError).statusCode ?? 500;
    if (status < 500) return antwort.code(status).send({ fehler: fehler.message, code: (fehler as FastifyError).code });
    req.log.error(fehler);
    return antwort.code(500).send({ fehler: 'Da ist etwas schiefgelaufen. Details stehen im Protokoll des Servers.', code: 'intern' });
  });

  await app.register(async (api) => {
    await systemRouten(api);
    await ordnerRouten(api);
    await medienRouten(api);
    await verwaltungRouten(api);
    await kiRouten(api);
    await statistikRouten(api);
    await zustandRouten(api);
    api.setNotFoundHandler((_req, antwort) => antwort.code(404).send({ fehler: 'Diese Schnittstelle gibt es nicht.', code: 'nicht_gefunden' }));
  }, { prefix: '/api' });

  // Die Weboberfläche (eine Single-Page-App): unbekannte Pfade bekommen index.html
  if (config.webPfad) {
    await app.register(statisch, {
      root: config.webPfad, wildcard: false, index: ['index.html'], cacheControl: false,
      // Programmdateien mit Prüfsumme im Namen ändern sich nie; die Startseite immer frisch holen,
      // sonst zeigt sie nach einem Update noch auf Dateien, die es nicht mehr gibt.
      setHeaders: (antwort, pfad) => {
        const datei = pfad.split(path.sep).join('/');
        antwort.header('Cache-Control', datei.includes('/_app/immutable/') ? 'public, max-age=31536000, immutable'
          : datei.endsWith('.html') ? 'no-cache' : 'public, max-age=3600');
      },
    });
    app.setNotFoundHandler((req, antwort) => {
      // Fehlende Programmdateien nie durch die Startseite ersetzen: der Browser würde sie sonst als Skript zwischenspeichern
      if (req.method !== 'GET' || req.url.startsWith('/api/') || req.url.startsWith('/_app/')) return antwort.code(404).send({ fehler: 'Nicht gefunden.' });
      return antwort.header('Cache-Control', 'no-cache').sendFile('index.html');
    });
  }

  return app;
}
