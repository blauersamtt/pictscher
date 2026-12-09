import { spawn } from 'node:child_process';
import os from 'node:os';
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

/**
 * Wandelt ein Video in H.264/AAC um, höchstens 1080p, für die Wiedergabe im Browser.
 * Das Original bleibt unangetastet. Hardware-Beschleunigung folgt (QuickSync, NVENC, VAAPI).
 */
export async function videoUmwandeln(datei: string, id: string): Promise<void> {
  const ziel = videoPfad(id);
  const temp = ziel + '.teil.mp4';
  await fs.mkdir(path.dirname(ziel), { recursive: true });
  await new Promise<void>((ok, fehler) => {
    const p = spawn(config.ffmpeg, [
      '-v', 'error', '-y', '-threads', String(config.videoKerne), '-i', datei,
      '-map', '0:v:0', '-map', '0:a:0?',
      '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '23', '-pix_fmt', 'yuv420p',
      '-vf', "scale='if(gt(iw,ih),-2,min(1080,iw))':'if(gt(iw,ih),min(1080,ih),-2)'",
      '-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart', temp,
    ], { stdio: ['ignore', 'ignore', 'pipe'] });
    // Hintergrundarbeit: niedrigste Priorität, damit NAS, Web und andere Container flüssig bleiben
    if (p.pid) try { os.setPriority(p.pid, 19); } catch { /* nicht überall erlaubt */ }
    let fehlertext = '';
    p.stderr.on('data', (d) => (fehlertext = (fehlertext + d).slice(-2000)));
    p.on('error', fehler);
    p.on('close', (code) => (code === 0 ? ok() : fehler(new Error(`ffmpeg ${code}: ${fehlertext}`))));
  });
  await fs.rename(temp, ziel);
}

export async function videoLoeschen(id: string): Promise<void> {
  await fs.rm(videoPfad(id), { force: true });
}
