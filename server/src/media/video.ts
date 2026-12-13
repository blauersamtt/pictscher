import { spawn } from 'node:child_process';
import os from 'node:os';
import fsSync from 'node:fs';
import fs from 'node:fs/promises';
import path from 'node:path';
import { config, pfade } from '../config.js';

/** Videos, die jeder Browser direkt abspielt: H.264 in MP4/MOV, VP9/AV1 in WebM. */
export function brauchtUmwandlung(mime: string | null, codec: string | null): boolean {
  if (!codec) return true;
  if (codec === 'h264' && (mime === 'video/mp4' || mime === 'video/quicktime')) return false;
  if ((codec === 'vp9' || codec === 'vp8' || codec === 'av1') && mime === 'video/webm') return false;
  return true;
}

export function videoPfad(id: string): string {
  return path.join(pfade.video, id.slice(0, 2), `${id}.mp4`);
}

// Längere Seite bleibt, kürzere höchstens 1080 Pixel (Hoch- und Querformat)
const BREITE = "'if(gt(iw,ih),-2,min(1080,iw))'";
const HOEHE = "'if(gt(iw,ih),min(1080,ih),-2)'";
// Puffer für Ton und Bild grösser als üblich: sonst bricht ffmpeg bei manchen Handyvideos ab
// («Too many packets buffered for output stream»), etwa wenn der Ton viel früher beginnt als das Bild.
const TON = ['-c:a', 'aac', '-b:a', '160k', '-max_muxing_queue_size', '4096', '-movflags', '+faststart'];
/**
 * Eingaben nur als Datei lesen: Eine hochgeladene «.mp4» könnte in Wahrheit eine Playlist sein, die ffmpeg
 * sonst andere Dateien oder Adressen im Netz öffnen liesse. Gilt auch für ffprobe und die Standbilder.
 */
export const NUR_DATEIEN = ['-protocol_whitelist', 'file'];
/** Ein hängender ffmpeg-Prozess wird nach dieser Zeit beendet. */
const FFMPEG_ZEITLIMIT_MS = 4 * 3_600_000;

/** Umwandlung auf dem Prozessor (libx264): geht immer, kostet aber viel Rechenzeit. */
export function softwareArgumente(datei: string, ziel: string, kerne: number): string[] {
  return [
    '-v', 'error', '-y', '-threads', String(kerne), ...NUR_DATEIEN, '-i', datei,
    '-map', '0:v:0', '-map', '0:a:0?',
    '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '23', '-pix_fmt', 'yuv420p',
    '-vf', `scale=${BREITE}:${HOEHE}`,
    ...TON, ziel,
  ];
}

/** Umwandlung auf der Grafikeinheit (VAAPI): Entschlüsseln, Verkleinern und Verschlüsseln ohne den Prozessor. */
export function hardwareArgumente(datei: string, ziel: string, geraet: string): string[] {
  return [
    '-v', 'error', '-y',
    '-hwaccel', 'vaapi', '-hwaccel_device', geraet, '-hwaccel_output_format', 'vaapi', ...NUR_DATEIEN, '-i', datei,
    '-map', '0:v:0', '-map', '0:a:0?',
    '-vf', `scale_vaapi=w=${BREITE}:h=${HOEHE}:format=nv12`,
    '-c:v', 'h264_vaapi', '-qp', '23',
    ...TON, ziel,
  ];
}

// Nach mehreren Fehlschlägen in Folge (fehlende Rechte, Treiber) nicht mehr versuchen
let hardwareFehlerInFolge = 0;

/** Das Grafikgerät für Videos, oder null (keins da, abgeschaltet oder kaputt). */
export function videoGeraet(): string | null {
  const wahl = config.videoHardware;
  if (wahl === 'aus' || hardwareFehlerInFolge >= 3) return null;
  const geraet = wahl === 'auto' ? '/dev/dri/renderD128' : wahl;
  return fsSync.existsSync(geraet) ? geraet : null;
}

/** Für die Einstellungen: Läuft die Umwandlung über die Grafikeinheit? */
export function videoHardwareStand(): 'aktiv' | 'aus' | 'nicht gefunden' | 'gestört' {
  if (config.videoHardware === 'aus') return 'aus';
  if (hardwareFehlerInFolge >= 3) return 'gestört';
  return videoGeraet() ? 'aktiv' : 'nicht gefunden';
}

/**
 * Wandelt ein Video in H.264/AAC um, höchstens 1080p, für die Wiedergabe im Browser.
 * Das Original bleibt unangetastet. Wenn möglich über die Grafikeinheit, sonst auf dem Prozessor.
 */
export async function videoUmwandeln(datei: string, id: string): Promise<void> {
  const ziel = videoPfad(id);
  const temp = ziel + '.teil.mp4';
  await fs.mkdir(path.dirname(ziel), { recursive: true });
  const geraet = videoGeraet();
  if (geraet) {
    try {
      await ffmpeg(hardwareArgumente(datei, temp, geraet));
      hardwareFehlerInFolge = 0;
      await fs.rename(temp, ziel);
      return;
    } catch {
      // z. B. ein Format, das die Grafikeinheit nicht kann: dieses Video auf dem Prozessor
      hardwareFehlerInFolge++;
      await fs.rm(temp, { force: true });
    }
  }
  await ffmpeg(softwareArgumente(datei, temp, config.videoKerne));
  await fs.rename(temp, ziel);
}

function ffmpeg(argumente: string[]): Promise<void> {
  return new Promise<void>((ok, fehler) => {
    const p = spawn(config.ffmpeg, argumente, { stdio: ['ignore', 'ignore', 'pipe'] });
    // Hintergrundarbeit: niedrigste Priorität, damit NAS, Web und andere Container flüssig bleiben
    if (p.pid) try { os.setPriority(p.pid, 19); } catch { /* nicht überall erlaubt */ }
    let fehlertext = '';
    const wecker = setTimeout(() => {
      fehlertext += ' (Zeitlimit überschritten)';
      p.kill('SIGKILL');
    }, FFMPEG_ZEITLIMIT_MS);
    p.stderr.on('data', (d) => (fehlertext = (fehlertext + d).slice(-2000)));
    p.on('error', (f) => {
      clearTimeout(wecker);
      fehler(f);
    });
    p.on('close', (code) => {
      clearTimeout(wecker);
      if (code === 0) ok();
      else fehler(new Error(`ffmpeg ${code}: ${fehlertext}`));
    });
  });
}

export async function videoLoeschen(id: string): Promise<void> {
  await fs.rm(videoPfad(id), { force: true });
}
