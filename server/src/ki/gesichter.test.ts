import { describe, expect, it } from 'vitest';
import { ausrichtung, funde } from './gesichter.js';

const ZIEL = [38.2946, 51.6963, 73.5318, 51.5014, 56.0252, 71.7366, 41.5493, 92.3655, 70.7299, 92.2041];

describe('Gesichter ohne KI-Dienst', () => {
  it('richtet Merkpunkte auf die Zielpunkte aus: schon richtig liegende bleiben, wie sie sind', () => {
    const [a, b, tx, ty] = ausrichtung(ZIEL);
    expect(a).toBeCloseTo(1, 6);
    expect(b).toBeCloseTo(0, 6);
    expect(tx).toBeCloseTo(0, 4);
    expect(ty).toBeCloseTo(0, 4);
  });

  it('gleicht doppelte Grösse und Verschiebung aus', () => {
    const quelle = ZIEL.map((z, i) => z * 2 + (i % 2 ? 10 : 300));
    const [a, b, tx, ty] = ausrichtung(quelle);
    expect(a).toBeCloseTo(0.5, 6);
    expect(b).toBeCloseTo(0, 6);
    expect(a * quelle[0] - b * quelle[1] + tx).toBeCloseTo(ZIEL[0], 4);
    expect(b * quelle[0] + a * quelle[1] + ty).toBeCloseTo(ZIEL[1], 4);
  });

  it('liest die Ausgaben des Finders und fasst doppelte Funde zusammen', () => {
    const g = 64;
    const leer = (n: number, k: number) => ({ data: new Float32Array(((g / n) ** 2) * k) });
    const aus: Record<string, { data: Float32Array }> = {};
    for (const s of [8, 16, 32]) {
      aus[`cls_${s}`] = leer(s, 1);
      aus[`obj_${s}`] = leer(s, 1);
      aus[`bbox_${s}`] = leer(s, 4);
      aus[`kps_${s}`] = leer(s, 10);
    }
    // Zwei fast gleiche Funde bei Schritt 8, Zelle (2,3) und (2,4), einer schwach bei Schritt 32
    for (const [i, score] of [[2 * 8 + 3, 0.9], [2 * 8 + 4, 0.85]] as const) {
      aus.cls_8.data[i] = score;
      aus.obj_8.data[i] = 1;
      aus.bbox_8.data.set([0, 0, Math.log(4), Math.log(4)], i * 4);
    }
    aus.cls_32.data[0] = 0.5;
    aus.obj_32.data[0] = 1;
    const f = funde(aus, g);
    expect(f).toHaveLength(1);
    expect(f[0].score).toBeCloseTo(Math.sqrt(0.9), 5);
    expect(f[0].x).toBeCloseTo(3 * 8 - 16, 5);
    expect(f[0].y).toBeCloseTo(2 * 8 - 16, 5);
    expect(f[0].b).toBeCloseTo(32, 5);
  });
});
