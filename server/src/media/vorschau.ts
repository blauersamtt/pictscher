import { execFile } from 'node:child_process';
import fs from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';
import sharp, { type Sharp } from 'sharp';
import heicDecode from 'heic-decode';
import { config, pfade } from '../config.js';
import type { MediumArt } from '../db/db.js';
import { exiftool } from './metadaten.js';
import { NUR_DATEIEN } from './video.js';

const ausfuehren = promisify(execFile);
sharp.cache(false);
// Mehrere Vorschaubilder laufen parallel; jedes einzelne auf einem Kern, sonst teilen sich Dutzende Threads die CPU
sharp.concurrency(1);

export type Groesse = 'klein' | 'gross' | 'uhd';

/**
 * klein: Raster (kürzere Seite 384 px), gross: Betrachter (längere Seite 2048 px),
 * uhd: Fernseher und Beamer in 4K (längere Seite 3840 px), entsteht erst, wenn jemand sie anschaut.
 */
export function vorschauPfad(id: string, groesse: Groesse): string {
  return path.join(pfade.vorschau, id.slice(0, 2), `${id}-${groesse}.webp`);
}

/**
 * Grenzen gegen «Bildbomben» (winzige Datei, riesiges Bild), die beim Entpacken den Speicher sprengen.
 * 250 Megapixel reichen für jedes Kamerabild und die meisten Panoramen.
 */
export const MAX_PIXEL = 250_000_000;
const MAX_HEIC_BYTES = 200 * 1024 * 1024;

async function heicLesen(datei: string): Promise<Sharp> {
  // HEIC wird hier ganz in den Speicher gelesen und entpackt: Grösse vorher begrenzen
  if ((await fs.stat(datei)).size > MAX_HEIC_BYTES) throw new Error('HEIC-Datei zu gross für eine Vorschau');
  const { width, height, data } = await heicDecode({ buffer: await fs.readFile(datei) });
  if (width * height > MAX_PIXEL) throw new Error('Bild zu gross für eine Vorschau');
  return sharp(Buffer.from(data.buffer, data.byteOffset, data.byteLength), { raw: { width, height, channels: 4 }, limitInputPixels: MAX_PIXEL });
}

/** RAW-Dateien enthalten fast immer ein fertiges JPEG der Kamera. Das nehmen wir. */
async function rawLesen(datei: string, id: string): Promise<Sharp> {
  const ziel = path.join(pfade.temp, `${id}-raw.jpg`);
  await fs.mkdir(pfade.temp, { recursive: true });
  try {
    // Die Kameras legen das Bild unter verschiedenen Namen ab. exiftool meldet «1 image files read»,
    // wenn es keins findet; dann der nächste Name, zuletzt libvips direkt (kann z. B. DNG lesen).
    let gefunden = false;
    for (const holen of [exiftool.extractJpgFromRaw, exiftool.extractPreview, exiftool.extractThumbnail]) {
      try {
        await holen.call(exiftool, datei, ziel);
        gefunden = (await fs.stat(ziel)).size > 0;
      } catch {
        /* nächster Versuch */
      }
      if (gefunden) break;
    }
    if (!gefunden) {
      try {
        const s = sharp(datei, { failOn: 'none', limitInputPixels: MAX_PIXEL });
        await s.metadata();
        return s;
      } catch {
        throw new Error('In dieser RAW-Datei steckt kein Vorschaubild, und sie lässt sich nicht direkt lesen.');
      }
    }
    const puffer = await fs.readFile(ziel);
    // Das eingebettete JPEG hat oft keine Ausrichtung; die steht in der RAW-Datei
    const tags = (await exiftool.read(datei)) as Record<string, unknown>;
    const ausrichtung = typeof tags.Orientation === 'number' ? tags.Orientation : 1;
    return sharp(await sharp(puffer).withMetadata({ orientation: ausrichtung }).toBuffer());
  } finally {
    await fs.rm(ziel, { force: true });
  }
}

