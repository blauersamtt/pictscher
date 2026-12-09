import { describe, expect, it } from 'vitest';
import { ausBytes, VektorIndex, zuBytes } from './vektoren.js';

function zufall(dim: number, saat: number): Float32Array {
  const v = new Float32Array(dim);
  let x = saat;
  for (let i = 0; i < dim; i++) {
    x = (x * 1103515245 + 12345) % 2147483648;
    v[i] = x / 2147483648 - 0.5;
  }
  const n = Math.hypot(...v);
  return v.map((w) => w / n);
}

describe('VektorIndex', () => {
  it('findet den ähnlichsten Vektor zuerst, trotz 8-Bit-Speicher', () => {
    const idx = new VektorIndex<string>(64, 2);
    for (let i = 0; i < 50; i++) idx.setzen(`v${i}`, zufall(64, i + 1));
    expect(idx.anzahl).toBe(50); // ist über den Startplatz hinaus gewachsen
    const treffer = idx.suchen(zufall(64, 8), 3);
    expect(treffer[0].id).toBe('v7');
    expect(treffer[0].score).toBeGreaterThan(0.98);
    expect(treffer[1].score).toBeLessThan(treffer[0].score);
  });

  it('beachtet Mindestwert und Filter', () => {
    const idx = new VektorIndex<number>(32);
    for (let i = 0; i < 10; i++) idx.setzen(i, zufall(32, i + 100));
    expect(idx.suchen(zufall(32, 103), 10, 0.9).map((t) => t.id)).toEqual([3]);
    expect(idx.suchen(zufall(32, 103), 10, -1, (id) => id !== 3).some((t) => t.id === 3)).toBe(false);
  });

  it('ersetzt und entfernt Einträge', () => {
    const idx = new VektorIndex<string>(16);
    idx.setzen('a', zufall(16, 1));
    idx.setzen('b', zufall(16, 2));
    idx.setzen('a', zufall(16, 2));
    expect(idx.anzahl).toBe(2);
    expect(idx.aehnlichkeit('a', 'b')).toBeGreaterThan(0.98);
    idx.entfernen('a');
    expect(idx.anzahl).toBe(1);
    expect(idx.hat('a')).toBe(false);
    expect(idx.suchen(zufall(16, 2), 5).map((t) => t.id)).toEqual(['b']);
  });

  it('wandelt Vektoren verlustfrei in Bytes und zurück', () => {
    const v = zufall(8, 5);
    expect(Array.from(ausBytes(zuBytes(v)))).toEqual(Array.from(v));
  });
});
