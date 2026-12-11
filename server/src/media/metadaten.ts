import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { ExifDateTime, ExifTool, type Tags } from 'exiftool-vendored';
import { config } from '../config.js';
import type { MediumArt } from '../db/db.js';

const ausfuehren = promisify(execFile);

/**
 * Eigene exiftool-Instanz mit festen Zeitlimits: eine kaputte Datei oder ein nicht startendes
 * exiftool darf nie den ganzen Server blockieren. PZ_EXIFTOOL erlaubt einen eigenen Pfad
 * (unter Windows nötig, weil das mitgelieferte exiftool.exe an der 260-Zeichen-Grenze scheitert).
 */
const exiftool = new ExifTool({
  maxProcs: Math.max(1, Math.min(4, Math.floor(os.availableParallelism() / 2))),
  taskTimeoutMillis: 60_000,
  spawnTimeoutMillis: 30_000,
  ...(exiftoolPfad() ? { exiftoolPath: exiftoolPfad()! } : {}),
});

function exiftoolPfad(): string | null {
  if (process.env.PZ_EXIFTOOL) return process.env.PZ_EXIFTOOL;
  // Entwicklung unter Windows: scripts/dev-db.ts legt eine Kopie an einen kurzen Pfad
  if (process.platform === 'win32' && process.env.LOCALAPPDATA) {
    const kopie = path.join(process.env.LOCALAPPDATA, 'pictscher-dev', 'exiftool', 'exiftool.exe');
    if (fs.existsSync(kopie)) return kopie;
  }
  return null;
}

export interface Metadaten {
  breite: number | null;
  hoehe: number | null;
  aufgenommen_am: Date | null;
  dauer_ms: number | null;
  breitengrad: number | null;
  laengengrad: number | null;
  kamera_marke: string | null;
  kamera_modell: string | null;
  objektiv: string | null;
  blende: number | null;
  belichtung: string | null;
  iso: number | null;
  brennweite: number | null;
  video_codec: string | null;
}

/**
 * Aufnahmezeit als "Wanduhrzeit" (so wie die Kamera sie anzeigte), gespeichert als UTC.
 * Fotos sollen die Uhrzeit vom Ort der Aufnahme zeigen, nicht die Zeitzone des Servers.
 */
function wanduhr(wert: unknown): Date | null {
  if (wert instanceof ExifDateTime) {
    if (!wert.year || wert.year < 1900) return null;
    return new Date(Date.UTC(wert.year, (wert.month ?? 1) - 1, wert.day ?? 1, wert.hour ?? 0, wert.minute ?? 0, wert.second ?? 0, wert.millisecond ?? 0));
  }
  return null;
}

function zahl(wert: unknown): number | null {
  if (typeof wert === 'number' && Number.isFinite(wert)) return wert;
  if (typeof wert === 'string') {
    const n = parseFloat(wert);
    return Number.isFinite(n) ? n : null;
  }
  return null;
}

function text(wert: unknown): string | null {
  if (wert === undefined || wert === null) return null;
  const s = String(wert).trim();
  return s ? s.slice(0, 200) : null;
}

async function videoCodec(datei: string): Promise<string | null> {
  try {
    const { stdout } = await ausfuehren(config.ffprobe, ['-v', 'error', '-protocol_whitelist', 'file', '-select_streams', 'v:0', '-show_entries', 'stream=codec_name', '-of', 'csv=p=0', datei], { timeout: 30_000 });
    return stdout.trim() || null;
  } catch {
    return null;
  }
}

export async function metadatenLesen(datei: string, art: MediumArt, dateiGeaendert: Date): Promise<Metadaten> {
  let t: Tags = {};
  try {
    t = await exiftool.read(datei);
  } catch {
    /* kaputte Datei: wir nehmen, was wir haben */
  }
  const ti = t as Record<string, unknown>;

  let breite = zahl(ti.ImageWidth) ?? zahl(ti.ExifImageWidth);
  let hoehe = zahl(ti.ImageHeight) ?? zahl(ti.ExifImageHeight);
  // Hochformat: Kameras speichern oft quer und vermerken die Drehung
  const ausrichtung = zahl(ti.Orientation);
  const drehung = zahl(ti.Rotation);
  if ((ausrichtung !== null && ausrichtung >= 5 && ausrichtung <= 8) || drehung === 90 || drehung === 270) {
    [breite, hoehe] = [hoehe, breite];
  }

  const aufgenommen =
    wanduhr(ti.DateTimeOriginal) ?? wanduhr(ti.SubSecDateTimeOriginal) ?? wanduhr(ti.CreationDate) ??
    wanduhr(ti.CreateDate) ?? wanduhr(ti.MediaCreateDate) ?? wanduhr(ti.DateCreated) ??
    // Ohne Datum in der Datei: Änderungsdatum der Datei
    new Date(Date.UTC(dateiGeaendert.getFullYear(), dateiGeaendert.getMonth(), dateiGeaendert.getDate(), dateiGeaendert.getHours(), dateiGeaendert.getMinutes(), dateiGeaendert.getSeconds()));

  const breitengrad = zahl(ti.GPSLatitude);
  const laengengrad = zahl(ti.GPSLongitude);
  const gpsGueltig = breitengrad !== null && laengengrad !== null && !(breitengrad === 0 && laengengrad === 0)
    && Math.abs(breitengrad) <= 90 && Math.abs(laengengrad) <= 180;

  const dauer = zahl(ti.Duration);

  return {
    breite: breite ? Math.round(breite) : null,
    hoehe: hoehe ? Math.round(hoehe) : null,
    aufgenommen_am: aufgenommen,
    dauer_ms: art === 'video' && dauer !== null ? Math.round(dauer * 1000) : null,
    breitengrad: gpsGueltig ? breitengrad : null,
    laengengrad: gpsGueltig ? laengengrad : null,
    kamera_marke: text(ti.Make),
    kamera_modell: text(ti.Model),
    objektiv: text(ti.LensModel ?? ti.Lens ?? ti.LensID),
    blende: zahl(ti.FNumber ?? ti.Aperture),
    belichtung: text(ti.ExposureTime ?? ti.ShutterSpeed),
    iso: zahl(ti.ISO) !== null ? Math.round(zahl(ti.ISO)!) : null,
    brennweite: zahl(ti.FocalLength),
    video_codec: art === 'video' ? await videoCodec(datei) : null,
  };
}

/** Beim Beenden aufrufen, sonst bleiben exiftool-Prozesse hängen. */
export const metadatenBeenden = () => exiftool.end();
export { exiftool };
