-- Das Backup merkt sich jeden Inhalt, den jemand je gesichert hat (SHA-1 der Datei).
-- So kommt ein Foto nicht nochmals aufs NAS, wenn es dort verschoben oder gelöscht wurde
-- und auf dem Handy eine neue Kennung bekommt (z. B. nach dem Verschieben mit einem Dateimanager).
create table backup_abdruck (
  benutzer_id uuid not null references benutzer(id) on delete cascade,
  fingerabdruck bytea not null,
  erstellt_am timestamptz not null default now(),
  primary key (benutzer_id, fingerabdruck)
);

-- Was heute schon im Backup liegt: dem Menschen zuordnen, dem der oberste Backup-Ordner gehört
insert into backup_abdruck (benutzer_id, fingerabdruck)
select distinct f.benutzer_id, m.fingerabdruck
from medium m
join bibliothek b on b.id = m.bibliothek_id and b.art = 'backup'
join ordner o on o.id = m.ordner_id
join ordner oben on oben.bibliothek_id = b.id and oben.rel_pfad = split_part(o.rel_pfad, '/', 1)
join freigabe f on f.ordner_id = oben.id
where m.fingerabdruck is not null
on conflict do nothing;
