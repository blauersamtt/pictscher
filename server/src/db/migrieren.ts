import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pool } from './db.js';

const migrationsOrdner = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../migrations');

/** Führt alle noch nicht ausgeführten SQL-Dateien aus migrations/ in Namensreihenfolge aus, jede in einer Transaktion. */
export async function migrieren(log: (text: string) => void = console.log): Promise<void> {
  const client = await pool.connect();
  try {
    // Mehrere Instanzen gleichzeitig? Nur eine migriert.
    await client.query('select pg_advisory_lock(7130)');
    await client.query(`create table if not exists migration (
      name text primary key, ausgefuehrt_am timestamptz not null default now())`);
    const fertig = new Set((await client.query<{ name: string }>('select name from migration')).rows.map((r) => r.name));
    const dateien = (await fs.readdir(migrationsOrdner)).filter((d) => d.endsWith('.sql')).sort();
    for (const datei of dateien) {
      if (fertig.has(datei)) continue;
      const sql = await fs.readFile(path.join(migrationsOrdner, datei), 'utf8');
      log(`Migration ${datei}`);
      await client.query('begin');
      try {
        await client.query(sql);
        await client.query('insert into migration (name) values ($1)', [datei]);
        await client.query('commit');
      } catch (fehler) {
        await client.query('rollback');
        throw new Error(`Migration ${datei} fehlgeschlagen: ${(fehler as Error).message}`);
      }
    }
  } finally {
    await client.query('select pg_advisory_unlock(7130)').catch(() => {});
    client.release();
  }
}
