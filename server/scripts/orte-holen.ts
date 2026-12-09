/**
 * Lädt die Ortsliste von GeoNames (alle Orte ab 1000 Einwohnern, CC BY 4.0) und speichert sie kompakt:
 * eine Zeile pro Ort mit Name, Breite, Länge, Ländercode. Pictscher bestimmt damit Ortsnamen offline.
 *
 * Aufruf: tsx scripts/orte-holen.ts [ziel]   (Standard: orte.tsv neben package.json)
 */
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

const QUELLE = 'https://download.geonames.org/export/dump/cities1000.zip';
const ziel = path.resolve(process.argv[2] ?? path.join(import.meta.dirname, '..', 'orte.tsv'));

/** Liest die eine Datei aus einem ZIP (Zentralverzeichnis lesen, dann entpacken). */
function ersteDateiAusZip(zip: Buffer): Buffer {
  const ende = zip.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]));
  if (ende < 0) throw new Error('Kein ZIP');
  const verzeichnis = zip.readUInt32LE(ende + 16);
  if (zip.readUInt32LE(verzeichnis) !== 0x02014b50) throw new Error('ZIP-Verzeichnis kaputt');
  const methode = zip.readUInt16LE(verzeichnis + 10);
  const gepackt = zip.readUInt32LE(verzeichnis + 20);
  const kopf = zip.readUInt32LE(verzeichnis + 42);
  const daten = kopf + 30 + zip.readUInt16LE(kopf + 26) + zip.readUInt16LE(kopf + 28);
  const roh = zip.subarray(daten, daten + gepackt);
  return methode === 0 ? roh : zlib.inflateRawSync(roh);
}

const antwort = await fetch(QUELLE);
if (!antwort.ok) throw new Error(`GeoNames: ${antwort.status}`);
const text = ersteDateiAusZip(Buffer.from(await antwort.arrayBuffer())).toString('utf8');

const zeilen: string[] = [];
for (const zeile of text.split('\n')) {
  const f = zeile.split('\t');
  if (f.length < 9) continue;
  // 1 Name, 4 Breite, 5 Länge, 8 Ländercode
  zeilen.push(`${f[1]}\t${Number(f[4]).toFixed(4)}\t${Number(f[5]).toFixed(4)}\t${f[8]}`);
}
fs.writeFileSync(ziel, zeilen.join('\n') + '\n');
console.log(`${zeilen.length} Orte nach ${ziel} geschrieben (Daten: GeoNames, CC BY 4.0).`);
