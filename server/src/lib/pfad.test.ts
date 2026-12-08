import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { absolut, nameGueltig, relEltern, relLiegtIn, relName, relVerbinden, wirdIgnoriert } from './pfad.js';

describe('nameGueltig', () => {
  it('lässt normale Namen durch und räumt Leerzeichen weg', () => {
    expect(nameGueltig('  Ferien 2026 ')).toBe('Ferien 2026');
    expect(nameGueltig('Zürich – Sommer (1)')).toBe('Zürich – Sommer (1)');
  });

  it('vereinheitlicht Umlaute (macOS schreibt sie zerlegt)', () => {
    expect(nameGueltig('Zürich')).toBe('Zürich');
  });

  it.each([
    ['', 'leer'],
    ['   ', 'leer'],
    ['.', 'nicht erlaubt'],
    ['..', 'nicht erlaubt'],
    ['.versteckt', 'Punkt beginnen'],
    ['a/b', 'Zeichen'],
    ['a\\b', 'Zeichen'],
    ['wer?', 'Zeichen'],
    ['a:b', 'Zeichen'],
    ['zeile\nzwei', 'Zeichen'],
    ['ende.', 'Punkt enden'],
    ['@eaDir', 'reserviert'],
    ['x'.repeat(241), 'zu lang'],
  ])('lehnt %j ab', (name, grund) => {
    expect(() => nameGueltig(name)).toThrow(grund);
  });
});

describe('relative Pfade', () => {
  it('verbindet und zerlegt', () => {
    expect(relVerbinden('', 'a', '', 'b')).toBe('a/b');
    expect(relEltern('a/b/c')).toBe('a/b');
    expect(relEltern('a')).toBe('');
    expect(relName('a/b/c.jpg')).toBe('c.jpg');
    expect(relName('c.jpg')).toBe('c.jpg');
  });

  it('erkennt, was in einem Ordner liegt', () => {
    expect(relLiegtIn('a/b', 'a')).toBe(true);
    expect(relLiegtIn('a', 'a')).toBe(true);
    expect(relLiegtIn('x', '')).toBe(true);
    // „Ferien 2026“ liegt nicht in „Ferien“
    expect(relLiegtIn('Ferien 2026/x', 'Ferien')).toBe(false);
    expect(relLiegtIn('a', 'a/b')).toBe(false);
  });

  it('ignoriert versteckte und NAS-Systemordner', () => {
    expect(wirdIgnoriert('.pictscher')).toBe(true);
    expect(wirdIgnoriert('@eaDir')).toBe(true);
    expect(wirdIgnoriert('#recycle')).toBe(true);
    expect(wirdIgnoriert('Ferien')).toBe(false);
  });
});

describe('absolut', () => {
  const wurzel = path.resolve('/bibliothek');

  it('bildet Pfade innerhalb der Bibliothek', () => {
    expect(absolut(wurzel, '')).toBe(wurzel);
    expect(absolut(wurzel, 'a/b.jpg')).toBe(path.join(wurzel, 'a', 'b.jpg'));
  });

  it('verhindert den Ausbruch aus der Bibliothek', () => {
    expect(() => absolut(wurzel, '../etc/passwd')).toThrow('Ungültiger Pfad');
    expect(() => absolut(wurzel, 'a/../../x')).toThrow('Ungültiger Pfad');
    expect(() => absolut(wurzel, '../bibliothek-andere/x')).toThrow('Ungültiger Pfad');
  });
});
