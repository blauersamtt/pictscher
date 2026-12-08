-- Pictscher · Grundschema (Stufe 1)
-- Grundregel: Das Dateisystem ist die Wahrheit. Diese Tabellen sind ein Index darüber.

create table einstellung (
  schluessel text primary key,
  wert jsonb not null
);

create table benutzer (
  id uuid primary key default gen_random_uuid(),
  benutzername text not null unique,
  anzeigename text not null,
  passwort_hash text not null,
  ist_admin boolean not null default false,
  speicherlimit_bytes bigint,
  erstellt_am timestamptz not null default now(),
  deaktiviert_am timestamptz
);

create table sitzung (
  token_hash bytea primary key,
  benutzer_id uuid not null references benutzer(id) on delete cascade,
  geraet text,
  erstellt_am timestamptz not null default now(),
  zuletzt_am timestamptz not null default now(),
  laeuft_ab_am timestamptz not null
);
create index sitzung_benutzer on sitzung(benutzer_id);

-- Eine Bibliothek ist ein Wurzelordner auf der Festplatte:
-- 'benutzer' = privater Bereich einer Person, 'familie' = gemeinsam, 'extern' = vom Admin eingebunden.
create table bibliothek (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  pfad text not null unique,          -- absoluter Pfad im Container
  art text not null check (art in ('benutzer', 'familie', 'extern')),
  besitzer_id uuid references benutzer(id) on delete set null,
  nur_lesen boolean not null default false,
  erstellt_am timestamptz not null default now(),
  zuletzt_gescannt_am timestamptz
);

create table ordner (
  id uuid primary key default gen_random_uuid(),
  bibliothek_id uuid not null references bibliothek(id) on delete cascade,
  eltern_id uuid references ordner(id) on delete cascade,
  rel_pfad text not null,             -- '' für die Wurzel, sonst 'ferien/2026'
  name text not null,
  geaendert_am timestamptz,
  vermisst_seit timestamptz,          -- Ordner auf der Festplatte nicht mehr gefunden
  erstellt_am timestamptz not null default now(),
  unique (bibliothek_id, rel_pfad)
);
create index ordner_eltern on ordner(eltern_id);
create index ordner_pfad on ordner(bibliothek_id, rel_pfad text_pattern_ops);

create table medium (
  id uuid primary key default gen_random_uuid(),
  bibliothek_id uuid not null references bibliothek(id) on delete cascade,
  ordner_id uuid not null references ordner(id) on delete cascade,
  dateiname text not null,
  groesse bigint not null,
  datei_geaendert_am timestamptz not null,
  fingerabdruck bytea,                -- SHA-1 des Inhalts: erkennt Verschieben und Duplikate
  art text not null check (art in ('bild', 'video', 'raw')),
  mime text,
  breite int,
  hoehe int,
  aufgenommen_am timestamptz,
  dauer_ms int,
  breitengrad double precision,
  laengengrad double precision,
  kamera_marke text,
  kamera_modell text,
  objektiv text,
  blende real,
  belichtung text,
  iso int,
  brennweite real,
  video_codec text,
  vorschau_status text not null default 'offen' check (vorschau_status in ('offen', 'fertig', 'fehler')),
  video_status text not null default 'unnoetig' check (video_status in ('unnoetig', 'offen', 'fertig', 'fehler')),
  favorit boolean not null default false,
  vermisst_seit timestamptz,          -- Datei verschwunden: wartet kurz auf Wiederauftauchen (Verschieben)
  erstellt_am timestamptz not null default now(),
  aktualisiert_am timestamptz not null default now(),
  unique (ordner_id, dateiname)
);
create index medium_ordner on medium(ordner_id);
create index medium_fingerabdruck on medium(fingerabdruck);
create index medium_aufgenommen on medium(aufgenommen_am desc);
create index medium_vermisst on medium(vermisst_seit) where vermisst_seit is not null;

-- Rechte: 1 = ansehen, 2 = hochladen, 3 = bearbeiten/löschen. Gelten für den Ordner und alle Unterordner.
create table freigabe (
  ordner_id uuid not null references ordner(id) on delete cascade,
  benutzer_id uuid not null references benutzer(id) on delete cascade,
  stufe smallint not null check (stufe between 1 and 3),
  erteilt_von uuid references benutzer(id) on delete set null,
  erteilt_am timestamptz not null default now(),
  primary key (ordner_id, benutzer_id)
);

-- Papierkorb: die Datei liegt in <bibliothek>/.pictscher/papierkorb/<id>/, der alte Ort steht hier.
create table papierkorb (
  id uuid primary key default gen_random_uuid(),
  bibliothek_id uuid not null references bibliothek(id) on delete cascade,
  urspruenglicher_pfad text not null, -- rel. Pfad inkl. Datei- oder Ordnername
  ist_ordner boolean not null,
  anzahl_medien int not null default 0,
  geloescht_von uuid references benutzer(id) on delete set null,
  geloescht_am timestamptz not null default now(),
  endgueltig_am timestamptz not null
);

create table auftrag (
  id bigserial primary key,
  art text not null,
  nutzlast jsonb not null default '{}',
  status text not null default 'offen' check (status in ('offen', 'laeuft', 'fertig', 'fehler')),
  versuche int not null default 0,
  fehler text,
  erstellt_am timestamptz not null default now(),
  gestartet_am timestamptz,
  beendet_am timestamptz
);
create index auftrag_offen on auftrag(art, id) where status = 'offen';
