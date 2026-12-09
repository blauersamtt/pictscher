import { describe, expect, it } from 'vitest';
import { parallelGrenze, pausenFaktor } from './tempo.js';

const tag = new Date(2026, 0, 1, 14, 0);
const nacht = new Date(2026, 0, 1, 3, 0);

describe('Arbeitstempo', () => {
  it('sanft: tagsüber lange Pausen und nur ein Auftrag, nachts zügiger', () => {
    expect(pausenFaktor('sanft', tag)).toBe(3);
    expect(parallelGrenze(3, 'sanft', tag)).toBe(1);
    expect(pausenFaktor('sanft', nacht)).toBeLessThan(1);
    expect(parallelGrenze(3, 'sanft', nacht)).toBe(3);
  });

  it('normal und voll', () => {
    expect(pausenFaktor('normal', tag)).toBeGreaterThan(0);
    expect(pausenFaktor('normal', nacht)).toBe(0);
    expect(pausenFaktor('voll', tag)).toBe(0);
    expect(parallelGrenze(3, 'voll', tag)).toBe(3);
  });
});
