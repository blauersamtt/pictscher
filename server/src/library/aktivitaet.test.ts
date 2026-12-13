import { beforeEach, describe, expect, it } from 'vitest';
import { aktivitaetLeeren, laufendeUploads, NACHLAUF_MS, uploadBeginnt } from './aktivitaet.js';

describe('Laufende Uploads', () => {
  beforeEach(aktivitaetLeeren);

  it('zählt Dateien über mehrere Anfragen und vergisst nach dem Nachlauf', () => {
    const t = Date.now();
    uploadBeginnt('a', 'Anna', true, t)(2);
    uploadBeginnt('a', 'Anna', true, t + 1000)(1);
    expect(laufendeUploads('a', false, t + 2000)).toEqual([expect.objectContaining({ name: 'Anna', dateien: 3, backup: true, eigen: true })]);
    expect(laufendeUploads('a', false, Date.now() + NACHLAUF_MS + 1)).toEqual([]);
  });

  it('bleibt sichtbar, solange eine Anfrage offen ist', () => {
    const t = Date.now();
    const fertig = uploadBeginnt('a', 'Anna', false, t);
    expect(laufendeUploads('a', false, t + NACHLAUF_MS * 5)).toHaveLength(1);
    fertig(1);
  });

  it('zeigt fremde Uploads nur Admins', () => {
    uploadBeginnt('a', 'Anna', true)(1);
    expect(laufendeUploads('b', false)).toEqual([]);
    expect(laufendeUploads('b', true)).toEqual([expect.objectContaining({ name: 'Anna', eigen: false })]);
  });
});
