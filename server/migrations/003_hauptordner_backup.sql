-- Eigene Hauptordner (gemeinsam) und der Backup-Ordner mit einem Unterordner pro Person
alter table bibliothek drop constraint if exists bibliothek_art_check;
alter table bibliothek add constraint bibliothek_art_check
  check (art in ('benutzer', 'familie', 'extern', 'gemeinsam', 'backup'));

-- Einträge der Seitenleiste, die jemand ausgeblendet hat (Ordner-IDs)
alter table benutzer add column ausgeblendet uuid[] not null default '{}';
