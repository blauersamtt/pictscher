import crypto from 'node:crypto';
import fs from 'node:fs';

/** SHA-1 über den ganzen Dateiinhalt. Erkennt verschobene Dateien und Duplikate. */
export function fingerabdruck(datei: string): Promise<Buffer> {
  return new Promise((ok, fehler) => {
    const hash = crypto.createHash('sha1');
    fs.createReadStream(datei, { highWaterMark: 1 << 20 })
      .on('data', (teil) => hash.update(teil))
      .on('error', fehler)
      .on('end', () => ok(hash.digest()));
  });
}
