import { describe, expect, it } from 'vitest';
import { artVon, verbrauchMessen } from './verbrauch.js';

describe('Verbrauch', () => {
  it('ordnet Prozesse zu', () => {
    expect(artVon('ffmpeg', 'ffmpeg -i a.mov')).toBe('ffmpeg');
    expect(artVon('perl', '/app/node_modules/exiftool-vendored.pl/bin/exiftool -stay_open')).toBe('exiftool');
    expect(artVon('node', 'node dist/main.js')).toBe('server');
    expect(artVon('sh', 'sh')).toBe('andere');
  });

  it('misst mindestens den eigenen Prozess', async () => {
    const v = await verbrauchMessen();
    expect(v.kerne).toBeGreaterThan(0);
    expect(v.cpuProzent).toBeGreaterThanOrEqual(0);
    expect(v.cpuProzent).toBeLessThanOrEqual(100);
    expect(v.speicher.belegt).toBeGreaterThan(0);
    expect(v.prozesse.length).toBeGreaterThan(0);
  });
});