/** Ein Standbild aus dem Video, nach einer Sekunde (bei sehr kurzen Videos ganz am Anfang). */
async function videoBild(datei: string, dauerMs: number | null): Promise<Sharp> {
  const sekunde = dauerMs && dauerMs > 2000 ? '1' : '0';
  const { stdout } = await ausfuehren(
    config.ffmpeg,
    ['-v', 'error', '-threads', '1', '-ss', sekunde, ...NUR_DATEIEN, '-i', datei, '-frames:v', '1', '-f', 'image2pipe', '-vcodec', 'png', '-'],
    { encoding: 'buffer', maxBuffer: 256 * 1024 * 1024, timeout: 60_000 },
  );
  if (!stdout.length) throw new Error('ffmpeg lieferte kein Bild');
  return sharp(stdout, { limitInputPixels: MAX_PIXEL });
}

async function quelleOeffnen(datei: string, id: string, art: MediumArt, mime: string | null, dauerMs: number | null): Promise<Sharp> {
  if (art === 'video') return videoBild(datei, dauerMs);
  if (art === 'raw') return rawLesen(datei, id);
  if (mime === 'image/heic' || mime === 'image/heif') {
    // sharp kann HEIC nur, wenn libvips mit HEVC gebaut ist; sonst über libheif (WebAssembly)
    try {
      const s = sharp(datei, { failOn: 'none', limitInputPixels: MAX_PIXEL });
      await s.metadata();
      return s;
    } catch {
      return heicLesen(datei);
    }
  }
  return sharp(datei, { failOn: 'none', animated: false, limitInputPixels: MAX_PIXEL });
}

/** Erzeugt beide Vorschaugrössen. Wirft bei Fehlern, damit der Auftrag als 'fehler' markiert wird. */
export async function vorschauErzeugen(datei: string, id: string, art: MediumArt, mime: string | null, dauerMs: number | null): Promise<void> {
  // Eine alte 4K-Fassung passt nicht mehr zur (geänderten) Datei; sie entsteht bei Bedarf neu
  await fs.rm(vorschauPfad(id, 'uhd'), { force: true });
  const quelle = await quelleOeffnen(datei, id, art, mime, dauerMs);
  // Einmal drehen (EXIF-Ausrichtung) und als Zwischenbild halten
  const gedreht = await quelle.rotate().resize({ width: 2048, height: 2048, fit: 'inside', withoutEnlargement: true }).toBuffer();
  const ordner = path.dirname(vorschauPfad(id, 'klein'));
  await fs.mkdir(ordner, { recursive: true });
  await Promise.all([
    sharp(gedreht).webp({ quality: 82 }).toFile(vorschauPfad(id, 'gross')),
    sharp(gedreht).resize({ width: 384, height: 384, fit: 'outside', withoutEnlargement: true }).webp({ quality: 74 }).toFile(vorschauPfad(id, 'klein')),
  ]);
}

export async function vorschauLoeschen(id: string): Promise<void> {
  await Promise.all((['klein', 'gross', 'uhd'] as const).map((g) => fs.rm(vorschauPfad(id, g), { force: true })));
}

// 4K-Bilder nacheinander erzeugen (eine Diashow fragt immer das nächste Bild schon vorher an)
let uhdKette: Promise<unknown> = Promise.resolve();
const uhdLaufend = new Map<string, Promise<void>>();

/** 4K-Fassung für Fernseher und Beamer. Videos haben keine; kleine Fotos bekommen einfach ihre Originalgrösse. */
export function uhdErzeugen(datei: string, id: string, art: MediumArt, mime: string | null): Promise<void> {
  const laufend = uhdLaufend.get(id);
  if (laufend) return laufend;
  const arbeit = uhdKette.then(async () => {
    const quelle = await quelleOeffnen(datei, id, art, mime, null);
    const ziel = vorschauPfad(id, 'uhd');
    await fs.mkdir(path.dirname(ziel), { recursive: true });
    await quelle.rotate().resize({ width: 3840, height: 3840, fit: 'inside', withoutEnlargement: true }).webp({ quality: 84 }).toFile(ziel + '.teil');
    await fs.rename(ziel + '.teil', ziel);
  });
  const fertig = arbeit.finally(() => uhdLaufend.delete(id));
  uhdKette = fertig.catch(() => {});
  uhdLaufend.set(id, fertig);
  return fertig;
}
