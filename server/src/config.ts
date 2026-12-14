import os from 'node:os';
import path from 'node:path';

function zahl(wert: string | undefined, standard: number): number {
  const n = Number(wert);
  return Number.isFinite(n) && n > 0 ? n : standard;
}

/** Alle Einstellungen kommen aus Umgebungsvariablen (PZ_…), damit Docker sie setzen kann. */
export const config = {
  version: '0.4.10',
  port: zahl(process.env.PZ_PORT, 3210),
  host: process.env.PZ_HOST ?? '0.0.0.0',
  datenbankUrl: process.env.PZ_DATENBANK_URL ?? 'postgres://pictscher:pictscher@localhost:5432/pictscher',
  /** Wurzel der Bibliothek, darin Benutzer/ und Familie/. */
  bibliothekPfad: path.resolve(process.env.PZ_BIBLIOTHEK ?? '/bibliothek'),
  /** Interne Daten: Vorschaubilder, umgewandelte Videos, Zwischenablage. */
  datenPfad: path.resolve(process.env.PZ_DATEN ?? '/daten'),
  /** Gebaute Weboberfläche. */
  webPfad: process.env.PZ_WEB ? path.resolve(process.env.PZ_WEB) : null,
  ffmpeg: process.env.PZ_FFMPEG ?? 'ffmpeg',
  ffprobe: process.env.PZ_FFPROBE ?? 'ffprobe',
  /** an | aus | abfragen (für Netzlaufwerke ohne Dateisystem-Ereignisse) */
  ueberwachung: (process.env.PZ_UEBERWACHUNG ?? 'an') as 'an' | 'aus' | 'abfragen',
  /**
   * Wie viele Vorschaubilder gleichzeitig entstehen. Bewusst sparsam (höchstens ein Viertel der Kerne, max. 3):
   * Das NAS soll beim ersten Einlesen nicht heiss laufen. Jedes Vorschaubild rechnet nur auf einem Kern.
   */
  vorschauParallel: zahl(process.env.PZ_VORSCHAU_PARALLEL, Math.max(1, Math.min(3, Math.floor(os.availableParallelism() / 4)))),
  /**
   * Videos mit der Grafikeinheit umwandeln (Intel QuickSync / AMD über VAAPI): auto | aus | Gerätepfad.
   * auto nimmt /dev/dri/renderD128, wenn es da ist, und fällt bei Problemen auf den Prozessor zurück.
   */
  videoHardware: process.env.PZ_VIDEO_HARDWARE ?? 'auto',
  /** Wie viele Kerne ffmpeg für ein Video nehmen darf. */
  videoKerne: zahl(process.env.PZ_VIDEO_KERNE, Math.max(1, Math.min(2, Math.floor(os.availableParallelism() / 4)))),
  /** Nur über HTTPS? Dann wird das Sitzungs-Cookie als secure markiert. */
  sicheresCookie: process.env.PZ_SICHERES_COOKIE === '1',
  /** Grösste erlaubte Datei beim Hochladen, in GB. Schützt davor, dass jemand mit einer Datei die Platte füllt. */
  maxDateiGb: zahl(process.env.PZ_MAX_DATEI_GB, 20),
  papierkorbTage: zahl(process.env.PZ_PAPIERKORB_TAGE, 30),
  /** Wie lange eine verschwundene Datei auf ihr Wiederauftauchen (Verschieben) wartet. */
  vermisstMinuten: zahl(process.env.PZ_VERMISST_MINUTEN, 10),
  logStufe: process.env.PZ_LOG ?? 'info',
  /**
   * Rechte für neue Ordner und Dateien (wie umask). 002 = die Gruppe darf mitschreiben, damit man
   * über die NAS-Freigabe (SMB) auch in Ordner kopieren kann, die Pictscher angelegt hat.
   * Auf Unraid sind alle Benutzer in der Gruppe "users" (100), Pictscher läuft als 99:100.
   */
  umask: umaskAus(process.env.PZ_UMASK, 0o002),
  /**
   * KI-Dienste, durch Komma getrennt, in Vorzugsreihenfolge. Typisch: zuerst der KI-Helfer auf dem
   * starken PC, dann der KI-Container im NAS. Leer = KI aus.
   */
  kiUrls: (process.env.PZ_KI_URL ?? '').split(',').map((u) => u.trim().replace(/\/+$/, '')).filter(Boolean),
  /** Gemeinsamer Schlüssel mit den KI-Diensten (PZ_KI_SCHLUESSEL dort). */
  kiSchluessel: process.env.PZ_KI_SCHLUESSEL ?? '',
  /** Wie viele Fotos gleichzeitig an die KI gehen. */
  kiParallel: zahl(process.env.PZ_KI_PARALLEL, 2),
};

function umaskAus(wert: string | undefined, standard: number): number {
  if (!wert || !/^[0-7]{1,4}$/.test(wert)) return standard;
  return parseInt(wert, 8);
}

export const pfade = {
  vorschau: path.join(config.datenPfad, 'vorschau'),
  video: path.join(config.datenPfad, 'video'),
  temp: path.join(config.datenPfad, 'temp'),
  /** Gesichtsmodelle für die Erkennung ohne KI-Dienst (werden beim ersten Gebrauch geladen). */
  modelle: process.env.PZ_MODELLE ? path.resolve(process.env.PZ_MODELLE) : path.join(config.datenPfad, 'modelle'),
};
