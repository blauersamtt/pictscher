import { describe, expect, it } from 'vitest';
import { artVon, nurEigene, verbrauchMessen } from './verbrauch.js';

describe('Verbrauch', () => {
  it('ordnet Prozesse zu', () => {
    expect(artVon('ffmpeg', 'ffmpeg -i a.mov')).toBe('ffmpeg');
    expect(artVon('perl', '/app/node_modules/exiftool-vendored.pl/bin/exiftool -stay_open')).toBe('exiftool');
    expect(artVon('node', 'node dist/main.js')).toBe('server');
    expect(artVon('sh', 'sh')).toBe('andere');
  });

  it('zählt nur den eigenen Prozess und seine Nachkommen', () => {
    const alle = [
      { pid: 1, eltern: 0 },
      { pid: 10, eltern: 1 }, // Pictscher
      { pid: 11, eltern: 10 }, // ffmpeg
      { pid: 12, eltern: 11 }, // Enkel
      { pid: 20, eltern: 1 }, // fremd
    ];
    expect(nurEigene(alle, 10).map((p) => p.pid).sort()).toEqual([10, 11, 12]);
  });

  it('misst mindestens den eigenen Prozess', async () => {
    const v = await verbrauchMessen();
    expect(v.kerne).toBeGreaterThan(0);
    expect(v.cpuProzent).toBeGreaterThanOrEqual(0);
    expect(v.cpuProzent).toBeLessThanOrEqual(100);
    expect(v.speicher.belegt).toBeGreaterThan(0);
    expect(v.prozesse.some((p) => p.art === 'server')).toBe(true);
  });
});
