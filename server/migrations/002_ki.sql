-- Pictscher · KI (Stufe 3): Inhaltssuche, Gesichter und Personen, Text in Bildern, Orte.
-- Vektoren liegen als float32-Bytes in bytea. Gesucht wird im Speicher des Servers,
-- damit Pictscher mit jedem Postgres läuft (keine Erweiterung nötig).

alter table medium
  add column ki_status text not null default 'offen' check (ki_status in ('offen', 'fertig', 'fehler')),
  add column clip bytea,              -- Bildvektor (512 × float32) für die Suche in Worten
  add column bildtext text,           -- erkannter Text im Bild
  add column ort text,                -- nächster Ort aus GPS (offline, GeoNames)
  add column land text,               -- Ländercode, z. B. CH
  add column ort_geprueft boolean not null default false;

create index medium_ki_offen on medium(aufgenommen_am desc) where ki_status = 'offen';
create index medium_ort_offen on medium(id) where not ort_geprueft and breitengrad is not null;
create index medium_bildtext on medium using gin (to_tsvector('simple', coalesce(bildtext, '')));
create index medium_ort on medium(lower(ort));

-- Personen gelten familienweit; wer was sieht, regeln weiterhin die Ordner-Rechte der Fotos.
create table person (
  id uuid primary key default gen_random_uuid(),
  name text,                          -- null = noch nicht benannt
  versteckt boolean not null default false,
  titel_gesicht_id bigint,
  erstellt_am timestamptz not null default now()
);
create index person_name on person(lower(name));

create table gesicht (
  id bigserial primary key,
  medium_id uuid not null references medium(id) on delete cascade,
  person_id uuid references person(id) on delete set null,
  x real not null, y real not null, b real not null, h real not null,  -- relativ zum Bild (0..1)
  score real not null,
  vektor bytea not null,              -- 128 × float32
  manuell boolean not null default false  -- von Hand zugeordnet: wird nie automatisch geändert
);
create index gesicht_medium on gesicht(medium_id);
create index gesicht_person on gesicht(person_id);
