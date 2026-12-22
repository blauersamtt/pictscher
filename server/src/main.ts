import fs from 'node:fs/promises';
import { appBauen } from './app.js';
import { abgelaufeneSitzungenLoeschen } from './auth/anmeldung.js';
import { config, pfade } from './config.js';
import { db, pool } from './db/db.js';
import { migrieren } from './db/migrieren.js';
import { bearbeiterRegistrieren } from './jobs/bearbeiter.js';
import { einreihen, starten, stoppen } from './jobs/warteschlange.js';
import { bibliothekLogSetzen, hauptordnerEntdecken } from './library/bibliotheken.js';
import { papierkorbAufraeumen } from './library/dateioperationen.js';
import { vermissteAufraeumen } from './library/scanner.js';
import { alleBeenden, alleBeobachten } from './library/waechter.js';
import { indexLaden, kiSchleife, kiStoppen } from './ki/analyse.js';
import { orteNachtragen } from './ki/orte.js';
import { leerePersonenLoeschen, verwaisteGesichterNachholen } from './ki/personen.js';
import { tempoLaden } from './jobs/tempo.js';
import { metadatenBeenden } from './media/metadaten.js';

// Neue Ordner und Dateien so anlegen, dass man sie über die NAS-Freigabe weiter bearbeiten kann
process.umask(config.umask);

const app = await appBauen();
const log = (text: string, fehler?: unknown) => (fehler ? app.log.error({ err: fehler }, text) : app.log.info(text));

async function allesAbgleichen(): Promise<void> {
  await neueHauptordner();
  const bibs = await db.selectFrom('bibliothek').select('id').execute();
  for (const b of bibs) await einreihen('vollscan', { bibliothek: b.id });
}

/** Übernimmt Ordner, die jemand direkt auf dem NAS neben «Familie» angelegt hat. */
async function neueHauptordner(): Promise<void> {
  const neu = await hauptordnerEntdecken();
  if (neu.length) log(`Neue Ordner auf dem NAS übernommen: ${neu.join(', ')}`);
}

/** Führt eine Aufgabe regelmässig aus; Fehler landen im Protokoll statt den Server zu beenden. */
function regelmaessig(name: string, ms: number, fn: () => Promise<unknown>): void {
  setInterval(() => void fn().catch((f) => log(`${name} fehlgeschlagen`, f)), ms).unref();
}

/**
 * Prüft, ob Pictscher in einen Ordner schreiben darf. Häufigster Einrichtungsfehler: Docker legt fehlende
 * Ordner als root an, Pictscher läuft aber als normaler Benutzer (z. B. 99:100 auf Unraid).
 */
async function beschreibbar(ordner: string, wozu: string): Promise<void> {
  try {
    await fs.mkdir(ordner, { recursive: true });
    const probe = `${ordner}/.pictscher-schreibtest-${process.pid}`;
    await fs.writeFile(probe, '');
    await fs.rm(probe);
  } catch (f) {
    const wer = typeof process.getuid === 'function' ? `${process.getuid()}:${process.getgid?.()}` : 'diesen Benutzer';
    throw new Error(
      `Pictscher darf nicht in ${ordner} (${wozu}) schreiben. ` +
        `Lösung auf dem NAS: chown -R ${wer} <Ordner auf dem NAS, der auf ${ordner} zeigt>. ` +
        `Ursprünglicher Fehler: ${(f as Error).message}`,
    );
  }
}

try {
  await beschreibbar(config.bibliothekPfad, 'deine Fotos');
  await beschreibbar(config.datenPfad, 'Vorschaubilder und Einstellungen');
  await migrieren((t) => app.log.info(t));
  await Promise.all([pfade.vorschau, pfade.video, pfade.temp].map((p) => fs.mkdir(p, { recursive: true })));

  bibliothekLogSetzen(log);
  bearbeiterRegistrieren();
  await tempoLaden();
  await starten(log);
  // Zuerst erreichbar werden, dann im Hintergrund überwachen und abgleichen: bei vielen Bereichen dauerte
  // das sonst Minuten, in denen Web und App «Server nicht erreichbar» zeigten (Audit 2026-12: 3 min bei 10'000 Bereichen)
  await app.listen({ port: config.port, host: config.host });
  log(`Pictscher ${config.version} läuft auf Port ${config.port}. Bibliothek: ${config.bibliothekPfad}`);
  void (async () => {
    await alleBeobachten(log);
    // Beim Start einmal alles abgleichen: fängt ab, was sich geändert hat, während Pictscher aus war
    await allesAbgleichen();
  })().catch((f) => log('Abgleich beim Start fehlgeschlagen', f));

  // KI: gespeicherte Vektoren laden, dann im Hintergrund weiterarbeiten
  void indexLaden()
    .then(() => {
      // Ohne KI-Dienst erkennt der Server die Gesichter selbst
      void kiSchleife(log);
      if (!config.kiUrls.length) log('Kein KI-Dienst (PZ_KI_URL nicht gesetzt): Gesichter erkennt Pictscher selbst, die Suche in Worten braucht den KI-Dienst.');
    })
    .catch((f) => log('KI-Index konnte nicht geladen werden', f));
  void orteNachtragen().catch((f) => log('Ortsnamen fehlgeschlagen', f));

  regelmaessig('Aufräumen', 5 * 60_000, vermissteAufraeumen);
  // Neue Hauptordner jede Minute suchen: nur ein Blick in einen Ordner, und die Dateiüberwachung
  // meldet auf Netzlaufwerken (z. B. Unraid-Freigaben) nicht jede Änderung
  regelmaessig('Neue Ordner suchen', 60_000, neueHauptordner);
  regelmaessig('Ortsnamen', 5 * 60_000, orteNachtragen);
  regelmaessig('Gesichter nachgruppieren', 30 * 60_000, async () => {
    await verwaisteGesichterNachholen();
    await leerePersonenLoeschen();
  });
  regelmaessig('Papierkorb leeren', 60 * 60_000, papierkorbAufraeumen);
  regelmaessig('Sitzungen aufräumen', 60 * 60_000, abgelaufeneSitzungenLoeschen);
  // Nachts um 3 Uhr eine Vollprüfung (die Dateiüberwachung kann auf Netzlaufwerken Ereignisse verpassen)
  let letzteNacht = '';
  regelmaessig('Nächtliche Prüfung', 10 * 60_000, async () => {
    const jetzt = new Date();
    const tag = jetzt.toDateString();
    if (jetzt.getHours() === 3 && letzteNacht !== tag) {
      letzteNacht = tag;
      await allesAbgleichen();
    }
  });
} catch (fehler) {
  log('Pictscher konnte nicht starten', fehler);
  process.exit(1);
}

let beendet = false;
async function beenden(signal: string): Promise<void> {
  if (beendet) return;
  beendet = true;
  log(`${signal} erhalten, Pictscher wird beendet …`);
  stoppen();
  kiStoppen();
  await Promise.allSettled([alleBeenden(), metadatenBeenden(), app.close()]);
  await pool.end().catch(() => {});
  process.exit(0);
}
process.on('SIGTERM', () => void beenden('SIGTERM'));
process.on('SIGINT', () => void beenden('SIGINT'));
