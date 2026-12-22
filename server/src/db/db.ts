import { Kysely, PostgresDialect, type Generated, type ColumnType, type Selectable } from 'kysely';
import pg from 'pg';
import { config } from '../config.js';

// bigint als Zahl lesen (Dateigrössen passen locker in Number)
pg.types.setTypeParser(20, (wert) => Number(wert));

type Zeit = ColumnType<Date, Date | string | undefined, Date | string>;
type ZeitNull = ColumnType<Date | null, Date | string | null | undefined, Date | string | null>;

export interface BenutzerTabelle {
  id: Generated<string>;
  benutzername: string;
  anzeigename: string;
  passwort_hash: string;
  ist_admin: Generated<boolean>;
  speicherlimit_bytes: number | null;
  erstellt_am: Generated<Date>;
  deaktiviert_am: ZeitNull;
  ausgeblendet: Generated<string[]>;
}

export interface SitzungTabelle {
  token_hash: Buffer;
  benutzer_id: string;
  geraet: string | null;
  erstellt_am: Generated<Date>;
  zuletzt_am: Generated<Date>;
  laeuft_ab_am: Zeit;
}

export type BibliothekArt = 'benutzer' | 'familie' | 'extern' | 'gemeinsam' | 'backup';
export interface BibliothekTabelle {
  id: Generated<string>;
  name: string;
  pfad: string;
  art: BibliothekArt;
  besitzer_id: string | null;
  nur_lesen: Generated<boolean>;
  erstellt_am: Generated<Date>;
  zuletzt_gescannt_am: ZeitNull;
}

export interface OrdnerTabelle {
  id: Generated<string>;
  bibliothek_id: string;
  eltern_id: string | null;
  rel_pfad: string;
  name: string;
  geaendert_am: ZeitNull;
  vermisst_seit: ZeitNull;
  erstellt_am: Generated<Date>;
}

export type MediumArt = 'bild' | 'video' | 'raw';
export interface MediumTabelle {
  id: Generated<string>;
  bibliothek_id: string;
  ordner_id: string;
  dateiname: string;
  groesse: number;
  datei_geaendert_am: Zeit;
  fingerabdruck: Buffer | null;
  art: MediumArt;
  mime: string | null;
  breite: number | null;
  hoehe: number | null;
  aufgenommen_am: ZeitNull;
  dauer_ms: number | null;
  breitengrad: number | null;
  laengengrad: number | null;
  kamera_marke: string | null;
  kamera_modell: string | null;
  objektiv: string | null;
  blende: number | null;
  belichtung: string | null;
  iso: number | null;
  brennweite: number | null;
  video_codec: string | null;
  vorschau_status: Generated<'offen' | 'fertig' | 'fehler'>;
  video_status: Generated<'unnoetig' | 'offen' | 'fertig' | 'fehler'>;
  favorit: Generated<boolean>;
  vermisst_seit: ZeitNull;
  erstellt_am: Generated<Date>;
  aktualisiert_am: Generated<Date>;
  ki_status: Generated<'offen' | 'fertig' | 'fehler'>;
  gesicht_status: Generated<'offen' | 'fertig' | 'fehler'>;
  clip: Buffer | null;
  bildtext: string | null;
  ort: string | null;
  land: string | null;
  ort_geprueft: Generated<boolean>;
}

export interface PersonTabelle {
  id: Generated<string>;
  name: string | null;
  versteckt: Generated<boolean>;
  titel_gesicht_id: number | null;
  erstellt_am: Generated<Date>;
}

export interface GesichtTabelle {
  id: Generated<number>;
  medium_id: string;
  person_id: string | null;
  x: number;
  y: number;
  b: number;
  h: number;
  score: number;
  vektor: Buffer;
  manuell: Generated<boolean>;
}

export interface FreigabeTabelle {
  ordner_id: string;
  benutzer_id: string;
  stufe: number;
  erteilt_von: string | null;
  erteilt_am: Generated<Date>;
}

export interface PapierkorbTabelle {
  id: Generated<string>;
  bibliothek_id: string;
  urspruenglicher_pfad: string;
  ist_ordner: boolean;
  anzahl_medien: Generated<number>;
  geloescht_von: string | null;
  geloescht_am: Generated<Date>;
  endgueltig_am: Zeit;
}

export interface AuftragTabelle {
  id: Generated<number>;
  art: string;
  nutzlast: ColumnType<Record<string, unknown>, string | undefined, string>;
  status: Generated<'offen' | 'laeuft' | 'fertig' | 'fehler'>;
  versuche: Generated<number>;
  fehler: string | null;
  erstellt_am: Generated<Date>;
  gestartet_am: ZeitNull;
  beendet_am: ZeitNull;
}

export interface EinstellungTabelle {
  schluessel: string;
  wert: ColumnType<unknown, string, string>;
}

/** Inhalte, die jemand je ins Handy-Backup gelegt hat (auch wenn sie inzwischen verschoben oder gelöscht sind). */
export interface BackupAbdruckTabelle {
  benutzer_id: string;
  fingerabdruck: Buffer;
  erstellt_am: Generated<Date>;
}

export interface DB {
  backup_abdruck: BackupAbdruckTabelle;
  benutzer: BenutzerTabelle;
  sitzung: SitzungTabelle;
  bibliothek: BibliothekTabelle;
  ordner: OrdnerTabelle;
  medium: MediumTabelle;
  freigabe: FreigabeTabelle;
  papierkorb: PapierkorbTabelle;
  auftrag: AuftragTabelle;
  einstellung: EinstellungTabelle;
  person: PersonTabelle;
  gesicht: GesichtTabelle;
}

export type Benutzer = Selectable<BenutzerTabelle>;
export type Bibliothek = Selectable<BibliothekTabelle>;
export type Ordner = Selectable<OrdnerTabelle>;
export type Medium = Selectable<MediumTabelle>;

export const pool = new pg.Pool({ connectionString: config.datenbankUrl, max: 12 });
// Bricht eine ruhende Verbindung ab (Datenbank-Neustart, Netzwerk), meldet der Pool das als 'error'.
// Ohne Handler beendet Node den ganzen Server; so wird die Verbindung verworfen und beim nächsten Mal neu aufgebaut (Audit 2026-12, H4)
pool.on('error', (fehler) => console.error(`Datenbankverbindung abgebrochen, wird neu aufgebaut: ${fehler.message}`));
export const db = new Kysely<DB>({ dialect: new PostgresDialect({ pool }) });

export async function einstellungLesen<T>(schluessel: string, standard: T): Promise<T> {
  const zeile = await db.selectFrom('einstellung').select('wert').where('schluessel', '=', schluessel).executeTakeFirst();
  return zeile ? (zeile.wert as T) : standard;
}

export async function einstellungSchreiben(schluessel: string, wert: unknown): Promise<void> {
  const json = JSON.stringify(wert);
  await db
    .insertInto('einstellung')
    .values({ schluessel, wert: json })
    .onConflict((oc) => oc.column('schluessel').doUpdateSet({ wert: json }))
    .execute();
}
