/**
 * Vektor-Suche im Speicher.
 *
 * Warum nicht pgvector? So läuft Pictscher mit jedem Postgres, auch einem, den man schon hat.
 * Die Vektoren liegen dauerhaft in Postgres (float32) und hier kompakt als 8-Bit-Zahlen mit
 * eigenem Massstab pro Vektor: 100 000 Fotos brauchen so rund 50 MB, eine Suche dauert unter 100 ms.
 *
 * Einträge zu gelöschten Fotos schaden nicht: Treffer laufen immer noch durch die Rechteprüfung in SQL.
 */
export interface Treffer<K> {
  id: K;
  score: number;
}

export class VektorIndex<K> {
  private ids: K[] = [];
  private pos = new Map<K, number>();
  private daten: Int8Array;
  private massstab: Float32Array;

  constructor(readonly dim: number, platz = 1024) {
    this.daten = new Int8Array(platz * dim);
    this.massstab = new Float32Array(platz);
  }

  get anzahl(): number {
    return this.ids.length;
  }

  hat(id: K): boolean {
    return this.pos.has(id);
  }

  private wachsen(): void {
    const platz = this.massstab.length * 2;
    const d = new Int8Array(platz * this.dim);
    d.set(this.daten);
    const m = new Float32Array(platz);
    m.set(this.massstab);
    this.daten = d;
    this.massstab = m;
  }

  setzen(id: K, v: Float32Array): void {
    if (v.length !== this.dim) throw new Error(`Vektor hat ${v.length} statt ${this.dim} Werte`);
    let i = this.pos.get(id);
    if (i === undefined) {
      if (this.ids.length === this.massstab.length) this.wachsen();
      i = this.ids.length;
      this.ids.push(id);
      this.pos.set(id, i);
    }
    let norm = 0;
    for (let k = 0; k < v.length; k++) norm += v[k] * v[k];
    norm = Math.sqrt(norm) || 1;
    let max = 0;
    for (let k = 0; k < v.length; k++) max = Math.max(max, Math.abs(v[k] / norm));
    const s = max / 127 || 1;
    const o = i * this.dim;
    for (let k = 0; k < v.length; k++) this.daten[o + k] = Math.round(v[k] / norm / s);
    this.massstab[i] = s;
  }

  entfernen(id: K): void {
    const i = this.pos.get(id);
    if (i === undefined) return;
    const letzte = this.ids.length - 1;
    if (i !== letzte) {
      // Den letzten Eintrag in die Lücke ziehen
      this.daten.copyWithin(i * this.dim, letzte * this.dim, (letzte + 1) * this.dim);
      this.massstab[i] = this.massstab[letzte];
      const lid = this.ids[letzte];
      this.ids[i] = lid;
      this.pos.set(lid, i);
    }
    this.ids.pop();
    this.pos.delete(id);
  }

  /** Ähnlichkeit (Kosinus, -1..1) zwischen zwei gespeicherten Einträgen. */
  aehnlichkeit(a: K, b: K): number {
    const i = this.pos.get(a);
    const j = this.pos.get(b);
    if (i === undefined || j === undefined) return 0;
    let summe = 0;
    const oi = i * this.dim;
    const oj = j * this.dim;
    for (let k = 0; k < this.dim; k++) summe += this.daten[oi + k] * this.daten[oj + k];
    return summe * this.massstab[i] * this.massstab[j];
  }

  /** Die k ähnlichsten Einträge mit Ähnlichkeit ≥ min, die beste zuerst. */
  suchen(v: Float32Array, k: number, min = -1, filter?: (id: K) => boolean): Treffer<K>[] {
    let norm = 0;
    for (let x = 0; x < v.length; x++) norm += v[x] * v[x];
    norm = Math.sqrt(norm) || 1;
    const q = new Float32Array(v.length);
    for (let x = 0; x < v.length; x++) q[x] = v[x] / norm;

    const beste: Treffer<K>[] = [];
    let schwelle = min;
    const dim = this.dim;
    for (let i = 0; i < this.ids.length; i++) {
      const o = i * dim;
      let summe = 0;
      for (let x = 0; x < dim; x++) summe += q[x] * this.daten[o + x];
      const score = summe * this.massstab[i];
      if (score < schwelle) continue;
      const id = this.ids[i];
      if (filter && !filter(id)) continue;
      // Sortiert einfügen (k ist klein im Vergleich zur Anzahl)
      let p = beste.length;
      while (p > 0 && beste[p - 1].score < score) p--;
      beste.splice(p, 0, { id, score });
      if (beste.length > k) {
        beste.pop();
        schwelle = Math.max(min, beste[beste.length - 1].score);
      }
    }
    return beste;
  }
}

export function ausBytes(b: Buffer): Float32Array {
  // Kopie, weil Buffer aus dem Pool nicht auf 4 Byte ausgerichtet sein müssen
  const kopie = new Uint8Array(b.byteLength);
  kopie.set(b);
  return new Float32Array(kopie.buffer);
}

export function zuBytes(v: ArrayLike<number>): Buffer {
  return Buffer.from(Float32Array.from(v).buffer);
}

/** Bildvektoren (Suche in Worten), Schlüssel: Medium-ID. */
export const clipIndex = new VektorIndex<string>(512, 4096);
/** Gesichtsvektoren, Schlüssel: Gesicht-ID. */
export const gesichtIndex = new VektorIndex<number>(128, 4096);
