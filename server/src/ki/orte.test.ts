import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { beforeAll, describe, expect, it } from 'vitest';

// Kleine Ortsliste statt der grossen GeoNames-Datei (die gibt es nur im Image)
let orte: typeof import('./orte.js');
beforeAll(async () => {
  const datei = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'pz-orte-')), 'orte.tsv');
  fs.writeFileSync(datei, ['Zürich (Kreis 1)\t47.36667\t8.55\tCH', 'Winterthur\t47.5\t8.75\tCH', 'Konstanz\t47.66033\t9.17582\tDE'].join('\n'));
  process.env.PZ_ORTE = datei;
  orte = await import('./orte.js');
});

describe('Orte', () => {
  it('findet den nächsten Ort mit Land', () => {
    expect(orte.orteVerfuegbar()).toBe(true);
    expect(orte.ortFinden(47.37, 8.54167)).toEqual({ ort: 'Zürich', land: 'CH' });
    expect(orte.ortFinden(47.65, 9.18)?.ort).toBe('Konstanz');
  });

  it('gibt keinen Ortsnamen für Punkte weit weg von allem', () => {
    expect(orte.ortFinden(0, -30)?.ort ?? null).toBeNull();
  });

  it('übersetzt Ländercodes auf Deutsch', () => {
    expect(orte.landName('CH')).toBe('Schweiz');
    expect(orte.landName(null)).toBeNull();
  });
});
