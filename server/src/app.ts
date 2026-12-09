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
import { systemRouten } from './routes/system.js';
import { verwaltungRouten } from './routes/verwaltung.js';
import './routes/hilfen.js';

const GIB = 1024 ** 3;

export async function appBauen() {
  const app = Fastify({
    logger: { level: config.logStufe },
    bodyLimit: 2 * 1024 * 1024,
    trustProxy: process.env.PZ_HINTER_PROXY === '1',
  });

  await app.register(cookie);
  await app.register(multipart, { limits: { fileSize: 64 * GIB, files: 5000, fields: 10000, fieldSize: 4096 } });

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
